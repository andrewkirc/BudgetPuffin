import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
  import PhotosUI
  import UIKit
#else
  import AppKit
#endif

// Itemize a receipt photo or an email screenshot. Lines are read on the
// device, corrected by hand, shared out person by person, and saved to a new
// card charge or one that already exists. Nothing is saved until every cent
// has an owner.
struct ReceiptStudio: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.dismiss) private var dismiss
  @State private var session: ReceiptSession
  @State private var width: CGFloat = 0
  @State private var importing = false
  @State private var overDrop = false
  #if os(iOS)
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
  #endif

  init(target: UUID?, preset: ReceiptStudioPreset = .none) {
    _session = State(initialValue: ReceiptSession(target: target, preset: preset))
  }

  private var twoColumns: Bool { deck == .desk || (width == 0 ? deck == .pad : width >= 640) }
  private var saveTitle: String { session.target == nil ? "Save charge" : "Update charge" }

  var body: some View {
    SheetScaffold(
      session.existing.map { "Itemize \($0.name)" } ?? "Itemize a receipt",
      subtitle: deck == .phone
        ? "Read on this device. Check each line, then share it out."
        : "Read on this device. Check each line, give it an owner, and save when every cent adds up.",
      icon: "doc.viewfinder", tone: .beak, width: 920,
      primary: deck == .desk
        ? SheetAction(saveTitle, enabled: session.canSave) { session.save() } : nil
    ) {
      Group {
        if deck == .desk {
          desk
        } else if twoColumns {
          pad
        } else {
          phone
        }
      }
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if deck != .desk { touchBar }
    }
    .onAppear { session.start(model) }
    .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $overDrop, perform: drop)
    .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
      if case .success(let url) = result { open(url) }
    }
    .alert(
      "Replace the current lines?",
      isPresented: Binding(get: { session.askReplace }, set: { session.askReplace = $0 })
    ) {
      Button("Cancel", role: .cancel) { session.cancelReplace() }
      Button("Read the new receipt") { session.confirmReplace() }
    } message: {
      Text("This replaces your draft lines. A saved charge stays as it is until you save again.")
    }
    #if os(iOS)
      .onChange(of: photo) { _, item in
        guard let item else { return }
        Task { @MainActor in
          if let data = try? await item.loadTransferable(type: Data.self) {
            session.offer(data)
          } else {
            say("That photo could not be opened. Try another, or a screenshot.", .coral)
          }
          photo = nil
        }
      }
      .fullScreenCover(isPresented: $camera) {
        ReceiptCamera { data in session.offer(data) }.ignoresSafeArea()
      }
      .presentationSizing(.page)
    #endif
    .accessibilityIdentifier("sheet.receipt")
  }

  // MARK: Layouts

  // A wide studio for the Mac dialog: the picture on the left, the receipt
  // and the people on the right. The lines scroll inside the paper.
  private var desk: some View {
    HStack(alignment: .top, spacing: Space.l + 4) {
      ReceiptSourcePanel(session: session, overDrop: overDrop, viewerHeight: nil) { sources }
        .frame(width: 300).frame(maxHeight: .infinity, alignment: .top)
      Rectangle().fill(Palette.line).frame(width: 1).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Space.m) {
        if session.members.count > 1 { plates }
        destination
        toolbar
        ReceiptPaper(session: session, scrolls: true, wide: true)
      }
      .frame(maxWidth: .infinity)
    }
    .frame(height: 576).padding(.bottom, 2)
    .disabled(session.reading)
  }

  // Two columns with touch-sized rows. The whole sheet scrolls.
  private var pad: some View {
    HStack(alignment: .top, spacing: Space.l + 4) {
      ReceiptSourcePanel(session: session, overDrop: overDrop, viewerHeight: 520) { sources }
        .frame(width: min(380, max(280, width * 0.36)))
      VStack(alignment: .leading, spacing: Space.m) {
        if session.members.count > 1 { plates }
        destination
        toolbar
        ReceiptPaper(session: session, scrolls: false, wide: width >= 860)
      }
      .frame(maxWidth: .infinity)
    }
  }

  // One column. Save and the total stay pinned at the bottom.
  private var phone: some View {
    VStack(alignment: .leading, spacing: Space.l) {
      ReceiptSourcePanel(
        session: session, overDrop: overDrop, viewerHeight: 340, foldable: !session.lines.isEmpty
      ) { sources }
      destination
      if session.members.count > 1 && !session.lines.isEmpty { plates }
      toolbar
      ReceiptPaper(session: session, scrolls: false, wide: false)
    }
  }

  // MARK: Pieces

  private var plates: some View {
    let c = session.charge
    return VStack(alignment: .leading, spacing: Space.s) {
      HStack {
        Overline("At the table")
        Spacer()
        if deck != .phone {
          Text("Drag a line by its handle onto a plate, or tap its owner.")
            .font(.caption).foregroundStyle(Palette.ink3).lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      ReceiptPlates(
        members: session.members, amounts: c.allocations, total: max(session.sum, 1),
        dropEnabled: deck != .phone, compact: deck == .desk
      ) { id, split in
        withAnimation(.snappy) { session.assign(id, split) }
      }
    }
  }

  private var destination: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      if deck == .desk {
        HStack(alignment: .top, spacing: Space.m) {
          applyField
          cardField.frame(width: 190)
          totalField.frame(width: 128)
        }
      } else {
        applyField
        HStack(alignment: .top, spacing: Space.m) {
          cardField
          totalField.frame(width: deck == .phone ? 132 : 150)
        }
      }
      destinationNote
    }
  }

  private var applyField: some View {
    let s = session
    var targets: [(value: UUID?, title: String)] = [(nil, "New card charge")]
    for c in s.plan.charges {
      targets.append(
        (c.id, "\(c.name) · \(c.amount.usd) · \(c.card.rawValue)\(c.pending ? " · Pending" : "")"))
    }
    return ChoiceField(
      "Apply to", selection: Binding(get: { s.target }, set: { s.choose($0) }), options: targets
    )
    .accessibilityIdentifier("receipt.applyTo")
  }

  private var cardField: some View {
    let s = session
    return ChoiceField(
      "Card", selection: Binding(get: { s.draft.card }, set: { s.setCard($0) }),
      options: Card.allCases.map { ($0, $0.rawValue) }
    )
    .disabled(s.target != nil)
    .accessibilityIdentifier("receipt.card")
  }

  private var totalField: some View {
    let s = session
    let locked = s.target != nil
    return Field("Total") {
      HStack(spacing: 4) {
        Text("$").foregroundStyle(Palette.ink2)
        TextField(
          "Total", text: Binding(get: { s.amount }, set: { s.amount = $0; s.confirmedNew = false }),
          prompt: Text("0.00")
        )
        .textFieldStyle(.plain).multilineTextAlignment(.trailing)
        .font(Typo.round(.body, .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
        #if os(iOS)
          .keyboardType(.decimalPad)
        #endif
        .accessibilityLabel("Charge total")
        .accessibilityIdentifier("receipt.total")
        if locked {
          Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.ink3)
            .accessibilityLabel("Fixed by the existing charge")
        }
      }
    }
    .disabled(locked)
  }

  @ViewBuilder private var destinationNote: some View {
    let s = session
    if !s.matches.isEmpty {
      Callout(
        s.matches.count == 1
          ? "Same total as a charge you already have"
          : "Same total as \(s.matches.count) charges you already have",
        message: deck == .desk ? nil : "Itemize that charge instead, so the purchase is not counted twice.",
        tone: .sun, icon: "link.circle.fill"
      ) {
        FlowRow(spacing: Space.m, lineSpacing: Space.s) {
          if s.matches.count == 1, let match = s.matches.first {
            Button("Match \(match.name) · \(match.amount.usd)") {
              withAnimation(.snappy) { s.use(match) }
            }
            .buttonStyle(.puffin(.primary, compact: true))
            .accessibilityHint("Itemizes the existing charge instead of adding a new one")
            .accessibilityIdentifier("receipt.match")
          } else {
            Menu {
              ForEach(s.matches) { c in
                Button("\(c.name) · \(c.card.rawValue) · \(c.amount.usd)") {
                  withAnimation(.snappy) { s.use(c) }
                }
              }
            } label: {
              Label("Match one of \(s.matches.count) charges", systemImage: "chevron.down")
            }
            .menuIndicator(.hidden).fixedSize()
            .buttonStyle(.puffin(.primary, compact: true))
            .accessibilityIdentifier("receipt.match")
          }
          ToggleRow(
            "Save as a separate purchase",
            isOn: Binding(get: { s.confirmedNew }, set: { s.confirmedNew = $0 }), tone: .sun
          )
          .fixedSize()
          .accessibilityIdentifier("receipt.separate")
        }
      }
    } else if s.replacesItems {
      hint("arrow.triangle.2.circlepath", .sun, "Saving replaces this charge’s earlier itemization.")
    } else if s.target != nil {
      hint(
        "lock.fill", .neutral,
        "The amount and card come from the charge. The lines must add up to \(s.charge.amount.usd).")
    } else if s.members.count > 1 {
      hint(
        "person.2.fill", .neutral,
        "Card default · \(s.draft.defaultSplit.title(s.members)). Tax and tip follow each person’s items.")
    }
  }
  private func hint(_ icon: String, _ tone: Tone, _ text: String) -> some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: icon).foregroundStyle(tone == .neutral ? Palette.ink3 : tone.ink)
    }
    .font(Typo.small).foregroundStyle(Palette.ink2)
    .accessibilityIdentifier("receipt.destinationNote")
  }

  private var toolbar: some View {
    let s = session
    return HStack(spacing: Space.s) {
      VStack(alignment: .leading, spacing: 1) {
        Text("Lines").font(Typo.cardTitle).foregroundStyle(Palette.ink)
        Text(s.lines.isEmpty ? "None yet" : "\(s.lines.count) on the receipt")
          .font(Typo.small).foregroundStyle(Palette.ink2)
      }
      Spacer(minLength: Space.s)
      if s.members.count > 1 {
        Menu {
          Button("Card default · \(s.draft.defaultSplit.title(s.members))") { s.assignAll(.original) }
          Button("Everyone equally") { s.assignAll(.group(Set(s.members.map(\.id)))) }
          Section("One person") {
            ForEach(s.members) { m in Button(m.name) { s.assignAll(.group([m.id])) } }
          }
        } label: {
          Label("Assign all", systemImage: "person.2.fill")
        }
        .menuIndicator(.hidden).fixedSize()
        .buttonStyle(.puffin(.secondary, compact: true))
        .disabled(s.lines.isEmpty)
        .accessibilityHint("Tax, tips and discounts stay proportional")
        .accessibilityIdentifier("receipt.assignAll")
      }
      Button {
        withAnimation(.snappy) { s.addLine() }
      } label: {
        Label("Add line", systemImage: "plus")
      }
      .buttonStyle(.puffin(.secondary, compact: true))
      .accessibilityIdentifier("receipt.addLine")
    }
  }

  // The ways in. The camera appears only where there is one.
  @ViewBuilder private var sources: some View {
    let empty = session.lines.isEmpty && session.image == nil
    FlowRow(spacing: 8, lineSpacing: 8) {
      Button {
        session.offerSample()
      } label: {
        Label(empty ? "Try the sample receipt" : "Sample", systemImage: "sparkles")
      }
      .buttonStyle(.puffin(empty ? .primary : .quiet, compact: true))
      .accessibilityIdentifier("receipt.sample")
      #if os(iOS)
        PhotosPicker(selection: $photo, matching: .images) {
          Label("Photos", systemImage: "photo.on.rectangle")
        }
        .buttonStyle(.puffin(.secondary, compact: true))
        .accessibilityIdentifier("receipt.photos")
        if ReceiptCamera.available {
          Button {
            camera = true
          } label: {
            Label("Camera", systemImage: "camera.fill")
          }
          .buttonStyle(.puffin(.secondary, compact: true))
          .accessibilityIdentifier("receipt.camera")
        }
      #endif
      Button {
        importing = true
      } label: {
        Label(deck == .desk ? (empty ? "Open file…" : "Open…") : "Files", systemImage: "folder")
      }
      .buttonStyle(.puffin(.secondary, compact: true))
      .keyboardShortcut("o", modifiers: .command)
      .accessibilityIdentifier("receipt.file")
      Button {
        paste()
      } label: {
        Label("Paste", systemImage: "doc.on.clipboard")
      }
      .buttonStyle(.puffin(.secondary, compact: true))
      .keyboardShortcut("v", modifiers: [.command, .shift])
      .accessibilityIdentifier("receipt.paste")
    }
    .disabled(session.reading)
  }

  // Thumb-reach footer on touch devices: where the receipt stands, and Save.
  private var touchBar: some View {
    let s = session
    let ready = s.canSave
    let status = s.blocker ?? "Balanced to the cent"
    return VStack(spacing: Space.s) {
      HStack(alignment: .center, spacing: Space.m) {
        HStack(alignment: .center, spacing: Space.m) {
        let tone: Tone = ready ? .kelp : s.lines.isEmpty ? .neutral : s.balance == .balanced ? .sun : .coral
        Image(systemName: ready ? "checkmark.seal.fill" : s.lines.isEmpty ? "doc.viewfinder" : "exclamationmark.circle.fill")
          .font(.title3).foregroundStyle(tone == .neutral ? Palette.ink3 : tone.ink)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text(status).font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(ready ? Tone.kelp.ink : Palette.ink).lineLimit(2)
          Text("Lines \(s.sum.usd) of \(s.charge.amount.usd)").font(Typo.small)
            .foregroundStyle(Palette.ink2).monospacedDigit()
        }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("receipt.status.bar")
        Spacer(minLength: Space.s)
        if deck != .phone {
          saveButton(wide: false)
        }
      }
      if deck == .phone { saveButton(wide: true) }
    }
    .padding(.horizontal, 20).padding(.top, Space.m).padding(.bottom, Space.s)
    .background(Palette.paper.opacity(0.97).ignoresSafeArea(edges: .bottom))
    .overlay(alignment: .top) { Hairline() }
  }
  private func saveButton(wide: Bool) -> some View {
    Button(saveTitle) {
      session.save()
      dismiss()
    }
    .buttonStyle(.puffin(.primary, wide: wide))
    .disabled(!session.canSave)
    .accessibilityIdentifier("receipt.save")
  }

  // MARK: Sources

  private func say(_ text: String, _ tone: Tone) {
    session.message = text
    session.messageTone = tone
  }

  private func open(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
      say("That file could not be opened. Choose an image saved on this device.", .coral)
      return
    }
    session.offer(data)
  }

  private func paste() {
    #if os(macOS)
      let board = NSPasteboard.general
      if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        as? [URL], let url = urls.first
      {
        open(url)
      } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
        session.offer(data)
      } else if let image = NSImage(pasteboard: board), let data = image.tiffRepresentation {
        session.offer(data)
      } else {
        say("Copy a receipt image or screenshot first, then paste.", .sun)
      }
    #else
      if let image = UIPasteboard.general.image, let data = image.pngData() {
        session.offer(data)
      } else {
        say("Copy a receipt image or screenshot first, then paste.", .sun)
      }
    #endif
  }

  private func drop(_ providers: [NSItemProvider]) -> Bool {
    guard !session.reading, let provider = providers.first else { return false }
    let fileType = UTType.fileURL.identifier
    let imageType = UTType.image.identifier
    #if os(macOS)
      let preferFile = provider.hasItemConformingToTypeIdentifier(fileType)
    #else
      let preferFile =
        !provider.hasItemConformingToTypeIdentifier(imageType)
        && provider.hasItemConformingToTypeIdentifier(fileType)
    #endif
    if preferFile {
      provider.loadDataRepresentation(forTypeIdentifier: fileType) { data, _ in
        DispatchQueue.main.async {
          if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
            open(url)
          } else {
            say("That file could not be read. Try Open file instead.", .coral)
          }
        }
      }
    } else {
      provider.loadDataRepresentation(forTypeIdentifier: imageType) { data, _ in
        DispatchQueue.main.async {
          if let data { session.offer(data) } else { say("Try a PNG, JPEG or HEIC image.", .coral) }
        }
      }
    }
    return true
  }
}
