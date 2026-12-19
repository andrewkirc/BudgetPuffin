import CoreGraphics
import Foundation
import Observation
import SwiftUI

// One editable receipt line. Prices stay as typed text until saved, so a
// half-typed discount such as "-" never turns into a number by surprise.
struct ReceiptLine: Identifiable, Equatable {
  let id: UUID
  var name: String
  var price: String
  var split: ItemSplit
  init(_ item: ReceiptItem) {
    id = item.id
    name = item.name
    price = rawCents(item.cents)
    split = item.split
  }
  var cents: Int? { parseCents(price) }
  var item: ReceiptItem { ReceiptItem(id: id, name: name, cents: cents ?? 0, split: split) }
  var isValid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (cents ?? 0) != 0
  }
}

// Where the receipt studio stands. Drives the copy and the stamp.
enum ReceiptBalance: Equatable {
  case empty
  case invalid
  case off(Int)  // charge minus items
  case negative
  case balanced
}

// Optional starting points so a preview or snapshot can open the studio in a
// given state without waiting for Vision. The app always uses `.none`.
enum ReceiptStudioPreset {
  case none
  // The built-in sample lines, as if recognition were unavailable.
  case sample
  // An image file read with Vision when the studio appears.
  case file(String)
  // An image shown while recognition is still running.
  case reading(String)
  // An image file read with Vision before the studio appears.
  case scanned(String)
  // The sample with a mistyped price, so the items do not add up.
  case unbalanced
  // The sample shared among three people, balanced to the cent.
  case shared
  // The newest existing charge, opened for itemizing.
  case firstCharge
}

// The state of one itemizing session. Ported from the first Mac prototype's
// ReceiptEditor so every rule about matching, replacing and saving survives.
@Observable final class ReceiptSession {
  var target: UUID?
  var draft = Charge(name: "", amount: 0, card: .chase)
  var lines = [ReceiptLine]()
  var loadedLines = [ReceiptLine]()
  var amount = ""
  var image: CGImage?
  var sourceText = ""
  var reading = false
  var simulated = false
  var message = ""
  var messageTone = Tone.neutral
  var imported = false
  var started = false
  var confirmedNew = false
  var receiptTotal: Int?
  var askReplace = false
  var nextData: Data?
  var nextIsSample = false
  var lastAdded: UUID?
  @ObservationIgnored private var pendingFile: String?
  @ObservationIgnored private var openFirst = false
  @ObservationIgnored weak var model: AppModel?

  init(target: UUID?, preset: ReceiptStudioPreset) {
    self.target = target
    switch preset {
    case .none: break
    case .firstCharge: openFirst = true
    case .file(let path): pendingFile = path
    case .sample:
      apply(ReceiptScan.sampleFallback(), image: nil)
    case .scanned(let path):
      if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
        if let scan = try? ReceiptScan.read(data) {
          apply(scan, image: ReceiptScan.image(data, maxPixels: 2000))
        } else {
          apply(ReceiptScan.sampleFallback(), image: ReceiptScan.image(data, maxPixels: 2000))
        }
      }
    case .reading(let path):
      image = (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { ReceiptScan.image($0, maxPixels: 1600) }
      reading = true
    case .unbalanced:
      apply(ReceiptScan.sampleFallback(), image: nil)
      if lines.count > 1 { lines[1].price = "30.20" }
    case .shared:
      apply(ReceiptScan.sampleFallback(), image: nil)
      let plan: [ItemSplit] = [.group([0]), .group([1]), .group([0, 1, 2]), .group([2])]
      for (i, split) in plan.enumerated() where i < lines.count { lines[i].split = split }
    }
  }

  // MARK: Derived

