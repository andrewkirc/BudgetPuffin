// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct ButtonChecks {
  static func main() {
    lines()
    names()
    print("Button checks passed")
  }

  // Buttons share one line, or every line is full: one wide button or two equal halves.
  static func lines() {
    let space: CGFloat = 10
    func fit(_ widths: [CGFloat], _ room: CGFloat) -> [[Int]] {
      ButtonLines.fit(widths, in: room, spacing: space)
    }
    assert(fit([100, 100], 210) == [[0, 1]])
    assert(fit([100, 100], 209) == [[0], [1]])
    assert(fit([100, 80, 80], 280) == [[0, 1, 2]])
    assert(fit([100, 80, 80], 250) == [[0], [1, 2]], "The first one takes the whole line")
    assert(fit([100, 130, 80], 250) == [[0], [1], [2]])
    assert(fit([100, 100, 100, 100], 300) == [[0, 1], [2, 3]])
    assert(fit([300], 200) == [[0]])
    assert(fit([], 200) == [[]])
    var random = SystemRandomNumberGenerator()
    for _ in 0..<2_000 {
      let widths = (0..<Int.random(in: 1...6, using: &random)).map { _ in
        CGFloat(Int.random(in: 40...220, using: &random))
      }
      let room = CGFloat(Int.random(in: 220...900, using: &random))
      let result = fit(widths, room)
      assert(result.flatMap { $0 } == Array(widths.indices), "Every button once, in order")
      if result.count == 1 {
        assert(ButtonLines.width(widths, space) <= room)
        continue
      }
      for line in result {
        assert(line.count <= 2)
        let each = (room - space * CGFloat(line.count - 1)) / CGFloat(line.count)
        assert(line.allSatisfy { widths[$0] <= each }, "Words never lose room to a neighbor")
      }
      // Only the first line can hold one button while others hold two.
      assert(result.dropFirst().allSatisfy { $0.count == result.last!.count })
    }
  }

  static func names() {
    assert(ShortName.choices("Cafe") == ["Cafe"])
    assert(
      ShortName.choices("Whole Foods Market Downtown")
        == ["Whole Foods Market Downtown", "Whole Foods Market", "Whole Foods", "Whole"])
    // It never stops on a joining word.
    assert(ShortName.choices("Bank of America") == ["Bank of America", "Bank", "Bank"])
  }
}
