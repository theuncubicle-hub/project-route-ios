import RouteCore
import SwiftUI

/// "Route Comparison": original order vs. optimized order, same legs and assumptions.
struct ComparisonView: View {
    @Environment(TripStore.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.mpgKey) private var mpg = 0.0
    @AppStorage(AppSettings.priceKey) private var price = 0.0

    private var fuel: FuelSettings { FuelSettings(mpg: mpg, price: price) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let plan = trip.plan {
                    if let original = plan.original {
                        savingsCard(original: original, optimized: plan.estimate)
                        OrderCard(title: "Original Order", note: "Your stops", stops: trip.stops.count,
                                  leg: original, fuel: fuel, recommended: false)
                    } else {
                        Text("Your original order couldn't be estimated, so savings aren't available for this trip.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    OrderCard(title: "Optimized Order", note: "Recommended", stops: trip.stops.count,
                              leg: plan.estimate, fuel: fuel, recommended: true)
                    Button {
                        dismiss()
                    } label: {
                        Label("View Full Route", systemImage: "map")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .controlSize(.large)
                    Text("Estimates use Apple Maps drive times and distances when you planned, plus your MPG and gas price. Traffic, closures and store hours can change.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ContentUnavailableView("No Route Yet", systemImage: "map",
                                           description: Text("Optimize a trip to compare it with your order."))
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Route Comparison")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Done") { dismiss() }
        }
    }

    private func savingsCard(original: Leg, optimized: Leg) -> some View {
        let seconds = original.seconds - optimized.seconds
        let miles = original.miles - optimized.miles
        let better = seconds >= 60 || miles >= 0.1
        return VStack(spacing: 16) {
            Label(better ? "Optimized Route Saves" : "Your Order Is Already Efficient", systemImage: "leaf.fill")
                .font(.title3.bold())
                .foregroundStyle(.primary)
                .labelStyle(SavingsLabelStyle())
            if better {
                HStack(spacing: 0) {
                    SavingsColumn(systemImage: "clock", value: change(Format.duration(seconds), seconds),
                                  note: percent(seconds, of: original.seconds, word: "faster"))
                    Divider().frame(height: 64)
                    SavingsColumn(systemImage: "road.lanes", value: change(Format.miles(miles), miles),
                                  note: percent(miles, of: original.miles, word: "less"))
                    Divider().frame(height: 64)
                    if let before = fuel.cost(original), let after = fuel.cost(optimized) {
                        SavingsColumn(systemImage: "fuelpump", value: change(Format.money(before - after), before - after),
                                      note: "est. fuel")
                    } else {
                        SavingsColumn(systemImage: "fuelpump", value: "—", note: "Add fuel info in Settings")
                    }
                }
            } else {
                Text("Optimizing found no meaningful savings for these stops.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    /// Shows a plus sign when the optimized order is worse on this measure.
    private func change(_ text: String, _ saved: Double) -> String {
        saved < 0 ? "+" + text : text
    }

    private func percent(_ saved: Double, of total: Double, word: String) -> String {
        guard total > 0, saved > 0 else { return saved < 0 ? "more" : "same" }
        return "\(Int((saved / total * 100).rounded()))% \(word)"
    }
}

private struct SavingsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.foregroundStyle(.green)
            configuration.title
        }
    }
}

private struct SavingsColumn: View {
    let systemImage: String
    let value: String
    let note: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.green)
            Text(value)
                .font(.title3.bold())
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }
}

private struct OrderCard: View {
    let title: String
    let note: String
    let stops: Int
    let leg: Leg
    let fuel: FuelSettings
    let recommended: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.title3)
                    .foregroundStyle(recommended ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    (Text(title).font(.headline) + Text("  " + note).font(.subheadline).foregroundColor(.secondary))
                    Text(Format.stops(stops))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if recommended {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Recommended")
                }
            }
            HStack(spacing: 0) {
                metric(Format.duration(leg.seconds))
                Divider().frame(height: 24)
                metric(Format.miles(leg.miles))
                Divider().frame(height: 24)
                metric(fuel.cost(leg).map(Format.money) ?? "—")
            }
        }
        .padding(16)
        .background(recommended ? Color.accentColor.opacity(0.1) : Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            if recommended {
                RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func metric(_ value: String) -> some View {
        Text(value)
            .font(.headline)
            .monospacedDigit()
            .frame(maxWidth: .infinity)
    }
}
