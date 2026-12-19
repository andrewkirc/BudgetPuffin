import SwiftUI

struct IconTile: View {
  let icon: String
  var tone = Tone.neutral
  var size: CGFloat = 34
  init(_ icon: String, tone: Tone = .neutral, size: CGFloat = 34) {
    self.icon = icon
    self.tone = tone
    self.size = size
  }
  var body: some View {
    Image(systemName: icon).font(.system(size: size * 0.44, weight: .semibold))
      .foregroundStyle(tone.ink).frame(width: size, height: size)
      .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(tone.wash))
      .accessibilityHidden(true)
  }
}

// A label on the left and an amount on the right, like a line in a ledger.
struct LedgerLine: View {
  let label: String
  var cents: Int?
  var text: String?
  var strong = false
  var tone: Tone?
  var sign = Money.Sign.auto
  init(_ label: String, _ cents: Int, strong: Bool = false, tone: Tone? = nil, sign: Money.Sign = .auto) {
    self.label = label
    self.cents = cents
    self.strong = strong
    self.tone = tone
    self.sign = sign
  }
  init(_ label: String, text: String, strong: Bool = false, tone: Tone? = nil) {
    self.label = label
    self.text = text
    self.strong = strong
    self.tone = tone
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).font(strong ? .body.weight(.semibold) : .body)
        .foregroundStyle(strong ? Palette.ink : Palette.ink2)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: Space.m)
      if let cents {
        Money(cents, size: .body, tone: tone, sign: sign, weight: strong ? .bold : .medium)
      } else if let text {
        Text(text).font(Typo.round(.body, strong ? .bold : .medium)).monospacedDigit()
          .foregroundStyle(tone?.ink ?? Palette.ink).multilineTextAlignment(.trailing)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

// One headline figure with a label above and a short note below.
struct StatTile: View {
  let label: String
  var cents: Int?
  var text: String?
  var caption: String?
  var tone: Tone?
  var size = Money.Size.large
  init(_ label: String, cents: Int, caption: String? = nil, tone: Tone? = nil, size: Money.Size = .large) {
    self.label = label
    self.cents = cents
    self.caption = caption
    self.tone = tone
    self.size = size
  }
  init(_ label: String, text: String, caption: String? = nil, tone: Tone? = nil) {
    self.label = label
    self.text = text
    self.caption = caption
    self.tone = tone
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Overline(label, tone: tone ?? .neutral)
      if let cents {
        Money(cents, size: size, tone: tone)
      } else if let text {
        Text(text).font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
          .foregroundStyle(tone?.ink ?? Palette.ink).lineLimit(1).minimumScaleFactor(0.6)
      }
      if let caption {
        Text(caption).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
}

// Parts of a whole in one rounded bar.
struct MeterBar: View {
  struct Part: Identifiable {
    let id = UUID()
    var label: String
    var value: Int
    var tone: Tone
    var faint = false
    init(_ label: String, _ value: Int, _ tone: Tone, faint: Bool = false) {
      self.label = label
      self.value = value
      self.tone = tone
      self.faint = faint
    }
  }
  let parts: [Part]
  var height: CGFloat = 12
  var legend = true
  var body: some View {
    let shown = parts.filter { $0.value > 0 }
    let total = CGFloat(max(1, shown.reduce(0) { $0 + $1.value }))
    VStack(alignment: .leading, spacing: 8) {
      GeometryReader { geo in
        HStack(spacing: 2) {
          ForEach(shown) { part in
            RoundedRectangle(cornerRadius: 3).fill(part.tone.fill.opacity(part.faint ? 0.38 : 1))
              .frame(width: max(3, (geo.size.width - CGFloat(shown.count - 1) * 2) * CGFloat(part.value) / total))
          }
        }.clipShape(Capsule())
      }
      .frame(height: height).accessibilityHidden(true)
      if legend {
        FlowRow(spacing: 12) {
          ForEach(parts) { part in
            HStack(spacing: 5) {
              RoundedRectangle(cornerRadius: 2).fill(part.tone.fill.opacity(part.faint ? 0.38 : 1))
                .frame(width: 9, height: 9)
              Text(part.label).foregroundStyle(Palette.ink2)
              Money(part.value, size: .small, weight: .semibold)
            }.font(Typo.small).accessibilityElement(children: .combine)
          }
        }
      }
    }
    .animation(.snappy, value: parts.map(\.value))
  }
}

// A banner for something that needs a decision.
struct Callout<Actions: View>: View {
  var tone = Tone.sun
  var icon = "exclamationmark.triangle.fill"
  let title: String
  var message: String?
  @ViewBuilder var actions: Actions
  init(
    _ title: String, message: String? = nil, tone: Tone = .sun,
    icon: String = "exclamationmark.triangle.fill", @ViewBuilder actions: () -> Actions = { EmptyView() }
  ) {
    self.title = title
    self.message = message
    self.tone = tone
    self.icon = icon
    self.actions = actions()
  }
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: icon).font(.system(.title3, weight: .semibold)).foregroundStyle(tone.ink)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.system(.body, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        if let message {
          Text(message).font(Typo.note).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
        actions
      }
      Spacer(minLength: 0)
    }
    .padding(Space.m + 2)
    .background(RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).fill(tone.wash))
    .overlay(
      RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
        .strokeBorder(tone.fill.opacity(0.35)))
  }
}

