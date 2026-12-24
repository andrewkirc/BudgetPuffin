// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
  import AppKit
#else
  import AVFoundation
  import PhotosUI
  import UIKit
#endif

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
    }.help(title).accessibilityValue(title)
  }
}

struct ReceiptEditor: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  @Binding var notice: String
  @State var target: UUID?
  @State private var draft = Charge(name: "", amount: 0, card: .primary)
  @State private var original: Charge?
  @State private var rows = [DraftItem]()
  @State private var loadedRows = [DraftItem]()
  @State private var amount = ""
  @State private var image: Image?
  @State private var nextSample = false
  #if os(iOS)
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
  #endif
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

  var eligible: [Charge] { model.charges.filter { model.canItemize($0) } }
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
    return eligible.filter { $0.amount == total }
  }
  var canSave: Bool {
    !reading
      && (target == nil || (existing == original && existing.map { model.canItemize($0) } == true))
      && !invalidRows
      && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && charge.amount > 0 && sum == charge.amount
      && !charge.allocations.values.contains(where: { $0 < 0 })
      && (matches.isEmpty || confirmedNew)
  }

  var body: some View {
    VStack(spacing: 0) {
      Text("Itemize receipt").font(.editorial(29)).frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).accessibilityAddTraits(.isHeader)
      GeometryReader { geo in
        if geo.size.width >= 760 {
          HStack(alignment: .top, spacing: 0) {
            ScrollView { preview.padding(.leading, 18).padding(.bottom, 18) }.frame(width: 302)
            ScrollView { review(wide: true).padding(.horizontal, 18).padding(.bottom, 18) }
          }
        } else {
          ScrollView {
            VStack(spacing: 16) {
              preview
              review(wide: false)
            }.padding(.horizontal, 14).padding(.bottom, 18)
          }
        }
      }.disabled(reading)
      Divider()
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        if reading { ProgressView().controlSize(.small) }
        Button(existing == nil ? "Save purchase" : "Update purchase") { save() }
          .buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(!canSave)
      }.controlSize(.large).padding(16)
    }.background(Color.paper).textFieldStyle(.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 900, height: 640)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $overDrop, perform: drop)
      #else
        .scrollDismissesKeyboard(.interactively)
        .fullScreenCover(isPresented: $camera) {
          ReceiptCamera { data in
            camera = false
            if let data { offer(data) }
          }.ignoresSafeArea()
        }
        .task(id: photo) {
          guard let photo else { return }
          reading = true
          let data = try? await photo.loadTransferable(type: Data.self)
          reading = false
          self.photo = nil
          if let data {
            offer(data)
          } else {
            message = "Couldn’t open this photo. Try another image."
          }
        }
      #endif
      .onAppear {
        guard !hasStarted else { return }
        hasStarted = true
        if let existing { use(existing) } else { draft = model.newCharge() }
      }
      .alert("Replace the current items?", isPresented: $askReplace) {
        Button("Cancel", role: .cancel) { nextData = nil }
        Button("Read new image") {
          if let data = nextData { read(data, sample: nextSample) }
          nextData = nil
        }
      } message: {
        Text("This replaces your draft lines. Your saved purchase stays unchanged until you save.")
      }
  }

  var preview: some View {
    VStack(alignment: .leading, spacing: 12) {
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
            ) { large.toggle() }.labelStyle(.iconOnly).frame(minHeight: 40)
              .help(large ? "Zoom out" : "Zoom in")
          }
        }
        if showText {
          Text(sourceText.isEmpty ? "No text recognized." : sourceText).textSelection(.enabled)
            .font(.callout.monospaced())
        } else {
          ScrollView([.vertical, .horizontal]) {
            image.resizable().scaledToFit().frame(width: large ? 540 : 245)
              .accessibilityLabel("Receipt image")
          }.frame(height: large ? 350 : 252)
        }
      } else {
        Image(systemName: "doc.viewfinder").font(.largeTitle).foregroundStyle(Color.inkAccent)
        #if os(macOS)
          Text("Drop a receipt here").font(.headline)
        #endif
        Text("Use a photo or an email screenshot.").foregroundStyle(Color.subtle)
      }
      ButtonRow {
        #if os(macOS)
          Button("Choose image…") { choose() }.keyboardShortcut("o")
          Button("Paste") { paste() }.keyboardShortcut("v", modifiers: [.command, .shift]).help(
            "Paste image ⇧⌘V")
        #else
          if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button("Take receipt photo", systemImage: "camera") {
              Task {
                if await AVCaptureDevice.requestAccess(for: .video) {
                  camera = true
                } else {
                  message = "Allow camera access in Settings, or choose an existing photo."
                }
              }
            }
          }
          PhotosPicker(selection: $photo, matching: .images) {
            Label("Choose photo", systemImage: "photo")
          }
        #endif
        if model.isDemo {
          Button("Try a sample") { offer(ReceiptScan.sample(), sample: true) }
            .accessibilityLabel("Try a sample receipt")
        }
      }.buttonStyle(.secondary)
        #if os(iOS)
          .controlSize(.large)
        #endif
      if target != nil && (existing == nil || existing != original) {
        Text("This purchase changed. Reopen it before saving your items.").foregroundStyle(
          Color.coral)
      }
      if reading {
        Text("Reading on this device. The first time can take a minute.")
      } else if !message.isEmpty {
        Text(message).font(.callout)
      }
      Label(
        "Vision reads images on this device. Only reviewed items are saved.",
        systemImage: "lock"
      )
      .foregroundStyle(Color.subtle).font(.footnote)
    }.frame(maxWidth: .infinity, alignment: .leading).folio()
      .overlay {
        if overDrop { RoundedRectangle(cornerRadius: 18).stroke(Color.inkAccent, lineWidth: 2) }
      }
  }

  func review(wide: Bool) -> some View {
    let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 4))
    return VStack(alignment: .leading, spacing: 16) {
      destination.folio()
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Items").font(.editorial(22)).accessibilityAddTraits(.isHeader)
          Spacer()
          if !model.isSolo {
            Menu {
              Button("Charge default") { assignAll(.original) }
              Button("Everyone equally") { assignAll(.group(Set(model.members.map(\.id)))) }
              ForEach(model.members) { m in Button(m.name) { assignAll(.group([m.id])) } }
            } label: {
              Text("Assign all").tappable()
            }.fixedSize().closeTargetGap().disabled(rows.isEmpty)
          }
        }
        if rows.isEmpty {
          Text("Scan an image or add a line manually.").foregroundStyle(Color.subtle)
        }
        ForEach($rows) { $row in
          Divider()
          layout {
            HStack {
              TextField("Item", text: $row.name).accessibilityLabel("Item")
              TextField("0.00", text: $row.price).multilineTextAlignment(.trailing)
                .monospacedDigit().frame(width: 84).accessibilityLabel(
                  "Price in dollars for \(row.name)"
                )
                #if os(iOS)
                  .keyboardType(.numbersAndPunctuation)
                #endif
            }
            HStack {
              Assignment(members: model.members, original: draft.defaultSplit, choice: $row.split)
                .accessibilityLabel("Assign \(row.name)")
              if !wide { Spacer() }
              Button("Remove \(row.name)", systemImage: "minus.circle", role: .destructive) {
                let id = row.id
                rows.removeAll { $0.id == id }
              }.labelStyle(.iconOnly).roomToTap().frame(minWidth: 40, minHeight: 40).help("Remove \(row.name)")
            }.frame(width: wide ? 190 : nil)
          }
        }
        Button("Add item", systemImage: "plus") {
          rows.append(DraftItem(ReceiptItem(name: "", cents: 0)))
        }.buttonStyle(.secondary)
      }.folio()
      summary.folio()
    }
  }

  var destination: some View {
    VStack(alignment: .leading, spacing: 8) {
      NamePicker(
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
          }), shows: model.charges.first { $0.id == target }?.name ?? "New purchase"
      ) {
        Text("New purchase").tag(UUID?.none)
        ForEach(eligible) { c in
          Text("\(c.name) · \(c.amount.usd) · \(model.shortCardName(c.card))\(c.pending ? " · Pending":"")")
            .tag(Optional(c.id))
        }
      }
      VStack(alignment: .leading) {
        TextField("Merchant", text: $draft.name).accessibilityLabel("Merchant")
        NamePicker("Paid with", selection: $draft.card, shows: model.shortCardName(draft.card)) {
          ForEach(model.paymentSources) { card in Text(model.shortCardName(card)).tag(card) }
        }.disabled(target != nil)
          .onChange(of: draft.card) { _, card in
            if target == nil {
              if !card.isCredit { draft.pending = false }
              draft.cardShare = model.cardSplits[card]
              draft.overrideShare = nil
              if !model.isDemo { draft.dueDate = model.nextPayment(for: card) }
            }
          }
        if !model.isDemo && target == nil {
          DatePicker(
            "Purchased", selection: $draft.purchaseDate, in: Limits.earliest...model.today,
            displayedComponents: .date)
          if draft.card.isCredit { Toggle("Pending", isOn: $draft.pending) }
        }
        LabeledContent("Total ($)") {
          TextField("0.00", text: $amount).frame(width: 115).multilineTextAlignment(.trailing)
            .monospacedDigit()
            #if os(iOS)
              .keyboardType(.numbersAndPunctuation)
            #endif
        }
        .disabled(target != nil).onChange(of: amount) { _, _ in confirmedNew = false }
      }
      if !matches.isEmpty {
        VStack(alignment: .leading) {
          if matches.count == 1, let match = matches.first {
            PickButton("Match", match.name, detail: match.amount.usd) { use(match) }
              .help(model.cardName(match.card))
          } else {
            Menu {
              ForEach(matches) { c in
                Button("\(c.name) · \(model.shortCardName(c.card)) · \(c.amount.usd)") { use(c) }
              }
            } label: {
              Text("Match one of \(matches.count) purchases").tappable()
            }.fixedSize().closeTargetGap()
          }
          Toggle("Save as separate purchase", isOn: $confirmedNew)
        }
      } else if let existing, !existing.items.isEmpty && (imported || rows != loadedRows) {
        Text("Saving replaces the previous itemization.").foregroundStyle(Color.subtle)
      } else {
        Text(
          "Default · \(draft.defaultSplit.title(model.members))\nTax and tip follow each person’s items."
        ).font(.callout).foregroundStyle(Color.subtle)
      }
    }
  }

  var summary: some View {
    VStack(alignment: .leading, spacing: 10) {
      LabeledContent("Items", value: sum.usd)
      LabeledContent("Charge", value: charge.amount.usd).bold()
      if target == nil && charge.amount != sum {
        Button("Use item total") { amount = raw(sum) }.disabled(invalidRows || sum <= 0)
      }
      if !rows.isEmpty {
        Divider()
        if invalidRows {
          Text("Check item names and prices. Enter discounts as negative amounts.")
        } else if charge.amount != sum {
          Label(
            "Difference \((charge.amount-sum).usd). Check the lines and the total.",
            systemImage: "exclamationmark.triangle")
        } else if charge.allocations.values.contains(where: { $0 < 0 }) {
          Text("A discount exceeds someone’s share. Check the assignments.")
        } else {
          let balances = charge.allocations
          ForEach(model.members) { m in
            LabeledContent(m.name, value: (balances[m.id] ?? 0).usd)
          }
        }
      }
    }.monospacedDigit()
  }

  func use(_ c: Charge) {
    target = c.id
    original = c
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
  #if os(macOS)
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
  #endif
  func offer(_ data: Data, sample: Bool = false) {
    guard !reading else { return }
    if !rows.isEmpty {
      nextSample = sample
      nextData = data
      askReplace = true
    } else {
      read(data, sample: sample)
    }
  }
  func read(_ data: Data, sample: Bool) {
    #if os(macOS)
      let preview = NSImage(data: data).map { Image(nsImage: $0) }
    #else
      let preview = UIImage(data: data).map { Image(uiImage: $0) }
    #endif
    guard let preview else {
      message = "Try a PNG, JPEG or HEIC image."
      return
    }
    reading = true
    Task { @MainActor in
      defer { reading = false }
      if rows.isEmpty {
        image = preview
        sourceText = ""
        showText = false
        large = false
      }
      do {
        let result = await Task.detached(priority: .userInitiated) { try? ReceiptScan.read(data) }
          .value
        let fallback =
          sample
          && (result?.total != 9600
            || result?.items.map(\.cents) != ReceiptScan.sampleResult.items.map(\.cents))
        guard let scan = fallback ? ReceiptScan.sampleResult : result else {
          throw ReceiptScan.Failure.invalidImage
        }
        guard !scan.items.isEmpty else {
          if rows.isEmpty { sourceText = scan.text }
          message =
            rows.isEmpty
            ? "No prices found. Try a closer crop or enter the items manually."
            : "No prices found. Your draft is unchanged."
          return
        }
        image = preview
        sourceText = scan.text
        large = false
        showText = false
        imported = true
        rows = scan.items.map(DraftItem.init)
        receiptTotal = scan.total
        if target == nil {
          if sample && model.isDemo { draft = model.newCharge(on: BankDemo.Import.dinner.card) }
          draft.name = scan.merchant
          amount = raw(scan.total ?? 0)
        }
        confirmedNew = false
        message =
          fallback
          ? "Loaded sample lines. Review before saving."
          : scan.total.map { "Detected total \($0.usd). Review the lines before saving." }
            ?? "No total found. Enter the amount before saving."
      } catch {
        message =
          "Vision couldn’t read this image. Try a different crop or enter the items manually."
      }
    }
  }
  func save() {
    guard canSave else { return }
    let c = charge
    model.record(c)
    notice = "\(c.name) · \(rows.count) items saved. Your share is \(c.mine.usd)."
    dismiss()
  }
}

#if os(iOS)
  private struct ReceiptCamera: UIViewControllerRepresentable {
    let finish: (Data?) -> Void

    final class Coordinator: NSObject, UIImagePickerControllerDelegate,
      UINavigationControllerDelegate
    {
      let finish: (Data?) -> Void
      init(_ finish: @escaping (Data?) -> Void) { self.finish = finish }
      func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
      func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
      ) {
        let image = info[.originalImage] as? UIImage
        finish(image?.jpegData(compressionQuality: 0.9))
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
      let camera = UIImagePickerController()
      camera.sourceType = .camera
      camera.delegate = context.coordinator
      return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
  }
#endif