  var plan: Plan { model?.plan ?? Plan() }
  var members: [Member] { plan.members }
  var existing: Charge? { plan.charges.first { $0.id == target } }
  var sum: Int { lines.reduce(0) { $0 + ($1.cents ?? 0) } }
  var charge: Charge {
    var c = draft
    c.amount = parseCents(amount) ?? 0
    c.items = lines.map(\.item)
    return c
  }
  var invalidLines: Bool { lines.isEmpty || lines.contains { !$0.isValid } }
  var matches: [Charge] {
    guard target == nil, let total = parseCents(amount), total > 0 else { return [] }
    return plan.charges.filter { $0.amount == total }
  }
  var hasNegativeShare: Bool { charge.allocations.values.contains { $0 < 0 } }
  var balance: ReceiptBalance {
    if lines.isEmpty { return .empty }
    if invalidLines { return .invalid }
    let c = charge
    if c.amount != sum { return .off(c.amount - sum) }
    if hasNegativeShare { return .negative }
    return .balanced
  }
  var nameMissing: Bool { draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var canSave: Bool {
    !reading && !invalidLines && !nameMissing && charge.amount > 0 && sum == charge.amount
      && !hasNegativeShare && (matches.isEmpty || confirmedNew)
  }
  // Saving an existing charge whose earlier itemization would be replaced.
  var replacesItems: Bool {
    guard let existing else { return false }
    return !existing.items.isEmpty && (imported || lines != loadedLines)
  }
  // Why Save is not available yet, in one short phrase.
  var blocker: String? {
    if reading { return "Reading the image" }
    switch balance {
    case .empty: return "Add at least one line"
    case .invalid: return "Check the flagged lines"
    case .off(let diff): return "\(abs(diff).usd) \(diff > 0 ? "left to assign" : "over the charge")"
    case .negative: return "A discount is larger than a share"
    case .balanced: break
    }
    if nameMissing { return "Add the merchant" }
    if charge.amount <= 0 { return "Enter the charge total" }
    if !matches.isEmpty && !confirmedNew { return "Match the charge or save separately" }
    return nil
  }

  // MARK: Setup

  func start(_ model: AppModel) {
    self.model = model
    guard !started else { return }
    started = true
    if openFirst, let first = model.plan.charges.first { target = first.id }
    if let existing {
      use(existing)
    } else {
      let name = draft.name
      draft = model.plan.newCharge(name: name)
      draft.source = .receipt
    }
    if let pendingFile, let data = try? Data(contentsOf: URL(fileURLWithPath: pendingFile)) {
      self.pendingFile = nil
      offer(data)
    }
  }

  // MARK: Destination

  func choose(_ id: UUID?) {
    guard id != target else { return }
    if let c = plan.charges.first(where: { $0.id == id }) {
      use(c)
    } else {
      if !imported && lines == loadedLines {
        lines = []
        loadedLines = []
      }
      target = nil
      draft = plan.newCharge(on: draft.card, name: draft.name)
      draft.source = .receipt
      if let receiptTotal { amount = rawCents(receiptTotal) }
    }
    confirmedNew = false
  }
  func use(_ c: Charge) {
    target = c.id
    draft = c
    amount = rawCents(c.amount)
    if !imported && lines == loadedLines {
      lines = c.items.map(ReceiptLine.init)
      loadedLines = lines
    } else {
      imported = true
    }
    confirmedNew = false
  }
  func setCard(_ card: Card) {
    draft.card = card
    if target == nil {
      draft.cardShare = plan.cardSplits[card]
      draft.overrideShare = nil
    }
  }

  // MARK: Lines

  func addLine() {
    let line = ReceiptLine(ReceiptItem(name: "", cents: 0))
    lines.append(line)
    lastAdded = line.id
  }
  // Bindings looked up by id, so removing a focused line never writes to a
  // stale index.
  func binding(_ line: ReceiptLine) -> Binding<ReceiptLine> {
    Binding(
      get: { [weak self] in self?.lines.first { $0.id == line.id } ?? line },
      set: { [weak self] value in
        guard let self, let i = self.lines.firstIndex(where: { $0.id == line.id }) else { return }
        self.lines[i] = value
      })
  }
  func remove(_ id: UUID) { lines.removeAll { $0.id == id } }
  func assign(_ id: UUID, _ split: ItemSplit) {
    guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
    lines[i].split = split
  }
  // Proportional lines (tax, tip, fees, discounts) stay where they are.
  func assignAll(_ split: ItemSplit) {
    for i in lines.indices where lines[i].split != .proportional { lines[i].split = split }
  }
  func useItemTotal() {
    amount = rawCents(sum)
    confirmedNew = false
  }

  // MARK: Scanning

  // Every source arrives here, so the replace question is always asked.
  func offer(_ data: Data, sample: Bool = false) {
    guard !reading else { return }
    if !lines.isEmpty {
      nextData = data
      nextIsSample = sample
      askReplace = true
    } else {
      read(data, sample: sample)
    }
  }
  func offerSample() {
    if let url = Bundle.main.url(forResource: "SampleReceipt", withExtension: "png"),
      let data = try? Data(contentsOf: url)
    {
      offer(data, sample: true)
    } else if !lines.isEmpty {
      nextData = Data()
      nextIsSample = true
      askReplace = true
    } else {
      fallBack()
    }
  }
  func confirmReplace() {
    if let data = nextData {
      if data.isEmpty && nextIsSample { fallBack() } else { read(data, sample: nextIsSample) }
    }
    nextData = nil
  }
  func cancelReplace() { nextData = nil }

  private func fallBack() {
    apply(ReceiptScan.sampleFallback(), image: nil)
  }

  func read(_ data: Data, sample: Bool) {
    // A quick preview first, so the picture sits under the scanning light.
    let preview = ReceiptScan.image(data, maxPixels: 2000)
    guard let preview else {
      if sample {
        fallBack()
      } else {
        message = "That file is not an image this device can open. Try a PNG, JPEG or HEIC."
        messageTone = .coral
      }
      return
    }
    image = preview
    reading = true
    message = ""
    Task { @MainActor in
      let scan = await Task.detached(priority: .userInitiated) { try? ReceiptScan.read(data) }.value
      reading = false
      if sample, scan == nil || scan?.items.isEmpty == true {
        apply(ReceiptScan.sampleFallback(), image: preview)
        return
      }
      guard let scan else {
        sourceText = ""
        message = "On-device recognition could not read this image. Try a closer crop, or enter the lines by hand."
        messageTone = .coral
        return
      }
      apply(scan, image: preview)
    }
  }

  func apply(_ scan: ScanResult, image preview: CGImage?) {
    image = preview
    sourceText = scan.text
    simulated = scan.simulated
    guard !scan.items.isEmpty else {
      message = "No prices found. Try a closer crop or enter the lines by hand."
      messageTone = .sun
      return
    }
    imported = true
    lines = scan.items.map(ReceiptLine.init)
    receiptTotal = scan.total
    if target == nil {
      draft.name = scan.merchant
      amount = rawCents(scan.total ?? 0)
    }
    confirmedNew = false
    if scan.simulated {
      message = ""
    } else if let total = scan.total {
      message = "Found \(scan.items.count) lines and a total of \(total.usd). Check them before saving."
      messageTone = .kelp
    } else {
      message = "Found \(scan.items.count) lines but no total. Confirm the charge amount before saving."
      messageTone = .sun
    }
  }

  // MARK: Saving

  func save() {
    guard canSave, let model else { return }
    model.save(charge)
  }
}
