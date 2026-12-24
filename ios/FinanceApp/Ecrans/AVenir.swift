import FinanceCore
import SwiftUI

struct UpcomingView: View {
    @Environment(Store.self) private var store
    @State private var days = 60
    @State private var accountId: Int?
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let data = store.data, today = store.today
        let names = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let items = data.upcomingForDisplay(today: today, until: today.plus(days: days)).filter {
            accountId == nil || $0.accountId == accountId || ($0.type == .transfer && $0.transferAccountId == accountId)
        }
        ThemedList {
            Section {
                Picker("Période", selection: $days) {
                    Text("7 prochains jours").tag(7)
                    Text("30 prochains jours").tag(30)
                    Text("60 prochains jours").tag(60)
                    Text("6 prochains mois").tag(180)
                }
                AccountPicker(label: "Compte", selection: $accountId, empty: "Tous")
            }
            Section {
                if items.isEmpty {
                    Hint("Rien de prévu sur cette période. Les opérations récurrentes et les opérations « prévues » apparaissent ici.")
                }
                ForEach(items, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 10) {
                        OperationRow(day: i.date, label: i.label, detail: detail(i, names), cents: i.amount) {
                            if i.date < today {
                                Badge("en retard", Palette.warning)
                            }
                            if !i.certain {
                                Badge("incertain", Palette.warning)
                            }
                        }
                        actions(i)
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                Text("Valider enregistre l'opération avec sa date et son montant réels. Une échéance récurrente non validée reste "
                    + "« en retard » pendant 14 jours.")
            }
        }
        .toolbar { ToolbarItem(placement: .primaryAction) { NewOperationMenu(editor: $editor) } }
        .editor($editor)
        .confirmation($ask)
    }

    private func detail(_ i: PlannedItem, _ names: [Int: String]) -> String {
        let account = names[i.accountId] ?? ""
        if i.type == .transfer {
            return "\(account) → \(i.transferAccountId.flatMap { names[$0] } ?? "")"
        }
        return [account, store.data.categoryPath(i.categoryId)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func actions(_ i: PlannedItem) -> some View {
        HStack {
            Spacer()
            switch i.source {
            case .recurring(let rule):
                Button("Ignorer") {
                    ask = Confirmation(title: "Ignorer cette échéance ?",
                                       message: "« \(i.label) » du \(i.date.long) ne sera pas comptée.", button: "Ignorer") {
                        store.perform { try $0.skipOccurrence(ruleId: rule, occurrence: i.date) }
                    }
                }
                Button("Valider") { editor = .confirm(i, ruleId: rule) }.fontWeight(.semibold)
            case .planned(let id):
                Button("Modifier") {
                    editor = store.data.transactions.first { $0.id == id }.map { .operation($0) }
                }
            }
        }
        .buttonStyle(.bordered) // plusieurs boutons dans une ligne : chacun reste independant
        .controlSize(.small)
    }
}