struct EmptyState: View {
  let title: String
  var message: String?
  var mood = PuffinMood.curious
  var actionTitle: String?
  var action: (() -> Void)?
  init(
    _ title: String, message: String? = nil, mood: PuffinMood = .curious,
    actionTitle: String? = nil, action: (() -> Void)? = nil
  ) {
    self.title = title
    self.message = message
    self.mood = mood
    self.actionTitle = actionTitle
    self.action = action
  }
  var body: some View {
    VStack(spacing: Space.s) {
      Puffin(mood: mood, size: 64)
      Text(title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
      if let message {
        Text(message).font(Typo.note).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let actionTitle, let action {
        Button(actionTitle, action: action).buttonStyle(.puffin(.secondary, compact: true))
          .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity).padding(.vertical, Space.l)
  }
}

// A charge drawn as a ticket stub. A hold has a dashed edge. Once it posts it
// earns a stamp, and the old amount stays visible beside the new one.
struct ChargeTicket: View {
  let charge: Charge
  let members: [Member]
  var showSplit = true
  var selected = false
  var action: (() -> Void)?
  @Environment(\.deck) private var deck
  private var shared: Bool { members.count > 1 && charge.owed != 0 }
  private var refund: Bool { charge.amount < 0 }
  private var tone: Tone { Palette.tone(for: charge.card) }
  var body: some View {
    Button {
      action?()
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .top, spacing: Space.m) {
          IconTile(
            refund ? "arrow.uturn.backward" : charge.pending ? "hourglass" : "creditcard.fill",
            tone: refund ? .kelp : tone, size: deck == .desk ? 34 : 40)
          VStack(alignment: .leading, spacing: 4) {
            Text(charge.name.isEmpty ? "Untitled charge" : charge.name)
              .font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
              .lineLimit(2).multilineTextAlignment(.leading)
            Text(charge.card.rawValue).font(Typo.small).foregroundStyle(Palette.ink2).lineLimit(1)
            FlowRow(spacing: 5, lineSpacing: 5) {
              if charge.pending {
                Chip("Pending hold", icon: "hourglass", tone: .sun, style: .dashed)
              }
              if charge.autoSplit && members.count > 1 {
                Chip("Auto-split", icon: "arrow.triangle.branch", tone: tone)
              }
              if charge.overrideShare != nil && charge.items.isEmpty {
                Chip("Custom split", icon: "slider.horizontal.3", tone: .beak)
              }
              if !charge.items.isEmpty {
                Chip("\(charge.items.count) items", icon: "list.bullet.rectangle", tone: .beak)
              }
              if charge.match != nil { Chip("Matched to plan", icon: "link", tone: .kelp) }
              if refund { Chip("Refund", icon: "arrow.uturn.backward", tone: .kelp) }
            }
          }
          Spacer(minLength: 4)
          VStack(alignment: .trailing, spacing: 4) {
            Money(charge.amount, size: .title, tone: refund ? .kelp : nil)
            if let held = charge.held, held != charge.amount {
              Text("was \(held.usd)").font(Typo.small).foregroundStyle(Palette.ink2).strikethrough()
            }
            if charge.held != nil && !charge.pending {
              Stamp("Posted", tone: .kelp).transition(.scale(scale: 1.8).combined(with: .opacity))
            }
          }
        }
        if showSplit && shared {
          Perforation()
          SplitBar(amounts: charge.allocations, members: members, height: 8)
        }
      }
      .padding(Space.m + 2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .fill(selected ? Tone.beak.wash : Palette.raised)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(
          selected ? Tone.beak.fill : charge.pending ? Tone.sun.fill.opacity(0.9) : Palette.line,
          style: StrokeStyle(lineWidth: selected ? 1.5 : 1, dash: charge.pending ? [6, 4] : []))
      )
      .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    .buttonStyle(.plain).disabled(action == nil)
    .animation(.spring(duration: 0.45, bounce: 0.35), value: charge.pending)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(label)
    .accessibilityHint(action == nil ? "" : "Opens the charge")
    .accessibilityIdentifier("ticket.\(charge.bankID ?? charge.name)")
  }
  private var label: String {
    var text = "\(charge.name), \(charge.amount.usd), \(charge.card.rawValue), "
    text += charge.pending ? "pending hold" : "posted"
    if shared { text += ", your share \(charge.mine.usd), others \(charge.owed.usd)" }
    if charge.match != nil { text += ", matched to a planned expense" }
    return text
  }
}

// A planned expense waiting on a date.
struct BookingRow: View {
  let booking: Booking
  var body: some View {
    HStack(spacing: Space.m) {
      VStack(spacing: 0) {
        Text(booking.date.formatted(.dateTime.month(.abbreviated)).uppercased())
          .font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(Tone.beak.onFill)
          .frame(maxWidth: .infinity).padding(.vertical, 2).background(Tone.beak.fill)
        Text(booking.date.formatted(.dateTime.day()))
          .font(.system(.callout, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink)
          .frame(maxWidth: .infinity).padding(.vertical, 2)
      }
      .frame(width: 38).background(Palette.raised)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text(booking.name).font(.body).foregroundStyle(Palette.ink).lineLimit(1)
        Text(booking.date.away).font(Typo.small).foregroundStyle(Palette.ink2)
      }
      Spacer(minLength: 4)
      Money(booking.amount, size: .body, tone: booking.amount < 0 ? .kelp : nil)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(booking.name), \(booking.amount.usd), \(booking.date.long)")
  }
}

// MARK: Toast

struct Toast: Identifiable, Equatable {
  let id = UUID()
  var title: String
  var detail = ""
  var tone = Tone.kelp
  var icon = "checkmark.circle.fill"
  var undo = false
}

struct ToastView: View {
  let toast: Toast
  var onUndo: () -> Void
  var onClose: () -> Void
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: toast.icon).font(.title3.weight(.semibold)).foregroundStyle(toast.tone.ink)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(toast.title).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        if !toast.detail.isEmpty {
          Text(toast.detail).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 4)
      if toast.undo {
        Button("Undo", action: onUndo).buttonStyle(.puffin(.secondary, compact: true))
          .accessibilityIdentifier("toast.undo")
      }
      Button(action: onClose) {
        Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Palette.ink2)
          .frame(width: 30, height: 30).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel("Dismiss")
    }
    .padding(Space.m + 2).frame(maxWidth: 520)
    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.raised))
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(toast.tone.fill.opacity(0.45))
    )
    .shadow(color: Palette.shadow.opacity(0.22), radius: 22, y: 10)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("toast")
  }
}
