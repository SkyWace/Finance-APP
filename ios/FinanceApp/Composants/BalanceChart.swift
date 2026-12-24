import Charts
import FinanceCore
import SwiftUI

/// Solde reel (trait plein) puis prevu (tirets) : les deux se distinguent par leur trait et la
/// legende, pas seulement par la couleur.
struct BalanceChart: View {
    @Environment(Store.self) private var store
    let forecast: Forecast

    private struct Point: Identifiable {
        let id: String
        let series: String
        let date: Date
        let euros: Double
    }

    private func points(_ list: [Forecast.Point], _ series: String) -> [Point] {
        list.map { Point(id: "\(series)\($0.date.epochDay)", series: series, date: $0.date.date, euros: Double($0.balance) / 100) }
    }

    var body: some View {
        let privacy = store.data.settings.privacy
        let long = (forecast.history.count + forecast.projection.count) > 200
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(points(forecast.history, "Réel") + points(forecast.projection, "Prévision")) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Solde", p.euros), series: .value("Série", p.series))
                        .foregroundStyle(p.series == "Réel" ? Palette.accent : Palette.forecast)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, dash: p.series == "Réel" ? [] : [6, 4]))
                }
                if forecast.lowest.balance < 0 {
                    RuleMark(y: .value("Zéro", 0)).foregroundStyle(Palette.negative).lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine().foregroundStyle(Palette.track)
                    if !privacy, let euros = value.as(Double.self) {
                        AxisValueLabel(euros.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "fr_FR"))))
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    if let date = value.as(Date.self) {
                        let day = Day(date)
                        AxisValueLabel(long ? "\(day.short.suffix(2))/\(day.parts.year)" : day.short)
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)

            HStack(spacing: 16) {
                legend("Réel", Palette.accent, [])
                legend("Prévision", Palette.forecast, [6, 4])
            }
        }
    }

    private var summary: String {
        "Évolution du solde du \(forecast.history.first?.date.long ?? "") au \(forecast.projection.last?.date.long ?? ""), "
            + "point bas \(store.money(forecast.lowest.balance)) le \(forecast.lowest.date.long)"
    }

    private func legend(_ name: String, _ color: Color, _ dash: [CGFloat]) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 0, y: 5)); $0.addLine(to: CGPoint(x: 24, y: 5)) }
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, dash: dash))
                .frame(width: 24, height: 10)
            Text(name).font(.caption).foregroundStyle(Palette.muted)
        }
        .accessibilityHidden(true)
    }
}
