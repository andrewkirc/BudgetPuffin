import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
typealias CoastalPlatformImage = NSImage
#elseif canImport(UIKit)
import PhotosUI
import UIKit
typealias CoastalPlatformImage = UIImage
#endif

private extension Image {
  init(coastalPlatformImage: CoastalPlatformImage) {
    #if os(macOS)
    self.init(nsImage: coastalPlatformImage)
    #else
    self.init(uiImage: coastalPlatformImage)
    #endif
  }
}

// MARK: - Local Draft & Assignment Types (Collision-Free)

struct CoastalDraftItem: Identifiable, Equatable {
  let id: UUID
  var name: String
  var price: String
  var split: ItemSplit

  init(_ item: ReceiptItem) {
    self.id = item.id
    self.name = item.name
    self.price = item.cents == 0 ? "" : coastalDecimalText(item.cents, 2)
    self.split = item.split
  }

  var parsedCents: Int? {
    coastalParseCents(price)
  }

  var item: ReceiptItem {
    ReceiptItem(id: id, name: name, cents: parsedCents ?? 0, split: split)
  }
}

struct CoastalItemAssignmentMenu: View {
  let members: [Member]
  let original: Split
  @Binding var choice: ItemSplit
  var compactTouch: Bool = false

  private var selected: Set<Int> {
    switch choice {
    case .group(let ids): ids
    case .original: original.people
    case .proportional: []
    }
  }

  private var title: String {
    switch choice {
    case .original: original.title(members)
    case .proportional: "Proportional"
    case .group(let ids): Split(people: ids).title(members)
    }
  }

  private var minHeight: CGFloat {
    #if os(iOS)
    compactTouch ? CoastalMetrics.minTouchTarget : 38
    #else
    28
    #endif
  }

