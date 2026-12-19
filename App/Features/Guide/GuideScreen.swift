import SwiftUI

// Every feature, and where to try it.
struct GuideScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    Page(.plain) {
      PageHeader(
        eyebrow: "Field guide", title: "Field guide",
        narrative: [
          .t("Everything here runs on sample data. "), .f("Bank, card and sync activity are simulated", .dusk),
          .t(". Pick a demonstration or open any feature."),
        ]
      ) {
        if deck != .phone { Puffin(mood: .curious, size: 84) }
      }
      Board {
        GuideDemoCard().boardFull
        ForEach(GuideCatalog.groups) { GuideGroupCard(group: $0) }
        GuideNoteCard(
          title: "What is simulated", icon: "testtube.2", tone: .dusk,
          lines: GuideCatalog.simulated, id: "guide.simulated")
        GuideNoteCard(
          title: "Known gaps", icon: "exclamationmark.triangle.fill", tone: .sun,
          lines: GuideCatalog.gaps, id: "guide.gaps")
        if deck == .desk { GuideKeysCard() }
      }
    }
    .accessibilityIdentifier("screen.guide")
  }
}

// MARK: Demonstrations

private struct GuideDemoCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Try a demonstration", subtitle: "Each one starts fresh and takes you to Today.", icon: "play.circle.fill", tone: .beak) {
        Button("Reset demo") { model.present(.reset) }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("guide.reset")
      }
      let wide = width > 640
      let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: Space.m)) : AnyLayout(VStackLayout(spacing: Space.s))
      layout {
        ForEach(Scenario.allCases) { s in
          Button {
            model.start(s)
            model.go(.today)
          } label: {
            HStack(alignment: .top, spacing: Space.m) {
              IconTile(s.icon, tone: s.tone, size: 40)
              VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
                Text(s.summary).font(Typo.small).foregroundStyle(Palette.ink2)
                  .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
              }
              Spacer(minLength: 0)
              Image(systemName: "play.fill").font(.caption.weight(.bold)).foregroundStyle(s.tone.ink)
                .padding(.top, 6).accessibilityHidden(true)
            }
            .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxHeight: wide ? .infinity : nil, alignment: .top)
            .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(s.tone.wash))
            .overlay(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(s.tone.fill.opacity(0.3), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Start \(s.title)")
          .accessibilityHint(s.summary)
          .accessibilityIdentifier("guide.demo.\(s.rawValue)")
        }
      }
    }
    .card()
  }
}

// MARK: Checklist

private struct GuideGroupCard: View {
  @Environment(AppModel.self) private var model
  let group: GuideGroup
  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      CardHeader(group.title, icon: group.icon, tone: group.tone) {
        Text("\(group.items.count)").font(Typo.round(.caption, .bold)).foregroundStyle(Palette.ink3)
          .accessibilityLabel("\(group.items.count) features")
      }
      ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
        if index > 0 { Hairline() }
        GuideRow(item: item)
      }
    }
    .card()
    .accessibilityIdentifier("guide.group.\(group.title)")
  }
}

private struct GuideRow: View {
  @Environment(AppModel.self) private var model
  let item: GuideItem
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: Space.s) {
        Text(item.name).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: Space.s)
        Chip(item.status.text, icon: item.status.icon, tone: item.status.tone)
      }
      HStack(alignment: .bottom, spacing: Space.s) {
        Text(item.text).font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: Space.s)
        LinkButton("Show me") { open(item.target) }
          .fixedSize()
          .accessibilityLabel("Show me \(item.name)")
          .accessibilityHint(item.target.label)
          .accessibilityIdentifier("guide.show.\(item.name)")
      }
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .contain)
  }
  private func open(_ target: GuideTarget) {
    switch target {
    case .page(let place): model.go(place)
    case .budget: model.present(.budget)
    case .connect: model.present(.connect)
    case .appleImport: model.present(.appleImport)
    case .household: model.present(.household)
    case .receipt: model.present(.receipt(nil))
    }
  }
}

// MARK: Notes

private struct GuideNoteCard: View {
  let title: String
  let icon: String
  let tone: Tone
  let lines: [String]
  let id: String
  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      CardHeader(title, icon: icon, tone: tone)
      ForEach(lines, id: \.self) { line in
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
          Circle().fill(tone.fill).frame(width: 6, height: 6).accessibilityHidden(true)
          Text(line).font(Typo.note).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .card(.tinted(tone))
    .accessibilityIdentifier(id)
  }
}

private struct GuideKeysCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      CardHeader("Keyboard", icon: "keyboard", tone: .neutral)
      ForEach(GuideCatalog.keys, id: \.0) { key, text in
        HStack {
          Text(key).font(Typo.round(.subheadline, .bold)).foregroundStyle(Palette.ink)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.well))
            .frame(minWidth: 64, alignment: .leading)
          Text(text).font(Typo.note).foregroundStyle(Palette.ink2)
          Spacer()
        }
        .accessibilityElement(children: .combine)
      }
    }
    .card()
    .accessibilityIdentifier("guide.keys")
  }
}
