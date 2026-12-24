import FinanceCore
import SwiftUI

struct RecurringView: View {
    @Environment(Store.self) private var store
    @State private var accountId: Int?
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let data = store.data, today = store.today
        let names = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let rules = data.rules
            .filter { accountId == nil || $0.accountId == accountId || $0.toAccountId == accountId }
            .sorted { alphabetical($0.label, $1.label) }
        func ended(_ r: RecurringRule) -> Bool { !r.active || r.endDate.map { $0 < today } == true }
        let active = rules.filter { !ended($0) }, old = rules.filter(ended)
        let charges = active.filter { $0.type == .expense }.reduce(0) { $0 + $1.monthlyEquivalent }
        let income = active.filter { $0.type == .income }.reduce(0) { $0 + $1.monthlyEquivalent }

        return ThemedList {
            Section {
                total("Charges", charges)
                total("Revenus", income)
                total("Solde récurrent", income + charges)
                if data.accounts.count > 1 {
                    AccountPicker(label: "Compte", selection: $accountId, empty: "Tous")
                }
            } header: {
                Text("Par mois en moyenne")
            } footer: {
                Text("Hors virements internes. Soit \(store.money((income + charges) * 12, signed: true)) par an.")
            }
            Section("Actives") {
                if active.isEmpty {
                    Hint("Aucune récurrence. Ajoutez votre salaire, votre loyer, vos abonnements…")
                }
                ForEach(active) { row($0, names, next: $0.next(from: today).map { "prochaine le \($0.numeric)" } ?? "aucune échéance à venir", ended: false) }
            }
            if !old.isEmpty {
                Section("Terminées ou suspendues") {
                    ForEach(old) { row($0, names, next: "terminée", ended: true) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nouvelle récurrence", systemImage: "plus") { editor = .rule(nil) }.disabled(data.accounts.isEmpty)
            }
        }
        .editor($editor)
        .confirmation($ask)
    }

    private func total(_ title: String, _ cents: Cents) -> some View {
        LabeledContent(title) { MoneyText(cents: cents, signed: true, tone: true) }
    }

    private func row(_ r: RecurringRule, _ names: [Int: String], next: String, ended: Bool) -> some View {
        let account = names[r.accountId] ?? ""
        let frequency = r.frequency.isCustom ? r.frequency.label.replacingOccurrences(of: "N", with: "\(r.interval)") : r.frequency.label
        let where_ = r.type == .transfer ? "\(account) → \(r.toAccountId.flatMap { names[$0] } ?? "")" : account
        return Button { editor = .rule(r) } label: {
            OperationRow(day: nil, label: r.label, detail: "\(frequency) · \(next)\n\(where_)", cents: r.signedAmount) {
                if r.type == .transfer {
                    Badge("virement")
                }
                if !r.certain {
                    Badge("incertain", Palette.warning)
                }
                ForEach(r.tags.prefix(3), id: \.self) { Badge($0, Palette.accentText) }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { actions(r, ended) }
        .swipeActions { actions(r, ended) }
    }

    @ViewBuilder private func actions(_ r: RecurringRule, _ ended: Bool) -> some View {
        Button("Supprimer", systemImage: "trash") {
            ask = Confirmation(title: "Supprimer « \(r.label) » ?", message: "Les opérations déjà validées restent dans l'historique.",
                               button: "Supprimer") { store.perform { $0.deleteRule(r.id) } }
        }
        .tint(.red)
        if !ended {
            Button("Arrêter", systemImage: "stop.circle") {
                ask = Confirmation(title: "Arrêter « \(r.label) » ?",
                                   message: "Plus aucune échéance après aujourd'hui. L'historique est conservé.", button: "Arrêter") {
                    store.perform { try $0.endRule(r.id, lastDate: store.today) }
                }
            }
        }
    }
}
