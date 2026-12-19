import SwiftUI
import UniformTypeIdentifiers

struct DraftItem: Identifiable, Equatable {
  let id: UUID
  var name: String
  var price: String
  var split: ItemSplit
  init(_ item: ReceiptItem) {
    id = item.id
    name = item.name
    price = raw(item.cents)
    split = item.split
  }
  var item: ReceiptItem { ReceiptItem(id: id, name: name, cents: parse(price) ?? 0, split: split) }
}

struct Assignment: View {
  let members: [Member]
  let original: Split
  @Binding var choice: ItemSplit
  var selected: Set<Int> {
    switch choice {
    case .group(let ids): ids
    case .original: original.people
    case .proportional: []
    }
  }
  var title: String {
    switch choice {
    case .original: original.title(members)
    case .proportional: "Proportional"
    case .group(let ids): Split(people: ids).title(members)
    }
  }
  var body: some View {
    Menu {
      Button("Charge default · " + original.title(members)) { choice = .original }
      Button("Everyone equally") { choice = .group(Set(members.map(\.id))) }
      Button("Proportional to items") { choice = .proportional }
      Section("Assign to one person") {
        ForEach(members) { m in Button(m.name) { choice = .group([m.id]) } }
      }
      if members.count > 2 {
        Section("Split among selected people") {
          ForEach(members) { m in
            Button {
              var ids = selected
              if ids.contains(m.id) { ids.remove(m.id) } else { ids.insert(m.id) }
              choice = .group(ids)
            } label: {
              Label(
                m.name, systemImage: selected.contains(m.id) ? "checkmark.circle.fill" : "circle")
            }
            .disabled(selected == [m.id])
          }
        }
      }
    } label: {
      Text(title).lineLimit(1)
    }.help(title)
  }
}

