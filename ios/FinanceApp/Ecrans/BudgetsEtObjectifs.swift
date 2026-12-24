import FinanceCore
import SwiftUI

struct BudgetSummary: View {
    @Environment(Store.self) private var store
    let progress: BudgetProgress

    var body: some View {
        let p = progress
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.categoryName).fontWeight(.medium)
                Spacer()
                Badge(p.status.label, p.status.color)
            }
            ProgressLine(permille: p.permille, color: p.status.color)
            HStack {
                Text("\(store.money(p.spent)) / \(store.money(p.budget.limit))").foregroundStyle(Palette.muted)
                Spacer()
                Text(p.remaining < 0 ? "\(store.money(-p.remaining)) de dépassement" : "\(store.money(p.remaining)) restants")
                    .foregroundColor(p.remaining < 0 ? Palette.negative : nil)
            }
            .font(.footnote)
            .monospacedDigit()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct BudgetsView: View {
    @Environment(Store.self) private var store
    @State private var month = Day.today.startOfMonth
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let list = store.data.budgetProgress(month: month, today: store.today)
        let limit = list.reduce(0) { $0 + $1.budget.limit }, spent = list.reduce(0) { $0 + $1.spent }
        ThemedList {
            Section {
                HStack {
                    Button("Mois précédent", systemImage: "chevron.left") { month = month.plus(months: -1) }
                    Spacer()
                    Button(month.longMonth.capitalized(with: Locale(identifier: "fr_FR"))) { month = store.today.startOfMonth }
                        .font(.headline).accessibilityHint("Revient au mois en cours")
                    Spacer()
                    Button("Mois suivant", systemImage: "chevron.right") { month = month.plus(months: 1) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                if !list.isEmpty {
                    LabeledContent("Budgété") { MoneyText(cents: limit) }
                    LabeledContent("Dépensé") { MoneyText(cents: spent) }
                    LabeledContent("Reste") { MoneyText(cents: limit - spent, signed: limit < spent, tone: true) }
                }
            }
            Section {
                ForEach(list) { p in
                    Button { editor = .budget(p.budget) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            BudgetSummary(progress: p)
                            if p.planned > 0 {
                                Hint("\(store.money(p.planned)) encore prévus ce mois-ci : \(store.money(p.remaining - p.planned)) disponibles après.")
                            }
                            if p.budget.reserveInAvailable {
                                Hint("Reste réservé dans le disponible réel")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { delete(p) }
                    .swipeActions { delete(p) }
                }
            }
        }
        .overlay {
            if list.isEmpty {
                ContentUnavailableView("Aucun budget", systemImage: "chart.pie",
                                       description: Text("Fixez un plafond mensuel par catégorie (courses, carburant, loisirs…) avec le bouton +."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Nouveau budget", systemImage: "plus") { editor = .budget(nil) } }
        }
        .editor($editor)
        .confirmation($ask)
    }

    private func delete(_ p: BudgetProgress) -> some View {
        Button("Supprimer", systemImage: "trash") {
            ask = Confirmation(title: "Supprimer le budget « \(p.categoryName) » ?", message: "Les opérations ne sont pas touchées.",
                               button: "Supprimer") { store.perform { $0.deleteBudget(p.budget.id) } }
        }
        .tint(.red)
    }
}

struct GoalsView: View {
    @Environment(Store.self) private var store
    @State private var editor: Editor?
    @State private var ask: Confirmation?

    var body: some View {
        let goals = store.data.goalProgress(today: store.today)
        let archived = store.data.goals.filter(\.archived)
        ThemedList {
            ForEach(goals) { p in
                Section { goal(p) }
            }
            if !archived.isEmpty {
                Section("Archivés") {
                    ForEach(archived) { g in
                        LabeledContent(g.name) { MoneyText(cents: g.target) }
                            .contextMenu { actions(g) }
                            .swipeActions { actions(g) }
                    }
                }
            }
        }
        .overlay {
            if store.data.goals.isEmpty {
                ContentUnavailableView("Aucun objectif", systemImage: "target",
                                       description: Text("Fonds d'urgence, vacances, voiture… : fixez un montant et une échéance avec le bouton +."))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Nouvel objectif", systemImage: "plus") { editor = .goal(nil) } }
        }
        .editor($editor)
        .confirmation($ask)
    }

    @ViewBuilder private func goal(_ p: GoalProgress) -> some View {
        let g = p.goal
        Button { editor = .goal(g) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(g.name).font(.headline)
                    Spacer()
                    if p.reached {
                        Badge("Atteint", Palette.positive)
                    } else if p.overdue {
                        Badge("Échéance dépassée", Palette.warning)
                    }
                }
                ProgressLine(permille: p.permille, color: p.reached ? Palette.positive : Palette.accent)
                Text("\(store.money(p.saved)) / \(store.money(g.target))" + (p.reached ? "" : " · reste \(store.money(p.remaining))"))
                    .font(.subheadline).monospacedDigit()
                Hint(schedule(p))
                if let account = g.linkedAccountId {
                    Hint("Suit le solde de « \(store.data.accounts.first { $0.id == account }?.name ?? "?") »")
                }
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { actions(g) }
        .swipeActions { actions(g) }
        if g.linkedAccountId == nil {
            Button("Verser ou retirer…") { editor = .contribution(g) }
        }
    }

    private func schedule(_ p: GoalProgress) -> String {
        guard let date = p.goal.targetDate else { return "Sans échéance" }
        let needed = p.monthlyNeeded.map { " · \(store.money($0)) par mois nécessaires" } ?? ""
        return "Échéance : \(date.longMonth)" + needed
    }

    @ViewBuilder private func actions(_ g: SavingsGoal) -> some View {
        Button("Supprimer", systemImage: "trash") {
            ask = Confirmation(title: "Supprimer « \(g.name) » ?", message: "Cet objectif sera définitivement supprimé.",
                               button: "Supprimer") { store.perform { $0.deleteGoal(g.id) } }
        }
        .tint(.red)
        Button(g.archived ? "Réactiver" : "Archiver", systemImage: "archivebox") {
            store.perform { try $0.setGoalArchived(g.id, !g.archived) }
        }
    }
}
