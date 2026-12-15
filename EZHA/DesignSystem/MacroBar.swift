import EZHAKit
import SwiftUI

/// Intake and balance stay visible together, even with large text.
struct MacroBar: View {
  var title: LocalizedStringResource
  var goal: Double
  var eaten: Double
  var color: Color
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var remaining: Double { (goal - eaten).rounded() }

  private func grams(_ amount: Double) -> String {
    amount.formatted(.number.precision(.fractionLength(0)))
  }

  private var spoken: String {
    let name = String(localized: title)
    let intake = String(localized: "\(name), \(grams(eaten)) grams eaten")
    guard goal > 0 else { return intake }
    let amount = grams(abs(remaining))
    return remaining < 0
      ? String(localized: "\(intake), \(amount) grams over")
      : String(localized: "\(intake), \(amount) grams left")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.subheadline.weight(.semibold))
      Text("\(grams(goal > 0 ? abs(remaining) : eaten)) g")
        .font(.system(.title2, design: .rounded, weight: .bold))
        .monospacedDigit()
      Text(goal <= 0 ? "eaten" : remaining < 0 ? "over" : "left")
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if goal > 0 {
        GeometryReader { proxy in
          let percent = Double(Macros.barPercent(eaten: eaten, target: goal)) / 100
          Capsule().fill(Color.track)
            .overlay(alignment: .leading) {
              Capsule().fill(color).frame(width: proxy.size.width * percent)
            }
        }
        .frame(height: 7)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: eaten)
        Text("\(grams(eaten)) g eaten")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityRepresentation {
      Text(verbatim: spoken)
        .accessibilityIdentifier(String(localized: title))
    }
  }
}

/// "P 40g · C 70g · F 20g", and with `showsFiber` "· Fiber 6g" when fiber is known.
/// `isFiberPartial`: some foods have no fiber data, so the value is a lower bound ("≥ 6g").
struct MacroLine: View {
  var macros: MacroTotals
  var showsFiber = false
  var isFiberPartial = false

  private var fiber: String? {
    guard showsFiber, let fiber = macros.fiber else { return nil }
    return fiber.formatted(.number.precision(.fractionLength(0)))
  }

  var body: some View {
    let base = Text(
      "P \(macros.protein, format: .number.precision(.fractionLength(0)))g · C \(macros.carbs, format: .number.precision(.fractionLength(0)))g · F \(macros.fat, format: .number.precision(.fractionLength(0)))g"
    )
    let spoken = Text(
      "Protein \(macros.protein, format: .number.precision(.fractionLength(0))) grams, carbs \(macros.carbs, format: .number.precision(.fractionLength(0))) grams, fat \(macros.fat, format: .number.precision(.fractionLength(0))) grams"
    )
    Group {
      if let fiber {
        Text("\(base) · Fiber \(isFiberPartial ? "≥ " : "")\(fiber)g")
      } else {
        base
      }
    }
    .fontDesign(.rounded)
    .monospacedDigit()
    .accessibilityLabel(
      fiber.map {
        isFiberPartial
          ? Text("\(spoken), fiber at least \($0) grams") : Text("\(spoken), fiber \($0) grams")
      } ?? spoken)
  }
}

/// "640 kcal"
struct KcalText: View {
  var value: Double

  var body: some View {
    Text("\(value, format: .number.precision(.fractionLength(0))) kcal")
      .fontDesign(.rounded)
      .monospacedDigit()
  }
}

#Preview {
  VStack(spacing: 20) {
    MacroBar(title: "Protein", goal: 140, eaten: 40, color: .brandSecondary)
    MacroBar(title: "Fat", goal: 70, eaten: 90, color: .brandPrimary)
    MacroLine(macros: MacroTotals(calories: 640, protein: 40, carbs: 70, fat: 20))
  }
  .padding()
}
