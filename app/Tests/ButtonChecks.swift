// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct ButtonChecks {
  static func main() throws {
    lines()
    names()
    try styles()
    try sheets()
    print("Button checks passed")
  }

  // Buttons share one line, or every line is full: one wide button or two equal halves.
  static func lines() {
    let space: CGFloat = 10
    // The first arrangement that fits, as ButtonRow picks it.
    func fit(_ widths: [CGFloat], _ room: CGFloat) -> [[Int]] {
      let shape =
        ButtonShape.allCases.first { $0.width(for: widths, spacing: space) <= room } ?? .stack
      return shape.lines(widths.count)
    }
    precondition(fit([100, 100], 210) == [[0, 1]])
    precondition(fit([100, 100], 209) == [[0], [1]])
    precondition(fit([100, 80, 80], 280) == [[0, 1, 2]])
    precondition(fit([100, 80, 80], 250) == [[0], [1, 2]], "The first one takes the whole line")
    precondition(fit([100, 130, 80], 250) == [[0], [1], [2]])
    precondition(fit([100, 100, 100, 100], 300) == [[0, 1], [2, 3]])
    precondition(fit([300], 200) == [[0]])
    for _ in 0..<2_000 {
      let widths = (0..<Int.random(in: 1...6)).map { _ in CGFloat(Int.random(in: 40...220)) }
      let room = CGFloat(Int.random(in: 220...900))
      let lines = fit(widths, room)
      precondition(lines.flatMap { $0 } == Array(widths.indices), "Every button once, in order")
      if lines.count == 1 {
        precondition(widths.reduce(0, +) + space * CGFloat(widths.count - 1) <= room)
        continue
      }
      for line in lines {
        let each = (room - space * CGFloat(line.count - 1)) / CGFloat(line.count)
        precondition(line.count <= 2 && line.allSatisfy { widths[$0] <= each })
      }
      // Only the first line can hold one button while others hold two.
      precondition(lines.dropFirst().allSatisfy { $0.count == lines.last!.count })
    }
  }

  static func names() {
    precondition(ShortName.choices("Cafe") == ["Cafe"])
    precondition(
      ShortName.choices("Whole Foods Market Downtown")
        == ["Whole Foods Market Downtown", "Whole Foods Market", "Whole Foods", "Whole"])
    // It never stops on a joining word.
    precondition(ShortName.choices("Bank of America") == ["Bank of America", "Bank", "Bank"])
  }

  // Raw system styles let words wrap, and a plain HStack squeezes the buttons inside it.
  // A comment on the HStack's own line says why one is fine.
  static func styles() throws {
    let files = sources()
    var problems = [String]()
    let raw = try Regex(#"buttonStyle\(\s*\.(bordered|borderedProminent|borderless)\)"#)
    for file in files where file.lastPathComponent != "Buttons.swift" {
      let text = try String(contentsOf: file, encoding: .utf8)
      let lines = text.components(separatedBy: "\n")
      for match in text.matches(of: raw) {
        let line = text[..<match.range.lowerBound].components(separatedBy: "\n").count
        problems.append(
          "\(file.lastPathComponent):\(line) use .primary, .secondary, .quiet or MenuButton")
      }
      for (index, line) in lines.enumerated() where line.contains("HStack") && line.hasSuffix("{") {
        let indent = line.prefix { $0 == " " }.count
        let inside = lines[(index + 1)...].prefix { $0.isEmpty || $0.prefix { $0 == " " }.count > indent }
        let direct = inside.filter { $0.prefix { $0 == " " }.count == indent + 2 }
        let buttons = direct.filter {
          $0.contains(#/^ *(Button|Menu|MenuButton|ShareLink|Link)( ?\{|\()/#)
        }
        if buttons.count > 1 {
          problems.append("\(file.lastPathComponent):\(index + 1) put these buttons in a ButtonRow")
        }
      }
    }
    if !problems.isEmpty {
      print("A button's words could wrap. See Sources/App/Buttons.swift.")
      print(problems.sorted().joined(separator: "\n"))
      exit(1)
    }
  }

  // A sheet as tall as the screen would cross the fold of a bent phone.
  static func sheets() throws {
    var missing = [String]()
    for file in sources() {
      let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
      for (index, line) in lines.enumerated() where line.contains(".sheet(") {
        let indent = line.prefix { $0 == " " }.count
        let inside = lines[(index + 1)...].prefix {
          $0.isEmpty || $0.prefix { $0 == " " }.count > indent || $0.contains("}) {")
        }
        let end = min(lines.count, index + inside.count + 2)
        // A Mac has no fold.
        let mac = lines[..<index].last { $0.contains(#/^ *#(if|else|endif)/#) }?.contains("macOS") == true
        if !mac && !lines[index..<end].contains(where: { $0.contains(".foldSheet(") }) {
          missing.append("\(file.lastPathComponent):\(index + 1)")
        }
      }
    }
    precondition(missing.isEmpty, "Add .foldSheet() to the sheet at \(missing.joined(separator: ", "))")
  }

  static func sources() -> [URL] {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources")
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    precondition(files.count > 20)
    return files
  }
}
