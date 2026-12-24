import FinanceCore
import SwiftUI

struct CategoriesView: View {
    @Environment(Store.self) private var store
    @State private var showArchived = false
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let all = store.data.categories.filter { showArchived || !$0.archived }
        ThemedList {
            Section {
                Toggle("Afficher les catégories archivées", isOn: $showArchived)
            } footer: {
                Text("Touchez une catégorie pour la modifier, ou gardez le doigt dessus pour l'archiver ou la supprimer. Une catégorie "
                    + "utilisée ne peut qu'être archivée : l'historique est conservé.")
            }
            ForEach(all.filter { $0.parentId == nil }) { parent in
                Section {
                    row(parent)
                    ForEach(all.filter { $0.parentId == parent.id }) { row($0).padding(.leading, 20) }
                    Button("Ajouter une sous-catégorie", systemImage: "plus") { editor = .category(nil, parentId: parent.id) }
                        .font(.subheadline)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nouvelle catégorie", systemImage: "plus") { editor = .category(nil, parentId: nil) }
            }
        }
        .editor($editor)
        .confirmation($ask)
    }

    private func row(_ c: Category) -> some View {
        let used = store.data.categoryUsage(c.id)
        return Button { editor = .category(c, parentId: c.parentId) } label: {
            HStack {
                Text(c.name).fontWeight(c.parentId == nil ? .semibold : .regular)
                if c.archived {
                    Badge("archivée")
                }
                Spacer()
                Text(used == 0 ? c.kind.label : "\(used) utilisation(s)").font(.caption).foregroundStyle(Palette.muted)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { actions(c, used) }
        .swipeActions { actions(c, used) }
    }

    @ViewBuilder private func actions(_ c: Category, _ used: Int) -> some View {
        if used == 0 {
            Button("Supprimer", systemImage: "trash") {
                ask = Confirmation(title: "Supprimer « \(c.name) » ?", message: "Cette catégorie sera définitivement supprimée.",
                                   button: "Supprimer") { store.perform { try $0.deleteCategory(c.id) } }
            }
            .tint(.red)
        }
        Button(c.archived ? "Réactiver" : "Archiver", systemImage: "archivebox") {
            store.perform { try $0.setCategoryArchived(c.id, !c.archived) }
        }
    }
}