struct ReceiptEditor: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  @Binding var notice: String
  @State var target: UUID?
  @State private var draft = Charge(name: "", amount: 0, card: .chase)
  @State private var rows = [DraftItem]()
  @State private var loadedRows = [DraftItem]()
  @State private var amount = ""
  @State private var image: NSImage?
  @State private var sourceText = ""
  @State private var reading = false
  @State private var message = ""
  @State private var showText = false
  @State private var large = false
  @State private var imported = false
  @State private var hasStarted = false
  @State private var confirmedNew = false
  @State private var receiptTotal: Int?
  @State private var askReplace = false
  @State private var nextData: Data?
  @State private var overDrop = false

  var existing: Charge? { model.charges.first { $0.id == target } }
  var sum: Int { rows.reduce(0) { $0 + ($1.item.cents) } }
  var charge: Charge {
    var c = draft
    c.amount = parse(amount) ?? 0
    c.items = rows.map(\.item)
    return c
  }
  var invalidRows: Bool {
    rows.isEmpty
      || rows.contains {
        $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parse($0.price) == nil
          || $0.item.cents == 0
      }
  }
  var matches: [Charge] {
    guard target == nil, let total = parse(amount), total > 0 else { return [] }
    return model.charges.filter { $0.amount == total }
  }
  var canSave: Bool {
    !reading && !invalidRows && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && charge.amount > 0 && sum == charge.amount
      && !charge.allocations.values.contains(where: { $0 < 0 })
      && (matches.isEmpty || confirmedNew)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Itemize receipt").font(.title2.bold())
        Spacer()
        if image != nil || !rows.isEmpty { Button("Sample") { offer(ReceiptScan.sample()) } }
        Button("Paste image", systemImage: "doc.on.clipboard") { paste() }.keyboardShortcut(
          "v", modifiers: [.command, .shift])
        Button("Choose image…", systemImage: "photo") { choose() }.keyboardShortcut("o")
      }.disabled(reading)
      Divider()
      HStack(alignment: .top, spacing: 18) {
        preview.frame(width: 255)
        Divider()
        VStack(alignment: .leading, spacing: 10) {
          destination
          Divider()
          HStack {
            Text("Items").font(.headline)
            Spacer()
            Menu("Assign all") {
              Button("Charge default") { assignAll(.original) }
              Button("Everyone equally") { assignAll(.group(Set(model.members.map(\.id)))) }
              ForEach(model.members) { m in Button(m.name) { assignAll(.group([m.id])) } }
            }.fixedSize().disabled(rows.isEmpty)
            Button("Add item", systemImage: "plus") {
              rows.append(DraftItem(ReceiptItem(name: "", cents: 0)))
            }
          }
          itemTable
          summary
        }.frame(maxWidth: .infinity)
      }.disabled(reading)
      Divider()
      HStack {
        if reading {
          ProgressView().controlSize(.small)
          Text("Reading image on this Mac…")
        } else {
          Text(message).foregroundStyle(.secondary).lineLimit(2)
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(existing == nil ? "Save charge" : "Update charge") { save() }.keyboardShortcut(
          .defaultAction
        ).disabled(!canSave)
      }
    }.padding(20).frame(width: 900, height: 640)
      .onAppear {
        guard !hasStarted else { return }
        hasStarted = true
        if let existing { use(existing) } else { draft = model.newCharge() }
      }
      .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $overDrop, perform: drop)
      .alert("Replace the current items?", isPresented: $askReplace) {
        Button("Cancel", role: .cancel) { nextData = nil }
        Button("Read new image") {
          if let data = nextData { read(data) }
          nextData = nil
        }
      } message: {
        Text("This replaces your draft lines. Your saved charge stays unchanged until you save.")
      }
  }

  var preview: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let image {
        HStack {
          Picker("Preview", selection: $showText) {
            Text("Image").tag(false)
            Text("Text").tag(true)
          }.labelsHidden().pickerStyle(.segmented)
          if !showText {
            Button(
              large ? "Zoom out" : "Zoom in",
              systemImage: large ? "minus.magnifyingglass" : "plus.magnifyingglass"
            ) { large.toggle() }.labelStyle(.iconOnly)
          }
        }
        if showText {
          ScrollView {
            Text(sourceText.isEmpty ? "No text recognized." : sourceText).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        } else {
          ScrollView([.vertical, .horizontal]) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: large ? 540 : 250)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        VStack(spacing: 14) {
          Image(systemName: "doc.viewfinder").font(.system(size: 37)).foregroundStyle(.teal)
          Text("Drop a receipt here").font(.headline)
          Text("Use a photo or an email screenshot. You can also paste an image with ⇧⌘V.")
            .multilineTextAlignment(.center).foregroundStyle(.secondary)
          if rows.isEmpty { Button("Try a sample receipt") { offer(ReceiptScan.sample()) } }
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
          .overlay(
            RoundedRectangle(cornerRadius: 12).stroke(
              overDrop ? Color.teal : Color.secondary.opacity(0.55),
              style: StrokeStyle(lineWidth: 1, dash: [5])))
      }
      Label(
        "Apple Vision runs on this Mac. Only the reviewed items stay in the demo.",
        systemImage: "lock"
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  var destination: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker(
        "Apply to",
        selection: Binding(
          get: { target },
          set: { id in
            guard id != target else { return }
            if let c = model.charges.first(where: { $0.id == id }) {
              use(c)
            } else {
              if !imported && rows == loadedRows {
                rows = []
                loadedRows = []
              }
              target = nil
              draft = model.newCharge(on: draft.card, name: draft.name)
              if let receiptTotal { amount = raw(receiptTotal) }
            }
            confirmedNew = false
          })
      ) {
        Text("New card charge").tag(UUID?.none)
        ForEach(model.charges) { c in
          Text("\(c.name) · \(c.amount.usd) · \(c.card.rawValue)\(c.pending ? " · Pending":"")")
            .tag(Optional(c.id))
        }
      }
      HStack {
        TextField("Merchant", text: $draft.name)
        Picker("Card", selection: $draft.card) {
          ForEach(Card.allCases) { card in Text(card.rawValue).tag(card) }
        }.labelsHidden().frame(width: 202).disabled(target != nil)
          .onChange(of: draft.card) { _, card in
            if target == nil {
              draft.cardShare = model.cardSplits[card]
              draft.overrideShare = nil
            }
          }
        TextField("Total ($)", text: $amount).frame(width: 90).multilineTextAlignment(.trailing)
          .disabled(target != nil).onChange(of: amount) { _, _ in confirmedNew = false }
      }
      if !matches.isEmpty {
        HStack {
          if matches.count == 1, let match = matches.first {
            Button("Match \(match.name) · \(match.amount.usd)") { use(match) }
              .lineLimit(1).help(match.card.rawValue)
          } else {
            Menu("Match one of \(matches.count) charges") {
              ForEach(matches) { c in
                Button("\(c.name) · \(c.card.rawValue) · \(c.amount.usd)") { use(c) }
              }
            }.fixedSize()
          }
          Spacer()
          Toggle("Save as separate purchase", isOn: $confirmedNew)
        }
      } else if let existing, !existing.items.isEmpty && (imported || rows != loadedRows) {
        Text("Saving replaces the previous itemization.").foregroundStyle(.secondary)
      } else {
        Text(
          "Default · \(draft.defaultSplit.title(model.members))     Tax and tip follow each person’s items."
        ).font(.callout).foregroundStyle(.secondary).lineLimit(2)
      }
    }
  }

  var itemTable: some View {
    VStack(spacing: 6) {
      HStack {
        Text("Description").frame(maxWidth: .infinity, alignment: .leading)
        Text("Amount ($)").frame(width: 90, alignment: .trailing)
        Text("Share with").frame(width: 149, alignment: .leading)
        Spacer().frame(width: 22)
      }.font(.callout).foregroundStyle(.secondary)
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 9) {
            ForEach($rows) { $row in
              HStack {
                TextField("Item", text: $row.name)
                TextField("0.00", text: $row.price).multilineTextAlignment(.trailing)
                  .monospacedDigit().frame(width: 90)
                Assignment(members: model.members, original: draft.defaultSplit, choice: $row.split)
                  .frame(width: 149)
                Button("Remove item", systemImage: "minus.circle") {
                  let id = row.id
                  rows.removeAll { $0.id == id }
                }.labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 22)
              }.id(row.id)
            }
            if rows.isEmpty {
              Text("Scan an image or add a line manually.").foregroundStyle(.secondary).padding(
                .top, 30)
            }
          }.padding(3)
        }.onChange(of: rows.count) { old, n in
          if n == old + 1, let last = rows.last { proxy.scrollTo(last.id, anchor: .bottom) }
        }
      }
    }
  }

  var summary: some View {
    VStack(alignment: .leading, spacing: 8) {
      Divider()
      HStack {
        Text("Items \(sum.usd)").bold()
        Spacer()
        if target == nil {
          Button("Use item total") { amount = raw(sum) }.disabled(invalidRows || sum <= 0)
        }
        Text("Charge \(charge.amount.usd)").bold()
      }.monospacedDigit()
      if !rows.isEmpty {
        if invalidRows {
          Text("Check item names and amounts. Enter discounts as negative amounts.")
        } else if charge.amount != sum {
          Label(
            "Difference \((charge.amount-sum).usd). Check the lines and charge total.",
            systemImage: "exclamationmark.triangle")
        } else if charge.allocations.values.contains(where: { $0 < 0 }) {
          Text("A discount exceeds someone’s share. Check the assignments.")
        } else {
          let balances = charge.allocations
          ScrollView(.horizontal) {
            HStack(spacing: 18) {
              ForEach(model.members) { m in
                Text("\(m.name)  \((balances[m.id] ?? 0).usd)").monospacedDigit().fontWeight(
                  .semibold)
              }
            }
          }.fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  func use(_ c: Charge) {
    target = c.id
    draft = c
    amount = raw(c.amount)
    if !imported && rows == loadedRows {
      rows = c.items.map(DraftItem.init)
      loadedRows = rows
    } else {
      imported = true
    }
  }
  func assignAll(_ split: ItemSplit) {
    for i in rows.indices where rows[i].split != .proportional { rows[i].split = split }
  }
  func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { openFile(url) }
  }
  func paste() {
    if let image = NSImage(pasteboard: .general), let data = image.tiffRepresentation {
      offer(data)
    } else {
      message = "Copy a receipt image first, or choose a photo."
    }
  }
  func openFile(_ url: URL) {
    guard url.isFileURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
      message = "Couldn’t open the file. Choose a local image."
      return
    }
    offer(data)
  }
  func drop(_ providers: [NSItemProvider]) -> Bool {
    guard !reading, let provider = providers.first else { return false }
    if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
        DispatchQueue.main.async {
          if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
            openFile(url)
          } else {
            message = "Couldn’t read that file. Try Choose image."
          }
        }
      }
    } else {
      provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        DispatchQueue.main.async {
          if let data { offer(data) } else { message = "Try a PNG, JPEG or HEIC image." }
        }
      }
    }
    return true
  }
  func offer(_ data: Data) {
    guard !reading else { return }
    if !rows.isEmpty {
      nextData = data
      askReplace = true
    } else {
      read(data)
    }
  }
  func read(_ data: Data) {
    guard let preview = NSImage(data: data) else {
      message = "Try a PNG, JPEG or HEIC image."
      return
    }
    reading = true
    Task { @MainActor in
      defer { reading = false }
      do {
        let scan = try await Task.detached(priority: .userInitiated) { try ReceiptScan.read(data) }
          .value
        image = preview
        sourceText = scan.text
        large = false
        showText = false
        guard !scan.items.isEmpty else {
          message = "No prices found. Try a closer crop or enter the items manually."
          return
        }
        imported = true
        rows = scan.items.map(DraftItem.init)
        receiptTotal = scan.total
        if target == nil {
          draft.name = scan.merchant
          amount = raw(scan.total ?? 0)
        }
        confirmedNew = false
        message =
          scan.total.map { "Detected total \($0.usd). Review the lines before saving." }
          ?? "No total found. Confirm the charge amount before saving."
      } catch {
        message =
          "Vision couldn’t read this image. Try a different crop or enter the items manually."
      }
    }
  }
  func save() {
    guard canSave else { return }
    let c = charge
    if let index = model.charges.firstIndex(where: { $0.id == target }) {
      model.charges[index] = c
    } else {
      model.charges.insert(c, at: 0)
    }
    notice = "\(c.name) · \(rows.count) items saved. Your share is \(c.mine.usd)."
    dismiss()
  }
}
