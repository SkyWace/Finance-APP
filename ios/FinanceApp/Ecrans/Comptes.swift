import FinanceCore
import SwiftUI

struct AccountsView: View {
    @Environment(Store.self) private var store
    @State private var showArchived = false
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    private static let groups: [(String, [AccountGroup])] = [
        ("Comptes courants", [.current]), ("Épargne", [.savings]), ("Espèces et autres", [.cash, .other]),
    ]

    var body: some View {
        let accounts = store.data.accounts
        let balances = store.data.balances()
        func total(_ list: [Account]) -> Cents { list.filter { !$0.archived }.reduce(0) { $0 + (balances[$1.id] ?? 0) } }
        return ThemedList {
            ForEach(Self.groups, id: \.0) { title, groups in
                let members = accounts.filter { groups.contains($0.type.group) && (showArchived || !$0.archived) }
                if !members.isEmpty {
                    Section {
                        ForEach(members) { row($0, balances[$0.id] ?? 0) }
                    } header: {
                        HStack {
                            Text(title)
                            Spacer()
                            MoneyText(cents: total(members))
                        }
                    }
                }
            }
            if !accounts.isEmpty {
                Section {
                    LabeledContent { MoneyText(cents: total(accounts), tone: true).font(.headline) } label: { Text("Total").font(.headline) }
                    if accounts.contains(where: \.archived) {
                        Toggle("Afficher les comptes archivés", isOn: $showArchived)
                    }
                } footer: {
                    Text("Touchez un compte pour le modifier, ou gardez le doigt dessus pour l'archiver ou le supprimer.")
                }
            }
        }
        .overlay {
            if accounts.isEmpty {
                ContentUnavailableView {
                    Label("Aucun compte", systemImage: "creditcard")
                } description: {
                    Text("Créez votre premier compte pour commencer.")
                } actions: {
                    Button("Créer un compte") { editor = .account(nil) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Ajouter", systemImage: "plus") {
                    Button("Nouveau compte", systemImage: "creditcard") { editor = .account(nil) }
                    Button("Ajouter une épargne", systemImage: "banknote") { editor = .account(nil, savings: true) }
                }
            }
        }
        .editor($editor)
        .confirmation($ask)
    }

    private func row(_ a: Account, _ balance: Cents) -> some View {
        Button { editor = .account(a) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.name).fontWeight(.medium)
                    Text(a.type.label).font(.caption).foregroundStyle(Palette.muted)
                    HStack {
                        if a.includeInAvailable {
                            Badge("dans le disponible", Palette.accentText)
                        }
                        if a.archived {
                            Badge("archivé")
                        }
                    }
                }
                Spacer()
                MoneyText(cents: balance, tone: true).font(.headline).fixedSize()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { actions(a) }
        .swipeActions { actions(a) }
    }

    @ViewBuilder private func actions(_ a: Account) -> some View {
        Button("Supprimer", systemImage: "trash") {
            ask = Confirmation(title: "Supprimer « \(a.name) » ?",
                               message: "Définitif. Seul un compte sans aucune opération peut être supprimé.", button: "Supprimer") {
                store.perform { try $0.deleteAccount(a.id) }
            }
        }
        .tint(.red)
        Button(a.archived ? "Réactiver" : "Archiver", systemImage: "archivebox") {
            store.perform { try $0.setAccountArchived(a.id, !a.archived) }
        }
    }
}
