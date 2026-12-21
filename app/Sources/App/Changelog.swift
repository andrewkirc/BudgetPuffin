// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct Changelog: View {
  private struct Release: Decodable {
    let version: String
    let changes: [String]
  }

  private static let releases: [Release] = {
    guard let url = Bundle.main.url(forResource: "Changelog", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [] }
    return (try? JSONDecoder().decode([Release].self, from: data)) ?? []
  }()

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    #if os(macOS)
      VStack(spacing: 0) {
        HStack {
          Text("Changelog").font(.title2.bold()).accessibilityAddTraits(.isHeader)
          Spacer()
          Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }.padding()
        Divider()
        history
      }.frame(width: 440, height: 480)
    #else
      history.navigationTitle("Changelog").navigationBarTitleDisplayMode(.inline)
    #endif
  }

  private var history: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if Self.releases.isEmpty {
          Text("Release notes are unavailable in this build.")
        }
        ForEach(Self.releases, id: \.version) { release in
          Text("Version \(release.version)").font(.headline).accessibilityAddTraits(.isHeader)
          ForEach(release.changes, id: \.self) { change in
            Text(change).fixedSize(horizontal: false, vertical: true)
          }
          if release.version != Self.releases.last?.version { Divider() }
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }
  }
}