  var body: some View {
    Menu {
      Button("Charge default · " + original.title(members)) {
        choice = .original
      }
      Button("Everyone equally") {
        choice = .group(Set(members.map(\.id)))
      }
      Button("Proportional to items") {
        choice = .proportional
      }

      Section("Assign to one person") {
        ForEach(members) { member in
          Button(member.name) {
            choice = .group([member.id])
          }
        }
      }

      if members.count > 2 {
        Section("Split among selected people") {
          ForEach(members) { member in
            Button {
              var ids = selected
              if ids.contains(member.id) {
                ids.remove(member.id)
              } else {
                ids.insert(member.id)
              }
              choice = .group(ids)
            } label: {
              Label(
                member.name,
                systemImage: selected.contains(member.id) ? "checkmark.circle.fill" : "circle"
              )
            }
            .disabled(selected == [member.id])
          }
        }
      }
    } label: {
      HStack(spacing: 5) {
        if choice == .proportional {
          Image(systemName: "percent")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(CoastalPalette.atlanticBlue)
        }
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(
            choice == .proportional ? CoastalPalette.atlanticBlue : CoastalPalette.ink
          )
          .lineLimit(1)
        Spacer(minLength: 4)
        Image(systemName: "chevron.up.chevron.down")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(CoastalPalette.inkTertiary)
      }
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .fill(choice == .proportional ? CoastalPalette.blueTint : CoastalPalette.surfaceSecondary)
      )
      .overlay(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .strokeBorder(
            choice == .proportional
              ? CoastalPalette.atlanticBlue.opacity(0.28)
              : CoastalPalette.hairline,
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
    #if os(macOS)
    .help(title)
    #endif
  }
}

// MARK: - Receipt Studio View

struct ReceiptStudioView: View {
  let target: UUID?

  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  @State private var selectedTarget: UUID?
  @State private var draft = Charge(name: "", amount: 0, card: .chase)
  @State private var rows: [CoastalDraftItem] = []
  @State private var loadedRows: [CoastalDraftItem] = []
  @State private var amountText = ""
  @State private var image: CoastalPlatformImage?
  @State private var sourceText = ""
  @State private var reading = false
  @State private var message = ""
  @State private var showText = false
  @State private var zoomed = false
  @State private var imported = false
  @State private var hasStarted = false
  @State private var confirmedNew = false
  @State private var receiptTotal: Int?
  @State private var askReplace = false
  @State private var nextData: Data?
  @State private var overDrop = false
  @State private var compactPane = 0  // 0 = Items, 1 = Receipt preview
  @State private var showFileImporter = false

  #if os(iOS)
  @State private var selectedPhotoItem: PhotosPickerItem?
  #endif

  init(target: UUID? = nil) {
    self.target = target
  }

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private var existing: Charge? {
    store.plan.charges.first { $0.id == selectedTarget }
  }

  private var sum: Int {
    rows.reduce(0) { $0 + $1.item.cents }
  }

  private var charge: Charge {
    var copy = draft
    copy.amount = coastalParseCents(amountText) ?? 0
    copy.items = rows.map(\.item)
    return copy
  }

  private var invalidRows: Bool {
    rows.isEmpty
      || rows.contains { row in
        row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || row.parsedCents == nil
          || row.item.cents == 0
      }
  }

  private var matches: [Charge] {
    guard selectedTarget == nil, let total = coastalParseCents(amountText), total > 0 else {
      return []
    }
    return store.plan.charges.filter { $0.amount == total }
  }

  private var hasNegativeAllocation: Bool {
    charge.allocations.values.contains { $0 < 0 }
  }

  private var canSave: Bool {
    !reading
      && !invalidRows
      && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && charge.amount > 0
      && sum == charge.amount
      && !hasNegativeAllocation
      && (matches.isEmpty || confirmedNew)
  }

  private var privacyCaption: String {
    "Apple Vision runs on-device. Photos stay local and are discarded on close."
  }

  var body: some View {
    Group {
      if isCompact {
        compactLayout
      } else {
        wideLayout
      }
    }
    .background(CoastalPalette.canvas)
    .onAppear {
      guard !hasStarted else { return }
      hasStarted = true
      selectedTarget = target
      if let found = store.plan.charges.first(where: { $0.id == target }) {
        use(found)
      } else {
        draft = store.plan.newCharge()
      }
    }
    .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $overDrop, perform: handleDrop)
    .fileImporter(
      isPresented: $showFileImporter,
      allowedContentTypes: [.image],
      allowsMultipleSelection: false
    ) { result in
      switch result {
      case .success(let urls):
        if let url = urls.first {
          openSecurityScopedFile(url)
        }
      case .failure:
        message = "Couldn’t open that file. Try another PNG, JPEG, or HEIC image."
      }
    }
    #if os(iOS)
    .onChange(of: selectedPhotoItem) { _, newItem in
      guard let newItem else { return }
      Task {
        if let data = try? await newItem.loadTransferable(type: Data.self) {
          await MainActor.run {
            offer(data)
          }
        } else {
          await MainActor.run {
            message = "Couldn’t load that photo. Try another image or screenshot."
          }
        }
        await MainActor.run {
          selectedPhotoItem = nil
        }
      }
    }
    #endif
    .alert("Replace the current items?", isPresented: $askReplace) {
      Button("Cancel", role: .cancel) {
        nextData = nil
      }
      Button("Read new image") {
        if let data = nextData {
          read(data)
        }
        nextData = nil
      }
    } message: {
      Text("This replaces your draft lines. Your saved charge stays unchanged until you save.")
    }
  }

  // MARK: - Wide Layout (macOS & Regular iPad)

  private var wideLayout: some View {
    VStack(alignment: .leading, spacing: 14) {
      wideHeader
      Divider().overlay(CoastalPalette.hairline)

      HStack(alignment: .top, spacing: 18) {
        previewPane
          .frame(width: 280)

        Divider().overlay(CoastalPalette.hairline)

        VStack(alignment: .leading, spacing: 12) {
          destinationCard
          itemsToolbar
          wideItemsTable
          allocationSummaryCard
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .disabled(reading)

      Divider().overlay(CoastalPalette.hairline)
      wideFooter
    }
    .padding(20)
    #if os(macOS)
    .frame(minWidth: 900, idealWidth: 960, minHeight: 640, idealHeight: 700)
    #endif
  }

  private var wideHeader: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Itemize receipt")
          .font(.title2.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
        Text("Scan a receipt or email screenshot with on-device Apple Vision")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
      }

      Spacer(minLength: 8)

      Menu {
        Button("Restaurant receipt · $96.00") {
          offer(ReceiptScan.sample())
        }
        Button("Email screenshot · $82.00") {
          offer(ReceiptScan.emailSample())
        }
      } label: {
        Label("Samples", systemImage: "sparkles.rectangle.stack")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

      #if os(iOS)
      PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
        Label("Photos", systemImage: "photo.on.rectangle")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      #endif

      Button {
        pasteFromClipboard()
      } label: {
        Label("Paste", systemImage: "doc.on.clipboard")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      #if os(macOS)
      .keyboardShortcut("v", modifiers: [.command, .shift])
      #endif

      Button {
        chooseImageFile()
      } label: {
        Label("Choose image…", systemImage: "folder")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      #if os(macOS)
      .keyboardShortcut("o")
      #endif
    }
    .disabled(reading)
  }

  private var wideFooter: some View {
    HStack(spacing: 12) {
      if reading {
        ProgressView()
          .controlSize(.small)
        Text("Reading receipt with Apple Vision on-device…")
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
      } else if !message.isEmpty {
        Label(message, systemImage: "info.circle")
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .lineLimit(2)
      } else {
        Label("Balances to exact cents before saving.", systemImage: "checkmark.seal")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkTertiary)
      }

      Spacer(minLength: 8)

      Button("Cancel") {
        dismiss()
      }
      .buttonStyle(CoastalSecondaryButtonStyle())
      .keyboardShortcut(.cancelAction)

      Button(existing == nil ? "Save charge" : "Update charge") {
        save()
      }
      .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral))
      .keyboardShortcut(.defaultAction)
      .disabled(!canSave)
      .opacity(canSave ? 1.0 : 0.45)
    }
  }

  // MARK: - Compact Layout (iPhone Sheet)

  private var compactLayout: some View {
    NavigationStack {
      VStack(spacing: 0) {
        compactScanBar
          .padding(.horizontal, 16)
          .padding(.top, 10)
          .padding(.bottom, 8)

        Picker("Studio view", selection: $compactPane) {
          Text("Items (\(rows.count))").tag(0)
          Text("Receipt preview").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)

        if reading {
          HStack(spacing: 8) {
            ProgressView()
            Text("Reading receipt on-device…")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 10)
          .background(CoastalPalette.surfaceTint)
        } else if !message.isEmpty {
          CoastalNoticeBanner(message, icon: "doc.viewfinder", tone: .teal) {
            message = ""
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
        }

        if compactPane == 0 {
          ScrollView {
            VStack(alignment: .leading, spacing: 14) {
              destinationCard
              itemsToolbar
              compactItemsList
              allocationSummaryCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
          }
          .disabled(reading)
        } else {
          previewPane
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
            .disabled(reading)
        }
      }
      .background(CoastalPalette.canvas)
      .navigationTitle("Receipt Studio")
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") {
            dismiss()
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(existing == nil ? "Save" : "Update") {
            save()
          }
          .fontWeight(.semibold)
          .disabled(!canSave)
        }
      }
    }
  }

  private var compactScanBar: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        #if os(iOS)
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
          Label("Photos", systemImage: "photo.on.rectangle")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal))
        #endif

        Button {
          chooseImageFile()
        } label: {
          Label("Files", systemImage: "folder")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Button {
          pasteFromClipboard()
        } label: {
          Label("Paste", systemImage: "doc.on.clipboard")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Button {
          offer(ReceiptScan.sample())
        } label: {
          Label("Restaurant $96", systemImage: "fork.knife")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Button {
          offer(ReceiptScan.emailSample())
        } label: {
          Label("Email $82", systemImage: "envelope.open")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())
      }
    }
    .disabled(reading)
  }

  // MARK: - Preview Pane (Image & Recognized Vision OCR Text)

  private var previewPane: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let image {
        HStack(spacing: 8) {
          Picker("Preview mode", selection: $showText) {
            Text("Image").tag(false)
            Text("OCR Text").tag(true)
          }
          .labelsHidden()
          .pickerStyle(.segmented)

          if !showText {
            Button {
              zoomed.toggle()
            } label: {
              Image(systemName: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CoastalPalette.ink)
                .frame(width: zoomButtonSize, height: zoomButtonSize)
                .background(CoastalPalette.surface, in: Circle())
                .overlay(Circle().strokeBorder(CoastalPalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(zoomed ? "Zoom out" : "Zoom in")
          }
        }

        if showText {
          ScrollView {
            Text(sourceText.isEmpty ? "No text recognized." : sourceText)
              .font(.system(.caption, design: .monospaced))
              .foregroundStyle(CoastalPalette.ink)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(12)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(CoastalPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
          )
        } else {
          ScrollView([.vertical, .horizontal]) {
            Image(coastalPlatformImage: image)
              .resizable()
              .scaledToFit()
              .frame(width: zoomed ? 560 : (isCompact ? 320 : 256))
              .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
              .padding(6)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(CoastalPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
          )
        }
      } else {
        VStack(spacing: 14) {
          Image(systemName: "doc.viewfinder")
            .font(.system(size: 36, weight: .medium))
            .foregroundStyle(CoastalPalette.fjordTeal)
            .frame(width: 64, height: 64)
            .background(CoastalPalette.surfaceTint, in: Circle())

          VStack(spacing: 4) {
            Text("Scan a receipt or screenshot")
              .font(.headline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
              .multilineTextAlignment(.center)
            Text(dropInstruction)
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
              .multilineTextAlignment(.center)
          }

          VStack(spacing: 8) {
            Button {
              offer(ReceiptScan.sample())
            } label: {
              Label("Sample restaurant · $96", systemImage: "fork.knife")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: !isCompact))

            Button {
              offer(ReceiptScan.emailSample())
            } label: {
              Label("Sample email order · $82", systemImage: "envelope.open")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: !isCompact))
          }
          .frame(maxWidth: 230)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          RoundedRectangle(cornerRadius: CoastalMetrics.cardRadius, style: .continuous)
            .fill(overDrop ? CoastalPalette.surfaceTint : CoastalPalette.surface)
        )
        .overlay(
          RoundedRectangle(cornerRadius: CoastalMetrics.cardRadius, style: .continuous)
            .stroke(
              overDrop ? CoastalPalette.fjordTeal : CoastalPalette.hairline,
              style: StrokeStyle(lineWidth: overDrop ? 2 : 1, dash: [6, 4])
            )
        )
      }

      HStack(alignment: .top, spacing: 8) {
        Image(systemName: "lock.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(CoastalPalette.fjordTeal)
          .padding(.top, 2)
        Text(privacyCaption)
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(CoastalPalette.surfaceSecondary)
      )
    }
  }

  private var dropInstruction: String {
    #if os(macOS)
    "Drop a photo or email screenshot here, paste with ⇧⌘V, or try a built-in sample."
    #else
    "Pick from Photos or Files, paste from clipboard, or try a built-in sample."
    #endif
  }

  // MARK: - Destination Charge & Matcher

  private var destinationCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Text("Apply to")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.inkSecondary)

        Picker(
          "Apply to",
          selection: Binding(
            get: { selectedTarget },
            set: { newID in
              guard newID != selectedTarget else { return }
              if let found = store.plan.charges.first(where: { $0.id == newID }) {
                use(found)
              } else {
                if !imported && rows == loadedRows {
                  rows = []
                  loadedRows = []
                }
                selectedTarget = nil
                draft = store.plan.newCharge(on: draft.card, name: draft.name)
                if let receiptTotal {
                  amountText = coastalDecimalText(receiptTotal, 2)
                }
              }
              confirmedNew = false
            }
          )
        ) {
          Text("New card charge").tag(UUID?.none)
          ForEach(store.plan.charges) { c in
            Text(
              "\(c.name) · \(c.amount.usd) · \(c.card.rawValue)\(c.pending ? " · Pending" : "")"
            )
            .tag(Optional(c.id))
          }
        }
        .labelsHidden()
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      if isCompact {
        VStack(spacing: 8) {
          merchantField
          HStack(spacing: 8) {
            cardPicker
            totalField.frame(width: 112)
          }
        }
      } else {
        HStack(spacing: 8) {
          merchantField
          cardPicker.frame(width: 210)
          totalField.frame(width: 108)
        }
      }

      if !matches.isEmpty {
        matchBanner
      } else if let existing, !existing.items.isEmpty && (imported || rows != loadedRows) {
        Label(
          "Saving replaces the previous itemization on \(existing.name).",
          systemImage: "arrow.triangle.2.circlepath"
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
      } else {
        Text(
          "Default split: \(draft.defaultSplit.title(store.plan.members)) · Tax, tip, and discounts follow each person’s items."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
      }
    }
    .ledgerCard(padding: 12)
  }

  private var merchantField: some View {
    TextField("Merchant", text: $draft.name)
      .textFieldStyle(.plain)
      .font(.subheadline.weight(.medium))
      .foregroundStyle(CoastalPalette.ink)
      .padding(.horizontal, 10)
      .frame(minHeight: fieldMinHeight)
      .background(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .fill(CoastalPalette.surfaceSecondary)
      )
      .overlay(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
      )
  }

  private var cardPicker: some View {
    Picker("Card", selection: $draft.card) {
      ForEach(Card.allCases) { card in
        Text(card.rawValue).tag(card)
      }
    }
    .labelsHidden()
    .disabled(selectedTarget != nil)
    .onChange(of: draft.card) { _, card in
      if selectedTarget == nil {
        draft.cardShare = store.plan.cardSplits[card]
        draft.overrideShare = nil
      }
    }
  }

  private var totalField: some View {
    HStack(spacing: 4) {
      Text("$")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(CoastalPalette.inkTertiary)
      TextField("0.00", text: $amountText)
        .textFieldStyle(.plain)
        .multilineTextAlignment(.trailing)
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(CoastalPalette.ink)
        .disabled(selectedTarget != nil)
        .onChange(of: amountText) { _, _ in
          confirmedNew = false
        }
        #if os(iOS)
        .keyboardType(.decimalPad)
        #endif
    }
    .padding(.horizontal, 10)
    .frame(minHeight: fieldMinHeight)
    .background(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .fill(selectedTarget == nil ? CoastalPalette.surfaceSecondary : CoastalPalette.surfaceSecondary.opacity(0.6))
    )
    .overlay(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
    )
  }

  private var matchBanner: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "link.badge.plus")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(CoastalPalette.fjordTeal)
        Text("Matching posted charge found")
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.fjordTeal)
        Spacer()
      }

      if matches.count == 1, let match = matches.first {
        Button {
          use(match)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
            Text("Match \(match.name) · \(match.amount.usd) (\(match.card.rawValue))")
              .lineLimit(2)
              .multilineTextAlignment(.leading)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: !isCompact))
      } else {
        Menu {
          ForEach(matches) { c in
            Button("\(c.name) · \(c.card.rawValue) · \(c.amount.usd)") {
              use(c)
            }
          }
        } label: {
          Label("Match one of \(matches.count) charges", systemImage: "link")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: !isCompact))
      }

      Toggle("Save as separate purchase", isOn: $confirmedNew)
        .tint(CoastalPalette.fjordTeal)
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.ink)
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(CoastalPalette.surfaceTint)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(CoastalPalette.fjordTeal.opacity(0.32), lineWidth: 1)
    )
  }

  // MARK: - Items Toolbar & Editors

  private var itemsToolbar: some View {
    HStack(spacing: 8) {
      Text("Line items")
        .font(.headline.weight(.semibold))
        .foregroundStyle(CoastalPalette.ink)

      if !rows.isEmpty {
        CoastalBadge("\(rows.count)", tone: .neutral)
      }

      Spacer(minLength: 8)

      Menu {
        Button("Charge default") { assignAll(.original) }
        Button("Everyone equally") {
          assignAll(.group(Set(store.plan.members.map(\.id))))
        }
        Divider()
        ForEach(store.plan.members) { member in
          Button(member.name) { assignAll(.group([member.id])) }
        }
      } label: {
        Label("Assign all", systemImage: "person.2")
          .font(.caption.weight(.semibold))
          .foregroundStyle(rows.isEmpty ? CoastalPalette.inkTertiary : CoastalPalette.ink)
          .padding(.horizontal, 10)
          .frame(minHeight: compactButtonMinHeight)
          .background(CoastalPalette.surface, in: Capsule(style: .continuous))
          .overlay(Capsule(style: .continuous).strokeBorder(CoastalPalette.hairline, lineWidth: 1))
      }
      .buttonStyle(.plain)
      .disabled(rows.isEmpty)

      Button {
        rows.append(CoastalDraftItem(ReceiptItem(name: "", cents: 0)))
      } label: {
        Label("Add item", systemImage: "plus")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: !isCompact))
    }
  }

  private var wideItemsTable: some View {
    VStack(spacing: 6) {
      HStack(spacing: 8) {
        Text("Description")
          .frame(maxWidth: .infinity, alignment: .leading)
        Text("Amount ($)")
          .frame(width: 96, alignment: .trailing)
        Text("Share with")
          .frame(width: 156, alignment: .leading)
        Spacer().frame(width: 28)
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(CoastalPalette.inkSecondary)
      .padding(.horizontal, 6)

      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 8) {
            ForEach($rows) { $row in
              HStack(spacing: 8) {
                TextField("Item description", text: $row.name)
                  .textFieldStyle(.plain)
                  .font(.subheadline)
                  .foregroundStyle(CoastalPalette.ink)
                  .padding(.horizontal, 8)
                  .frame(minHeight: 30)
                  .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                      .fill(CoastalPalette.surface)
                  )
                  .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                      .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
                  )

                TextField("0.00", text: $row.price)
                  .textFieldStyle(.plain)
                  .multilineTextAlignment(.trailing)
                  .font(.subheadline.weight(.medium))
                  .monospacedDigit()
                  .foregroundStyle(
                    (row.parsedCents ?? 0) < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
                  )
                  .padding(.horizontal, 8)
                  .frame(width: 96, height: 30)
                  .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                      .fill(CoastalPalette.surface)
                  )
                  .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                      .strokeBorder(
                        row.parsedCents == nil && !row.price.isEmpty
                          ? CoastalPalette.cliffCrimson
                          : CoastalPalette.hairline,
                        lineWidth: 1
                      )
                  )

                CoastalItemAssignmentMenu(
                  members: store.plan.members,
                  original: draft.defaultSplit,
                  choice: $row.split
                )
                .frame(width: 156)

                Button {
                  let id = row.id
                  rows.removeAll { $0.id == id }
                } label: {
                  Image(systemName: "minus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(CoastalPalette.inkTertiary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(row.name.isEmpty ? "item" : row.name)")
              }
              .id(row.id)
            }

            if rows.isEmpty {
              VStack(spacing: 8) {
                Text("Scan a receipt image or add a line manually.")
                  .font(.subheadline)
                  .foregroundStyle(CoastalPalette.inkSecondary)
                Text("Enter discounts as negative amounts (for example, -6.50).")
                  .font(.caption)
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 34)
            }
          }
          .padding(4)
        }
        .onChange(of: rows.count) { oldCount, newCount in
          if newCount == oldCount + 1, let last = rows.last {
            withAnimation {
              proxy.scrollTo(last.id, anchor: .bottom)
            }
          }
        }
      }
    }
    .frame(maxHeight: .infinity)
  }

  private var compactItemsList: some View {
    VStack(spacing: 0) {
      if rows.isEmpty {
        VStack(spacing: 10) {
          Text("Scan a receipt or tap Add item to start.")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.ink)
          Text("Enter discounts as negative amounts (e.g. -6.50).")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)

          HStack(spacing: 8) {
            Button {
              offer(ReceiptScan.sample())
            } label: {
              Label("Restaurant · $96", systemImage: "fork.knife")
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))

            Button {
              offer(ReceiptScan.emailSample())
            } label: {
              Label("Email · $82", systemImage: "envelope")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }
          .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
      } else {
        ForEach(Array($rows.enumerated()), id: \.element.id) { index, $row in
          VStack(spacing: 8) {
            HStack(spacing: 8) {
              TextField("Item description", text: $row.name)
                .textFieldStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CoastalPalette.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: CoastalMetrics.minTouchTarget)
                .background(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .fill(CoastalPalette.surfaceSecondary)
                )

              TextField("0.00", text: $row.price)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(
                  (row.parsedCents ?? 0) < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
                )
                .padding(.horizontal, 10)
                .frame(width: 96, height: CoastalMetrics.minTouchTarget)
                .background(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .fill(CoastalPalette.surfaceSecondary)
                )
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
            }

            HStack(spacing: 8) {
              CoastalItemAssignmentMenu(
                members: store.plan.members,
                original: draft.defaultSplit,
                choice: $row.split,
                compactTouch: true
              )

              Button(role: .destructive) {
                let id = row.id
                rows.removeAll { $0.id == id }
              } label: {
                Image(systemName: "trash")
                  .font(.system(size: 14, weight: .semibold))
                  .foregroundStyle(CoastalPalette.cliffCrimson)
                  .frame(width: CoastalMetrics.minTouchTarget, height: CoastalMetrics.minTouchTarget)
                  .background(CoastalPalette.crimsonTint, in: Circle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Remove \(row.name.isEmpty ? "item" : row.name)")
            }
          }
          .padding(.vertical, 10)

          if index < rows.count - 1 {
            Divider().overlay(CoastalPalette.hairline)
          }
        }
      }
    }
    .ledgerCard(padding: 12)
  }

  // MARK: - Live Per-Member Allocation Summary

  private var allocationSummaryCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        HStack(spacing: 6) {
          Text("Items")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.inkSecondary)
          CoastalMoneyText(sum, size: 15, weight: .bold)
        }

        Spacer(minLength: 8)

        if selectedTarget == nil && !isCompact {
          Button("Use item total") {
            amountText = coastalDecimalText(sum, 2)
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
          .disabled(invalidRows || sum <= 0)
        }

        HStack(spacing: 6) {
          Text("Charge")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.inkSecondary)
          CoastalMoneyText(charge.amount, size: 15, weight: .bold)
        }
      }

      if selectedTarget == nil && isCompact {
        Button("Use item total (\(sum.usd))") {
          amountText = coastalDecimalText(sum, 2)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        .frame(maxWidth: .infinity)
        .disabled(invalidRows || sum <= 0)
      }

      if !rows.isEmpty {
        Divider().overlay(CoastalPalette.hairline)

        if invalidRows {
          Label(
            "Check item names and non-zero amounts. Enter discounts as negative amounts.",
            systemImage: "exclamationmark.triangle.fill"
          )
          .font(.caption.weight(.medium))
          .foregroundStyle(CoastalPalette.beaconAmber)
        } else if charge.amount != sum {
          Label(
            "Difference \((charge.amount - sum).usd). Match the line items to the charge total.",
            systemImage: "exclamationmark.triangle.fill"
          )
          .font(.caption.weight(.medium))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.beaconAmber)
        } else if hasNegativeAllocation {
          Label(
            "A discount exceeds someone’s share. Adjust item assignments.",
            systemImage: "exclamationmark.octagon.fill"
          )
          .font(.caption.weight(.medium))
          .foregroundStyle(CoastalPalette.cliffCrimson)
        } else {
          let balances = charge.allocations
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
              ForEach(store.plan.members) { member in
                let meta =
                  store.memberMeta[member.id] ?? MemberProfileMeta.defaultMeta(for: member.id)
                let memberCents = balances[member.id] ?? 0
                HStack(spacing: 7) {
                  CoastalMemberAvatar(name: member.name, colorIndex: meta.accentIndex, size: 24)
                  Text(member.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CoastalPalette.inkSecondary)
                  CoastalMoneyText(memberCents, size: 14, weight: .bold)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CoastalPalette.surfaceSecondary, in: Capsule(style: .continuous))
                .overlay(
                  Capsule(style: .continuous)
                    .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
                )
              }
            }
          }
        }
      }
    }
    .ledgerCard(padding: 12)
  }

  // MARK: - Actions & Vision Pipeline

  private func use(_ existingCharge: Charge) {
    selectedTarget = existingCharge.id
    draft = existingCharge
    amountText = coastalDecimalText(existingCharge.amount, 2)
    if !imported && rows == loadedRows {
      rows = existingCharge.items.map(CoastalDraftItem.init)
      loadedRows = rows
    } else {
      imported = true
    }
  }

  private func assignAll(_ split: ItemSplit) {
    for i in rows.indices where rows[i].split != .proportional {
      rows[i].split = split
    }
  }

  private func chooseImageFile() {
    #if os(macOS)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url {
      openFile(url)
    }
    #else
    showFileImporter = true
    #endif
  }

  private func pasteFromClipboard() {
    #if os(macOS)
    if let img = NSImage(pasteboard: .general), let data = img.tiffRepresentation {
      offer(data)
    } else if let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self]) as? [URL],
      let url = urls.first
    {
      openFile(url)
    } else {
      message = "Copy a receipt image first, or choose a photo."
    }
    #elseif canImport(UIKit)
    if let img = UIPasteboard.general.image,
      let data = img.pngData() ?? img.jpegData(compressionQuality: 0.92)
    {
      offer(data)
    } else {
      message = "Copy a receipt image first, or pick one from Photos or Files."
    }
    #endif
  }

  private func openFile(_ url: URL) {
    guard url.isFileURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
      message = "Couldn’t open that file. Choose a local PNG, JPEG, or HEIC image."
      return
    }
    offer(data)
  }

  private func openSecurityScopedFile(_ url: URL) {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
      message = "Couldn’t read that file. Try another image."
      return
    }
    offer(data)
  }

  private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
    guard !reading, let provider = providers.first else { return false }
    if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
        Task { @MainActor in
          if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
            openSecurityScopedFile(url)
          } else {
            message = "Couldn’t read that file. Try Choose image."
          }
        }
      }
    } else {
      provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        Task { @MainActor in
          if let data {
            offer(data)
          } else {
            message = "Try a PNG, JPEG, or HEIC image."
          }
        }
      }
    }
    return true
  }

  private func offer(_ data: Data) {
    guard !reading else { return }
    if !rows.isEmpty {
      nextData = data
      askReplace = true
    } else {
      read(data)
    }
  }

  private func read(_ data: Data) {
    guard let preview = CoastalPlatformImage(data: data) else {
      message = "Try a PNG, JPEG, or HEIC image."
      return
    }
    reading = true
    Task { @MainActor in
      defer { reading = false }
      do {
        let scan = try await Task.detached(priority: .userInitiated) {
          try ReceiptScan.read(data)
        }.value
        image = preview
        sourceText = scan.text
        zoomed = false
        showText = false
        guard !scan.items.isEmpty else {
          message = "No prices found. Try a closer crop or enter the items manually."
          return
        }
        imported = true
        rows = scan.items.map(CoastalDraftItem.init)
        receiptTotal = scan.total
        if selectedTarget == nil {
          draft.name = scan.merchant
          amountText = scan.total.map { coastalDecimalText($0, 2) } ?? ""
        }
        confirmedNew = false
        compactPane = 0
        message =
          scan.total.map { "Detected total \($0.usd). Review the lines before saving." }
          ?? "No total found. Confirm the charge amount before saving."
      } catch {
        message =
          "Vision couldn’t read this image. Try a different crop or enter the items manually."
      }
    }
  }

  private func save() {
    guard canSave else { return }
    let saved = charge
    if let index = store.plan.charges.firstIndex(where: { $0.id == selectedTarget }) {
      store.plan.charges[index] = saved
    } else {
      store.plan.charges.insert(saved, at: 0)
    }
    store.setNoticePublic(
      "\(saved.name) · \(rows.count) items saved. Your share is \(saved.mine.usd).",
      kind: .success
    )
    store.triggerCelebration()
    dismiss()
  }

  // MARK: - Sizing Helpers

  private var fieldMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    32
    #endif
  }

  private var compactButtonMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    28
    #endif
  }

  private var zoomButtonSize: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    28
    #endif
  }
}
