// SPDX-License-Identifier: MPL-2.0
// Opt-in, local QA only. A standard build does not compile this file.
//
// Finds buttons whose words break onto a second line, get cut short, run off the page or shrink
// too far, and buttons whose touch areas overlap, so a tap on one could press the other.
// It lays out every page, sheet and setup screen in windows of fixed widths, wider than the
// phone too, then compares where each button is with how many lines its words take.
// Launch the review build with "button-check" and read Documents/button-check.txt. Optional:
//   widths=320,390  sizes=large,xxLarge  only=Tabs,Setup  part=1/2  pictures  tall=1400  rows
//   book=/a/file.json  looks at a saved budget and its bank history instead (see SavedBank).
//   fold=455 widths=867  shows pages in two halves, as on a phone that opens, folded there.
#if os(iOS)
  import SwiftUI
  import UIKit

  @MainActor enum ButtonCheck {
    // Moves a page's own state into place, such as the tab or the person being shown.
    static var prepare: ((Workspace) -> Void)?
    private static var fold: Fold?

    struct Screen {
      let name: String
      var sheet = false
      var prepare: ((Workspace) -> Void)?
      let view: (CGFloat) -> AnyView
    }
    struct Words: Equatable {
      var rect: CGRect
      // The height of one line, which follows the size the words are drawn at.
      var line: CGFloat
      var letters: Int
      var lines: Int
      var cut: Bool
    }
    final class Found { var words = [Words]() }

    // Reads every text's lines and place from inside the page.
    struct Probe<Content: View>: View {
      let found: Found
      let content: Content
      var body: some View {
        content.overlayPreferenceValue(Text.LayoutKey.self) { all in
          GeometryReader { geo in
            let corner = geo.frame(in: .global).origin
            let words = all.map { item in
              let origin = geo[item.origin]
              let box = item.layout.reduce(CGRect.null) { $0.union($1.typographicBounds.rect) }
              return Words(
                rect: box.offsetBy(dx: origin.x + corner.x, dy: origin.y + corner.y),
                line: item.layout.map(\.typographicBounds.rect.height).min() ?? 0,
                letters: item.layout.flatMap { $0 }.reduce(0) { $0 + $1.count },
                lines: item.layout.count, cut: item.layout.isTruncated)
            }
            Color.clear.onChange(of: words, initial: true) { found.words = words }
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
      }
    }

    // Each frame is the area that takes touches, which can be larger than what's drawn.
    static func buttons(
      _ item: NSObject, switches: Bool = false, depth: Int = 0
    ) -> [(name: String, frame: CGRect)] {
      // The tab bar floats over the page, so its frame says nothing about the words there.
      if depth > 80 || (item as? UIView)?.isHidden == true || item is UITabBar { return [] }
      if item.isAccessibilityElement {
        // The words beside a switch may wrap.
        let traits = item.accessibilityTraits
        guard traits.contains(.button) || traits.contains(.link),
          switches || !traits.contains(.toggleButton)
        else { return [] }
        return [(item.accessibilityLabel ?? "", item.accessibilityFrame)]
      }
      var children = (item.accessibilityElements ?? []).compactMap { $0 as? NSObject }
      if children.isEmpty, let view = item as? UIView { children = view.subviews }
      return children.flatMap { buttons($0, switches: switches, depth: depth + 1) }
    }

    // Two buttons that share more than a sliver of touch area.
    static func overlaps(
      _ window: UIWindow, above end: CGFloat
    ) -> [(one: String, other: String, shared: CGRect)] {
      let all = buttons(window, switches: true).filter { $0.frame.minY < end }
      return all.indices.flatMap { index in
        all[(index + 1)...].compactMap { other in
          let shared = all[index].frame.intersection(other.frame)
          guard !shared.isNull, shared.width > 0.5, shared.height > 0.5 else { return nil }
          return (all[index].name, other.name, shared)
        }
      }
    }

    // Pickers draw their own words, so the page doesn't know about them.
    static func systemWords(_ view: UIView, inside: Bool = false) -> [(problem: String, name: String)] {
      if view.isHidden || view is UITabBar { return [] }
      let inside = inside || view is UISegmentedControl || view is UIButton
      if inside, let label = view as? UILabel, let text = label.text, label.bounds.width > 0 {
        if label.bounds.height > label.font.lineHeight * 1.5 { return [("wraps", text)] }
        return label.intrinsicContentSize.width > label.bounds.width + 0.5 ? [("cut", text)] : []
      }
      return view.subviews.flatMap { systemWords($0, inside: inside) }
    }

    static func run(_ args: [String]) async {
      func list(_ name: String) -> [String]? {
        args.first { $0.hasPrefix(name + "=") }?
          .dropFirst(name.count + 1).split(separator: ",").map(String.init)
      }
      // Without VoiceOver, SwiftUI only describes its views when automation is on.
      typealias Switch = @convention(c) (Bool) -> Void
      if let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
        let symbol = dlsym(library, "_AXSSetAutomationEnabled")
      {
        unsafeBitCast(symbol, to: Switch.self)(true)
      }
      UIView.setAnimationsEnabled(false)
      try? await Task.sleep(for: .seconds(1))
      let widths =
        list("widths")?.compactMap(Double.init) ?? [320, 375, 390, 466, 669, 744, 951, 1024, 1180, 1310]
      let named: [String: (DynamicTypeSize, UIContentSizeCategory)] = [
        "xSmall": (.xSmall, .extraSmall), "large": (.large, .large),
        "xxLarge": (.xxLarge, .extraExtraLarge), "accessibility1": (.accessibility1, .accessibilityMedium),
        "accessibility2": (.accessibility2, .accessibilityLarge),
        "accessibility5": (.accessibility5, .accessibilityExtraExtraExtraLarge),
      ]
      let sizes = list("sizes") ?? ["large", "xxLarge"]
      let only = list("only")
      let pictures = args.contains("pictures")
      let tall = list("tall")?.first.flatMap(Double.init) ?? (pictures ? 1600 : 6000)
      fold = list("fold")?.first.flatMap(Double.init).map {
        Fold(frame: CGRect(x: $0, y: 0, width: 40, height: tall), bent: true)
      }
      let documents = URL.documentsDirectory
      let output = documents.appendingPathComponent("button-check.txt")
      try? FileManager.default.removeItem(at: output)
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
      let saved = list("book")?.first.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
        .flatMap { try? JSONDecoder().decode(SavedBank.self, from: $0) }
      var screens = (saved.map(bankScreens) ?? screens()).filter { screen in
        only.map { $0.contains { screen.name.localizedCaseInsensitiveContains($0) } } ?? true
      }
      if let part = list("part")?.first?.split(separator: "/").compactMap({ Int($0) }), part.count == 2 {
        screens = screens.enumerated().filter { $0.offset % part[1] == part[0] - 1 }.map(\.element)
      }
      var lines = [String]()
      var totals = [String: [String: Int]]()
      var seen = 0
      let progress = documents.appendingPathComponent("button-check-progress.txt")
      for (index, screen) in screens.enumerated() {
        // Names the screen that was up if a page crashes or never settles.
        try? "\(index + 1)/\(screens.count) \(screen.name)".write(to: progress, atomically: true, encoding: .utf8)
        for size in sizes {
          guard let (type, category) = named[size] else { continue }
          prepare = screen.prepare
          let windows = widths.map { width in
            let window = UIWindow(windowScene: scene)
            window.overrideUserInterfaceStyle = .light
            window.frame = CGRect(x: 0, y: 0, width: width, height: tall)
            let found = Found()
            let wide = screen.sheet ? min(width, 620) : width
            let host = UIHostingController(
              rootView: Probe(
                found: found,
                content: screen.view(wide).frame(width: wide).frame(maxWidth: .infinity)
                  .tint(Color.inkAccent).environment(\.dynamicTypeSize, type)))
            host.traitOverrides.preferredContentSizeCategory = category
            window.rootViewController = host
            window.isHidden = false
            return (width, window, found)
          }
          try? await Task.sleep(for: .milliseconds(650))
          // The first pages take longer to describe themselves.
          for _ in 0..<6 where windows.contains(where: { $2.words.isEmpty || buttons($1).isEmpty }) {
            try? await Task.sleep(for: .milliseconds(300))
          }
          for (width, window, found) in windows {
            let key = "\(Int(width)) \(size)"
            var all = [Words]()
            for word in found.words where !all.contains(where: { $0.rect.integral == word.rect.integral }) {
              all.append(word)
            }
            var found = [(name: String, frame: CGRect)]()
            for button in buttons(window)
            where !found.contains(where: { $0.name == button.name && $0.frame == button.frame }) {
              found.append(button)
            }
            if all.isEmpty || found.isEmpty {
              totals["unread", default: [:]][key, default: 0] += 1
              lines.append("unread\t\(key)\t\(screen.name)")
            }
            // A list hasn't placed its rows below the window yet. The full height shows them all.
            for button in found where button.frame.minY < tall {
              seen += 1
              let frame = button.frame.insetBy(dx: -3, dy: -3)
              let texts = all.filter { frame.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
              // Initials and other marks beside the words don't count.
              let inside = texts.filter { $0.rect.width > 24 }
              // Two texts, or words at the start with room for a mark at the end, make a list
              // row, such as a name and an amount. Those may wrap. A sheet is never wider than
              // about 600 points, however wide the window is, and a folded page has two halves.
              let row = inside.count > 1 || inside.contains {
                $0.rect.minX - button.frame.minX < 5 && button.frame.maxX - $0.rect.maxX > 16
                  && button.frame.width > (fold == nil ? min(width, 600) : width / 2) * 0.6
              }
              var problems = [String]()
              if (!row || args.contains("rows")) && inside.contains(where: { $0.lines > 1 }) {
                problems.append("wraps")
              }
              // Words cut short are wrong anywhere, however small and whatever is beside them.
              if texts.contains(where: \.cut) { problems.append("cut") }
              // Text that was made very large never shrinks below the usual 17 points.
              if type.isAccessibilitySize && texts.contains(where: { $0.line < 20 && $0.letters > 2 }) {
                problems.append("small")
              }
              if frame.minX < -4 || frame.maxX > width + 4 { problems.append("off") }
              for problem in problems {
                totals[problem, default: [:]][key, default: 0] += 1
                lines.append(
                  "\(problem)\t\(key)\t\(screen.name)\(row ? " (row)" : "")\t\(button.name)\t"
                    + "\(Int(button.frame.width))x\(Int(button.frame.height)) at "
                    + "\(Int(button.frame.minX)),\(Int(button.frame.minY))")
              }
            }
            for (one, other, shared) in overlaps(window, above: tall) {
              totals["overlap", default: [:]][key, default: 0] += 1
              lines.append(
                "overlap\t\(key)\t\(screen.name)\t\(one) | \(other)\t"
                  + "\(Int(shared.width))x\(Int(shared.height)) at "
                  + "\(Int(shared.minX)),\(Int(shared.minY))")
            }
            for (problem, name) in systemWords(window) {
              totals[problem, default: [:]][key, default: 0] += 1
              lines.append("\(problem)\t\(key)\t\(screen.name)\t\(name)\tpicker")
            }
            if pictures {
              let folder = documents.appendingPathComponent("pictures")
              try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
              let format = UIGraphicsImageRendererFormat()
              format.scale = 2
              let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
              }
              try? image.pngData()?.write(
                to: folder.appendingPathComponent("\(screen.name) \(Int(width)) \(size).png"))
            }
            window.isHidden = true
            window.rootViewController = nil
          }
        }
      }
      var summary = ["\(screens.count) screens, \(seen) buttons looked at"]
      for problem in ["wraps", "cut", "small", "off", "overlap", "unread"] {
        for size in sizes {
          let counts = widths.map { width in
            "\(Int(width)): \(totals[problem]?["\(Int(width)) \(size)"] ?? 0)"
          }
          summary.append("\(problem) · \(size) · " + counts.joined(separator: "  "))
        }
      }
      try? (summary + [""] + lines + ["done"]).joined(separator: "\n")
        .write(to: output, atomically: true, encoding: .utf8)
      UIView.setAnimationsEnabled(true)
      prepare = nil
    }

    // MARK: What to look at

    // A budget made from a bank, and what setup knew before its payments were confirmed.
    struct SavedBank: Codable {
      var book: BudgetBook
      var plan: Plan
      var history: [BankTransaction]
      var savings: Set<String>
    }

    static func bankScreens(_ bank: SavedBank) -> [Screen] {
      let found = bank.plan.analyzePayments(from: bank.history, savings: bank.savings)
      var all = Page.allCases.map { page in root("Bank \(page.rawValue)", bank.book) { $0.page = page } }
      // A made-up bank can be so clear that nothing waits. Ask again about a few entries.
      var asking = bank.book
      for entry in asking.plan.decidedEntries.prefix(4) { asking.plan.reopenBank(entry.id) }
      let charges = asking.plan.feed.records.values.filter { $0.chargeID != nil }.sorted { $0.id < $1.id }
      for entry in charges.prefix(3) { asking.plan.reopenBank(entry.id) }
      all.append(root("Bank Activity, to review", asking) { $0.page = .bank })
      all.append(root("Bank Ledger monthly", bank.book) { w in w.page = .cash; w.cashMode = 2 })
      all.append(root("Bank Ledger schedules", bank.book) { w in w.page = .cash; w.cashMode = 1 })
      all += editors(bank.book).map { sheet("Bank sheet \($0)", bank.book, $1) }
      all.append(accounts("Bank setup accounts", bank.plan.feed.accounts))
      all.append(review("Bank setup review", bank.plan, found.suggestions))
      return all + payments("Bank", bank.plan, found.suggestions)
    }

    static func screens() -> [Screen] {
      var all = [Screen]()
      let (demo, hard, blank) = (BudgetBook.demo, longNames(), BudgetBook.personal())
      for (label, book) in [("Demo", demo), ("Long names", hard), ("Blank", blank)] {
        for page in Page.allCases {
          all.append(root("\(label) \(page.rawValue)", book) { $0.page = page })
        }
      }
      all.append(root("Demo Activity, match", demo) { w in
        w.page = .bank
        for _ in 0..<4 where w.bank.review == nil { w.note = w.bank.sync(&w.p) }
      })
      all.append(root("Demo More", demo) { $0.showMore = true })
      all.append(root("Demo Ledger monthly", demo) { w in w.page = .cash; w.cashMode = 2 })
      all.append(root("Long names Ledger schedules", hard) { w in w.page = .cash; w.cashMode = 1 })
      for (label, book) in [("Demo", demo), ("Long names", hard)] {
        if let friend = book.plan.members.dropFirst().first {
          all.append(root("\(label) person", book) { w in
            w.page = .shared
            w.tabFocus = .person(friend.sharingID)
          })
        }
        for event in book.ledgers {
          all.append(root("\(label) event \(event.name)", book) { w in
            w.page = .shared
            w.tabFocus = .event(event.id)
          })
        }
        for (name, editor) in editors(book) { all.append(sheet("\(label) sheet \(name)", book, editor)) }
      }
      return all + extras(demo, hard)
    }

    private static func session(_ book: BudgetBook) -> BudgetSession {
      let session = BudgetSession()
      if book.plan.isDemo {
        session.demo()
        session.book = book  // Its people and events have the ids the screens ask for.
      } else {
        session.leaveDemo()
        session.start(book)
      }
      return session
    }

    private static func root(
      _ name: String, _ book: BudgetBook, _ prepare: @escaping (Workspace) -> Void
    ) -> Screen {
      Screen(name: name, prepare: prepare) { width in
        guard let fold else { return AnyView(Root(session: session(book))) }
        let layout = PageLayout(width: width, barsAtSide: true, fold: fold)
        return AnyView(Halves(session: session(book), layout: layout, fold: fold))
      }
    }

    // What Root shows when the system reports a fold.
    private struct Halves: View {
      @ObservedObject var session: BudgetSession
      let layout: PageLayout
      let fold: Fold
      var body: some View {
        Workspace(
          p: $session.book.plan, finances: $session.book.finances, ledgers: $session.book.ledgers,
          session: session, connection: session.connection, edit: $session.editor,
          rail: layout.rail, gutter: layout.gutter, width: layout.width
        ).environment(\.compactCanvas, layout.compact).environment(\.foldSplit, layout.split)
          .environment(\.windowFold, fold).background(Color.paper.ignoresSafeArea())
      }
    }

    private struct Sheet: View {
      @ObservedObject var session: BudgetSession
      let editor: Editor
      let width: CGFloat
      var body: some View {
        Workspace(
          p: $session.book.plan, finances: $session.book.finances, ledgers: $session.book.ledgers,
          session: session, connection: session.connection, edit: $session.editor, rail: 0,
          gutter: 16, width: width
        ).editor(editor).environment(\.savingsAccounts, session.book.finances.accounts)
      }
    }

    private static func sheet(_ name: String, _ book: BudgetBook, _ editor: Editor) -> Screen {
      Screen(name: name, sheet: true) { width in
        AnyView(Sheet(session: session(book), editor: editor, width: width))
      }
    }

    private static func editors(_ book: BudgetBook) -> [(String, Editor)] {
      let (p, f) = (book.plan, book.finances)
      var all: [(String, Editor)] = [
        ("new purchase", .charge(p.newCharge())), ("split card", .split(p.cards[0])),
        ("budget", .budget), ("household", .household), ("backup", .backup), ("erase", .erase),
        ("card payments", .cardPayments(p.cards.last)), ("new expense", .expense(ExpenseDraft(p))),
        ("add person", .person), ("statements", .statements), ("receipt", .receipt(nil)),
        ("new account", .account(Account(name: "", owner: 0, kind: .cash))),
        ("new planned", .rule(Rule(name: "", amount: 0, start: p.today.plus(1), until: p.limit))),
        ("new event", .ledger(Ledger(name: "", kind: .travel, people: p.members, budget: 0))),
        ("new bill", .schedule(CashSchedule(rule: Rule(name: "", amount: 0, start: p.today.plus(1), until: p.limit)))),
      ]
      if p.isDemo { all += [("reset", .reset), ("scenarios", .examples)] }
      if !p.isDemo { all.append(("accounts", .bridge)) }
      if let charge = p.charges.first {
        all += [("purchase", .charge(charge)), ("receipt of purchase", .receipt(charge.id))]
      }
      if let rule = p.rules.first { all.append(("planned", .rule(rule))) }
      if let bill = p.schedules.first {
        all.append(("bill", .schedule(bill)))
        if let next = bill.occurrences(from: p.today, through: p.limit).first?.original { all.append(("payment", .occurrence(bill.id, next))) }
      }
      // One bank entry for each way it can count, since each offers something else.
      var uses = Set<String>()
      for row in p.feed.checkingTransactions.prefix(60) {
        let use = switch p.use(of: row) {
        case .free: row.amount > 0 ? "money in" : "money out"
        case .payment(_, let chosen): chosen ? "matched" : "a bill"
        case .card: "a card payment"
        case .other: "other"
        }
        if uses.insert(use).inserted { all.append(("bank entry, \(use)", .bankEntry(row.id))) }
      }
      if let payment = p.payments.first { all.append(("on its way", .paying(payment.id))) }
      for part in p.automaticBudget?.parts ?? [] {
        all.append(("this period, \(part.title)", .period(part)))
      }
      if let friend = p.members.dropFirst().first {
        let person = TabPerson(id: friend.sharingID, name: friend.name, member: friend.id)
        all += [("settle up", .settlement(person, nil, nil)), ("message", .message(person))]
      }
      for account in f.accounts.prefix(1) { all.append(("goal", .goal(account))) }
      if let account = f.accounts.first(where: { $0.bankAccount != nil }) ?? f.accounts.first {
        all.append(("account", .account(account)))
      }
      if let account = f.accounts.first(where: { $0.kind.invested }) {
        all.append(("investment", .account(account)))
      }
      if let debt = f.debts.first { all.append(("debt", .loan(debt))) }
      all.append(("new debt", .loan(Debt(name: "", owner: 0, amount: 0, apr: 0, payment: 0))))
      if let event = book.ledgers.first {
        all.append(("event details", .ledger(event)))
        if let entry = event.entries.first { all.append(("event entry", .entry(event.id, entry))) }
      }
      return all
    }

    private struct LedgerSheet: View {
      @State var plan: Plan
      let kind: Int
      var body: some View {
        let register = Register(plan)
        switch kind {
        case 0: WhatIfSheet(plan: $plan, register: register)
        case 1: SpendingSheet(plan: plan, register: register, change: { _, work in work() }, set: { _ in })
        case 2: DateSheet(register: register, start: plan.today, show: { _ in })
        default: HowWeGotThis(p: plan, estimate: plan.automaticBudget, go: { _ in })
        }
      }
    }

    private struct ReviewScreen: View {
      let plan: Plan
      @State var suggestions: [PaymentSuggestion]
      let manual: Bool
      @State var keep = "500"
      var body: some View {
        PaymentReview(
          plan: plan, suggestions: $suggestions, manual: manual, updating: false,
          missedPay: plan.feed.accounts.first, keep: $keep, onBack: {}, onConfirm: {})
      }
    }

    private static func extras(_ demo: BudgetBook, _ hard: BudgetBook) -> [Screen] {
      var all = [Screen]()
      for (index, name) in ["what if", "everyday spending", "go to date", "how we got this"].enumerated() {
        for (label, book) in [("Demo", demo), ("Long names", hard)] {
          all.append(Screen(name: "\(label) sheet \(name)", sheet: true) { _ in
            AnyView(LedgerSheet(plan: book.plan, kind: index))
          })
        }
      }
      for (label, book) in [("Demo", demo), ("Long names", hard)] {
        all.append(Screen(name: "\(label) settings", sheet: true) { _ in
          let session = session(book)
          return AnyView(BudgetSettings(session: session, connection: session.connection) { _ in })
        })
      }
      all.append(Screen(name: "Setup welcome") { _ in
        let session = BudgetSession()
        session.leaveDemo()
        return AnyView(Root(session: session))
      })
      for (name, path) in [("connect", BudgetSetup.Path.banks), ("by hand", .manual)] {
        all.append(Screen(name: "Setup \(name)") { _ in
          let session = BudgetSession()
          return AnyView(
            BudgetSetup(plan: .personal(), path: path, updating: false, pending: session.pendingSetup) { _ in
            } onSave: { _ in })
        })
      }
      all.append(accounts("Setup accounts", bank()))
      var plan = hard.plan
      plan.feed.accounts = bank()
      let day = plan.today
      let suggestions = [
        PaymentSuggestion(
          kind: .income, name: "Northwest Regional Hospital Payroll", amount: 245_000,
          date: day.plus(4), frequency: .biweekly),
        PaymentSuggestion(
          kind: .bill, name: "Mistwood Lakes Power and Water Service", amount: 18_450,
          date: day.plus(6), frequency: .monthly, included: false, uncertain: true,
          note: "The amount changes a lot from month to month."),
        PaymentSuggestion(
          kind: .bill, name: "Rent", amount: 165_000, date: day.plus(9), frequency: .monthly),
        PaymentSuggestion(
          kind: .payoff, name: "Alaska Airlines Visa Signature Business", amount: 84_310,
          date: day.plus(12), frequency: .monthly, card: plan.cards.last),
        PaymentSuggestion(
          kind: .payoff, name: "Freedom Unlimited", amount: 20_000, date: day.plus(14),
          frequency: .monthly, card: .primary, balance: 184_310),
      ]
      all.append(review("Setup review", plan, suggestions))
      all.append(review("Setup review by hand", .personal(), []))
      return all + payments("Setup", plan, suggestions)
    }

    private static func accounts(_ name: String, _ accounts: [BankAccount]) -> Screen {
      Screen(name: name) { _ in
        let session = BudgetSession()
        try? session.pendingSetup.keep(
          .init(id: UUID(), budget: nil, attempts: [], decisions: [:]), accounts: accounts)
        return AnyView(
          BudgetSetup(plan: .personal(), path: .banks, updating: false, pending: session.pendingSetup) { _ in
          } onSave: { _ in })
      }
    }

    private static func review(_ name: String, _ plan: Plan, _ found: [PaymentSuggestion]) -> Screen {
      Screen(name: name) { _ in
        AnyView(ReviewScreen(plan: plan, suggestions: found, manual: found.isEmpty))
      }
    }

    // One payment of each kind. A card can take its full balance or a set amount.
    private static func payments(_ label: String, _ plan: Plan, _ found: [PaymentSuggestion]) -> [Screen] {
      var seen = Set<String>()
      return found.compactMap { item in
        let name = "\(label) review sheet \(item.kind)" + (item.balance == nil ? "" : ", set amount")
        guard seen.insert(name).inserted else { return nil }
        return Screen(name: name, sheet: true) { _ in
          AnyView(PaymentEditor(plan: plan, original: item, isNew: false) { _ in })
        }
      }
    }

    // MARK: Made-up money with long names

    private static func bank() -> [BankAccount] {
      func account(_ id: String, _ name: String, _ bank: String, _ cents: Int) -> BankAccount {
        BankAccount(
          id: id, name: name, currency: "USD", balance: cents, available: nil, updated: .now,
          institution: bank)
      }
      return [
        account("c1", "Everyday Household Checking (4417)", "First Community Credit Union", 412_055),
        account("m1", "Freedom Unlimited (9920)", "Chase Bank", -84_310),
        account("m2", "Relationship Banking (7781)", "Chase Bank", 90_000),
        account("s1", "Emergency Reserve Savings (2210)", "First Community Credit Union", 1_250_000),
        account("x1", "Rewards Plus (5512)", "Pacific Northwest Federal Bank", -12_900),
      ]
    }

    static func longNames() -> BudgetBook {
      var book = BudgetBook.personal()
      var p = book.plan
      p.setHousehold(
        p.members + [
          Member(id: 1, name: "Bartholomew Featherstonehaugh"),
          Member(id: 2, name: "Anne-Marie Montgomery-Williams"),
        ])
      let card = p.saveCard(name: "Alaska Airlines Visa Signature Business")!
      p.cardSplits[card] = p.everyone
      p.checking = 120_000
      p.minimumChecking = 50_000
      let far = p.today.plus(400)
      p.schedules = [
        CashSchedule(rule: Rule(name: "Mistwood Lakes Power and Water Service", amount: -218_450, start: p.today.plus(3), frequency: .monthly, until: far)),
        CashSchedule(rule: Rule(name: "Northwest Regional Hospital Payroll", amount: 245_000, start: p.today.plus(9), frequency: .monthly, until: far)),
        CashSchedule(rule: Rule(name: "Piano lessons", amount: -9_000, start: p.today.plus(-90), frequency: .monthly, until: p.today.plus(-20))),
      ]
      p.cashHistory = [
        ClearedCash(id: "ended", date: p.today.plus(-20), name: "Piano lessons", amount: -9_000)
      ]
      p.settlements = [Settlement(member: 1, amount: 5_000)]
      p.rules = [Rule(name: "Groceries and household supplies", amount: 20_000, start: p.today, until: p.limit)]
      p.feed.linked = true
      p.feed.lastSync = .now
      p.feed.accounts = bank()
      p.feed.mapping = ["c1": .checking, "m1": .card(.primary), "x1": .card(card)]
      p.feed.setPreferences(["s1": .savings])
      p.charges = [p.newCharge(name: "Whole Foods Market Downtown Seattle", amount: 18_650)]
      func row(_ id: String, _ account: String, _ name: String, _ cents: Int) -> BankTransaction {
        BankTransaction(id: id, account: account, date: p.today, name: name, amount: cents, pending: false)
      }
      let purchases = [row("r1", "m1", "Whole Foods Market Downtown Seattle", -18_650)]
      p.receiveTransactions(purchases, for: .card(.primary))
      let entries = [
        row("r2", "c1", "Mistwood Lakes Power and Water Service", -218_450),
        row("r3", "c1", "Transfer from Bartholomew Featherstonehaugh", 42_500),
      ]
      p.receiveTransactions(entries, for: .checking)
      // Card entries that wait for an answer, one for each kind of question.
      let waiting = [
        row("r4", "x1", "Groceries and household supplies", -20_000),
        row("r5", "x1", "ONLINE CREDIT 5512", 18_650), row("r6", "x1", "Payment Thank You Mobile", 30_000),
        row("r7", "x1", "Pebblebrook Mercantile 14", -8_640),
      ]
      p.receiveTransactions(waiting, for: .card(card))
      for entry in waiting { p.reopenBank(entry.id) }
      p.payments.append(CardPayment(card: card, amount: 30_000, date: p.today, source: "SimpleFIN"))
      p.cardPayoffs = [card: .fixed(20_000)]
      book.plan = p
      book.finances.reconcile(p.members.map(\.id))
      book.finances.home.value = 62_000_000
      book.finances.home.loan = Debt(name: "Home", owner: 0, amount: 41_000_000, apr: 625, payment: 210_000)
      book.finances.profiles[0]?.bills = 300_000
      book.finances.accounts = [
        Account(name: "Emergency Reserve Savings Account", owner: 0, kind: .cash, balance: 1_250_000),
        Account(name: "Vacation and Travel Fund", owner: 0, kind: .cash, balance: 300_000),
        Account(name: "Fidelity Target Date 2055", owner: 0, kind: .market, balance: 4_500_000),
      ]
      book.ledgers = Ledger.samples().prefix(2).map { sample in
        var event = sample
        event.name = "Grandmother’s ninetieth birthday weekend"
        event.people = p.members
        return event
      }
      return book
    }
  }
#endif
