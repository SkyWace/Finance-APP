import FinanceCore
import SwiftUI

struct AvailableView: View {
    @Environment(Store.self) private var store
    @State private var type: HorizonType?
    @State private var custom = Day.today

    var body: some View {
        let today = store.today
        let chosen = type ?? store.data.settings.defaultHorizon
        let (horizon, result) = store.data.available(chosen, today: today, custom: custom)
        ThemedList {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Jusqu'au \(horizon.end.long)").foregroundStyle(Palette.muted)
                    MoneyText(cents: result.available, signed: true, tone: true).font(.largeTitle.bold()).minimumScaleFactor(0.6)
                    if chosen == .nextPayday {
                        Text(horizon.payday.map { "Prochaine paie le \($0.long) : ce qui doit tenir jusqu'à la veille." }
                            ?? "Aucun revenu récurrent trouvé : fin du mois utilisée.").font(.footnote)
                    }
                    Hint("Ce qui reste si aucune autre dépense variable n'a lieu d'ici là.")
                }
                if result.available < 0 {
                    Label("Les dépenses prévues dépassent l'argent disponible d'ici le \(horizon.end.long).",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning)
                }
                Picker("Échéance", selection: Binding { chosen } set: { type = $0 }) {
                    ForEach(HorizonType.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if chosen == .customDate {
                    DayRow(label: "Date", day: $custom, from: today)
                }
                Toggle("Compter les revenus prévus jugés certains", isOn: store.setting(\.includeCertainIncome))
            }
            ForEach(result.sections, id: \.kind) { s in
                Section {
                    if s.lines.isEmpty {
                        Hint("Aucun compte inclus dans le disponible : activez « Inclus dans le disponible » sur votre compte courant.")
                    }
                    ForEach(Array(s.lines.enumerated()), id: \.offset) { _, l in
                        OperationRow(day: l.date, label: l.label, detail: "", cents: l.amount) {
                            if l.overdue {
                                Badge("en retard", Palette.warning)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(s.kind.title)
                        if !s.counted {
                            Badge("non compté")
                        }
                        Spacer()
                        MoneyText(cents: s.total, signed: true)
                    }
                }
            }
            Section {} footer: {
                Text("Solde actuel des comptes inclus − dépenses prévues jusqu'à l'échéance (retards compris) ± virements vers "
                    + "l'épargne − reste des budgets et effort des objectifs « à réserver » + revenus prévus jugés certains.")
            }
        }
    }
}

struct ForecastView: View {
    @Environment(Store.self) private var store
    @State private var range = 1

    private static let ranges: [(label: String, days: Int, history: Int)] = [
        ("7 j", 7, 14), ("30 j", 30, 30), ("3 mois", 90, 60), ("12 mois", 365, 90), ("24 mois", 730, 90),
    ]

    var body: some View {
        let r = Self.ranges[range]
        let f = store.data.forecast(today: store.today, historyDays: r.history, days: r.days)
        let end = f.projection[f.projection.count - 1]
        CardPage {
            Picker("Horizon", selection: $range) {
                ForEach(Self.ranges.indices, id: \.self) { Text(Self.ranges[$0].label).tag($0) }
            }
            .pickerStyle(.segmented)
            Card(title: "Solde des comptes inclus dans le disponible") { BalanceChart(forecast: f) }
            Tiles {
                Tile(title: "Solde prévu", cents: end.balance, tone: true, detail: "le \(end.date.long)")
                Tile(title: "Point bas", cents: f.lowest.balance, tone: true, detail: "le \(f.lowest.date.long)")
            }
            Card {
                if let negative = f.firstNegative {
                    Label("Solde négatif à partir du \(negative.date.long)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.negative)
                } else {
                    Label("Aucun solde négatif sur toute la période", systemImage: "checkmark.circle").foregroundStyle(Palette.positive)
                }
                Hint("La prévision ajoute au solde actuel les opérations prévues et les échéances récurrentes ; les dépenses variables "
                    + "non saisies (courses, loisirs…) n'y figurent pas.")
            }
        }
    }
}
