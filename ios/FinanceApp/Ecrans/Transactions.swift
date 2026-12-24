import FinanceCore
import SwiftUI

struct TransactionsView: View {
    @Environment(Store.self) private var store
    @State private var filter = TransactionFilter()
    @State private var filtering = false
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let data = store.data, today = store.today
        let results = data.search(filter, today: today)
        let names = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        ThemedList {
            if let account = filter.accountId {
                let outlook = data.balanceOutlook(accountId: account, today: today)
                Section(names[account] ?? "") {
                    LabeledContent("Solde actuel") { MoneyText(cents: outlook.current, signed: true, tone: true) }
                    LabeledContent("Fin du mois prévu") { MoneyText(cents: outlook.endOfMonth, signed: true, tone: true) }
                }
            }
            if filter != TransactionFilter() && !results.isEmpty {
                Section {
                    let counted = results.filter { $0.type != .transfer && $0.status != .cancelled }.map(\.amount)
                    LabeledContent("Dépensé") { MoneyText(cents: counted.filter { $0 < 0 }.reduce(0, +)) }
                    LabeledContent("Reçu") { MoneyText(cents: counted.filter { $0 > 0 }.reduce(0, +)) }
                } header: {
                    Text("\(results.count) opération(s)")
                } footer: {
                    Text("Virements internes et annulations exclus des totaux.")
                }
            }
            ForEach(months(results), id: \.0) { month, rows in
                Section(month.longMonth) {
                    ForEach(rows) { t in
                        Button { editor = .operation(t) } label: { row(t, names) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button("Supprimer") { delete(t) }.tint(.red)
                            }
                    }
                }
            }
        }
        .overlay {
            if results.isEmpty {
                ContentUnavailableView(data.transactions.isEmpty ? "Aucune opération" : "Aucun résultat", systemImage: "list.bullet",
                                       description: Text(data.transactions.isEmpty ? "Ajoutez votre première dépense avec le bouton +."
                                           : "Aucune opération ne correspond à ces critères."))
            }
        }
        .searchable(text: $filter.text, prompt: "Rechercher")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: CSVFile(name: "operations-\(today.iso).csv", data: data, rows: results),
                          preview: SharePreview("Opérations (CSV)")) {
                    Label("Exporter (CSV)", systemImage: "square.and.arrow.up")
                }
                .disabled(results.isEmpty)
                Button(filter.count == 0 ? "Filtrer" : "Filtrer (\(filter.count) actifs)",
                       systemImage: "line.3.horizontal.decrease.circle\(filter.count == 0 ? "" : ".fill")") { filtering = true }
                NewOperationMenu(editor: $editor)
            }
        }
        .sheet(isPresented: $filtering) { FilterView(filter: $filter) }
        .editor($editor)
        .confirmation($ask)
    }

    /// Operations deja triees, regroupees par mois.
    private func months(_ rows: [Transaction]) -> [(Day, [Transaction])] {
        var result: [(Day, [Transaction])] = []
        for t in rows {
            if result.last?.0 != t.date.startOfMonth {
                result.append((t.date.startOfMonth, []))
            }
            result[result.count - 1].1.append(t)
        }
        return result
    }

    private func row(_ t: Transaction, _ names: [Int: String]) -> some View {
        let category = t.type == .transfer
            ? "Virement \(t.amount < 0 ? "vers" : "depuis") \(t.transferAccountId.flatMap { names[$0] } ?? "")"
            : store.data.categoryPath(t.categoryId)
        let detail = [names[t.accountId] ?? "", category].filter { !$0.isEmpty }.joined(separator: " · ")
        return OperationRow(day: t.date, label: t.label, detail: detail, cents: t.amount) {
            if t.status != .completed {
                Badge(t.status.label, t.status == .cancelled ? Palette.muted : Palette.warning)
            }
            ForEach(t.tags.prefix(3), id: \.self) { Badge($0, Palette.accentText) }
        }
    }

    private func delete(_ t: Transaction) {
        ask = Confirmation(title: "Supprimer « \(t.label) » ?", message: t.type == .transfer
            ? "Les deux opérations de ce virement seront supprimées." : "Cette opération sera définitivement supprimée.",
            button: "Supprimer") { store.perform { $0.deleteTransaction(t.id) } }
    }
}

private struct FilterView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: TransactionFilter
    @State private var min = ""
    @State private var max = ""

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        AccountPicker(label: "Compte", selection: $filter.accountId, empty: "Tous")
                        CategoryPicker(selection: $filter.categoryId, income: nil, empty: "Toutes")
                        if !store.data.allTags.isEmpty {
                            Picker("Étiquette", selection: $filter.tag) {
                                Text("Toutes").tag(String?.none)
                                ForEach(store.data.allTags, id: \.self) { Text($0).tag(String?.some($0)) }
                            }
                        }
                        Picker("Période", selection: $filter.period) {
                            ForEach(Period.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker("Statut", selection: $filter.status) {
                            Text("Tous").tag(TransactionStatus?.none)
                            ForEach(TransactionStatus.allCases, id: \.self) { Text($0.label).tag(TransactionStatus?.some($0)) }
                        }
                    }
                    Section {
                        AmountRow(label: "Montant minimum", text: $min)
                        AmountRow(label: "Montant maximum", text: $max)
                    }
                    Section {
                        Button("Effacer les filtres", role: .destructive) {
                            let text = filter.text
                            filter = TransactionFilter()
                            filter.text = text
                            min = ""
                            max = ""
                        }
                        .disabled(filter.count == 0)
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Filtres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Terminé") { dismiss() } } }
        }
        .onAppear {
            min = filter.min.map(Money.editable) ?? ""
            max = filter.max.map(Money.editable) ?? ""
        }
        .onChange(of: min) { filter.min = Money.parse(min) }
        .onChange(of: max) { filter.max = Money.parse(max) }
    }
}
