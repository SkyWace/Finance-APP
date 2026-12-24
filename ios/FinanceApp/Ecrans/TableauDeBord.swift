import FinanceCore
import SwiftUI

struct DashboardView: View {
    @Environment(Store.self) private var store
    @State private var editor: Editor?

    var body: some View {
        CardPage {
            if store.data.accounts.isEmpty {
                welcome
            } else {
                content
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                let hidden = store.data.settings.privacy
                Button(hidden ? "Afficher les montants" : "Masquer les montants", systemImage: hidden ? "eye.slash" : "eye") {
                    store.perform { $0.settings.privacy.toggle() }
                }
                NewOperationMenu(editor: $editor)
            }
        }
        .editor($editor)
    }

    private var welcome: some View {
        Card(title: "Bienvenue") {
            Text("""
                Commencez par créer votre compte courant : son solde actuel suffit. Ajoutez ensuite vos opérations récurrentes \
                (salaire, loyer, abonnements) pour connaître votre **disponible réel**.
                """)
            Button("Créer un compte") { editor = .account(nil) }.buttonStyle(PrimaryButtonStyle())
            Hint("Vous utilisez déjà FinanceApp sur ordinateur ou sur le web ? Paramètres → Importer une sauvegarde.")
        }
        .frame(maxWidth: 560)
    }

    @ViewBuilder private var content: some View {
        let data = store.data, today = store.today
        let d = data.dashboard(today: today)
        let forecast = data.forecast(today: today, historyDays: 30, days: 30)
        let names = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })

        NavigationLink(value: Page.available) {
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Disponible réel").foregroundStyle(Palette.muted)
                        MoneyText(cents: d.available).font(.largeTitle.bold()).minimumScaleFactor(0.6)
                            .foregroundStyle(d.available < 0 ? Palette.negative : Palette.accentText)
                        Text("jusqu'au \(d.horizon.end.long)").font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.muted)
                }
            }
        }
        .buttonStyle(.plain)

        Tiles {
            Tile(title: "Patrimoine financier", cents: d.netWorth)
            Tile(title: "Comptes courants", cents: d.current)
            Tile(title: "Épargne", cents: d.savings)
            Tile(title: "Revenus ce mois", cents: d.incomeThisMonth, signed: true, tone: true)
            Tile(title: "Dépenses ce mois", cents: d.expensesThisMonth, signed: true, tone: true)
            Tile(title: "Encore prévu ce mois", cents: d.upcomingOutThisMonth, signed: true, tone: true)
        }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
            Card(title: "Solde sur 30 jours") {
                BalanceChart(forecast: forecast)
                Hint("Point bas prévu : \(store.money(forecast.lowest.balance)) le \(forecast.lowest.date.long)")
                if let negative = forecast.firstNegative {
                    Label("Solde négatif prévu le \(negative.date.long)", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.bold()).foregroundStyle(Palette.negative)
                }
            }
            Card(title: "Prochaines opérations") {
                if d.next.isEmpty {
                    Hint("Aucune opération prévue dans les 30 jours.")
                }
                ForEach(d.next, id: \.self) { i in
                    OperationRow(day: i.date, label: i.label, detail: names[i.accountId] ?? "", cents: i.amount) {
                        if i.date < today {
                            Badge("en retard", Palette.warning)
                        }
                    }
                }
                NavigationLink("Tout voir", value: Page.upcoming)
            }
            let budgets = data.budgetProgress(month: today, today: today)
            if !budgets.isEmpty {
                Card(title: "Budgets du mois") {
                    ForEach(budgets.prefix(4)) { BudgetSummary(progress: $0) }
                    NavigationLink("Tous les budgets", value: Page.budgets)
                }
            }
            Card(title: "Dernières opérations") {
                if d.recent.isEmpty {
                    Hint("Aucune opération pour l'instant.")
                }
                ForEach(d.recent) { t in
                    Button { editor = .operation(t) } label: {
                        OperationRow(day: t.date, label: t.label, detail: names[t.accountId] ?? "", cents: t.amount)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
