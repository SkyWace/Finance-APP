import FinanceCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case dashboard, transactions, upcoming, accounts, available, forecast, recurring, budgets, goals, categories, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: "Tableau de bord"
        case .accounts: "Comptes"
        case .transactions: "Transactions"
        case .upcoming: "À venir"
        case .available: "Disponible réel"
        case .forecast: "Prévisions"
        case .recurring: "Récurrences"
        case .budgets: "Budgets"
        case .goals: "Objectifs d'épargne"
        case .categories: "Catégories"
        case .settings: "Paramètres"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .accounts: "creditcard"
        case .transactions: "list.bullet"
        case .upcoming: "calendar"
        case .available: "eurosign.circle"
        case .forecast: "chart.line.uptrend.xyaxis"
        case .recurring: "repeat"
        case .budgets: "chart.pie"
        case .goals: "target"
        case .categories: "folder"
        case .settings: "gearshape"
        }
    }

    @MainActor @ViewBuilder var view: some View {
        Group {
            switch self {
            case .dashboard: DashboardView()
            case .accounts: AccountsView()
            case .transactions: TransactionsView()
            case .upcoming: UpcomingView()
            case .available: AvailableView()
            case .forecast: ForecastView()
            case .recurring: RecurringView()
            case .budgets: BudgetsView()
            case .goals: GoalsView()
            case .categories: CategoriesView()
            case .settings: SettingsView()
            }
        }
        .navigationTitle(title)
    }
}

/// iPhone (et iPad en fenetre etroite) : onglets. iPad : barre laterale.
struct MainView: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var width
    @State private var page: Page? = .dashboard

    var body: some View {
        Group {
            if width == .compact {
                PhoneTabs(page: $page)
            } else {
                Sidebar(page: $page)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = store.errorMessage {
                ErrorBanner(message: message) { store.errorMessage = nil }
            }
        }
        .animation(.default, value: store.errorMessage)
    }
}

private struct ErrorBanner: View {
    let message: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.negative)
            Spacer()
            Button("Fermer", systemImage: "xmark", action: close).labelStyle(.iconOnly)
        }
        .padding(14)
        .background(Palette.surface, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.negative.opacity(0.5)))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: 700)
    }
}

private struct Pile: View {
    let page: Page

    var body: some View {
        NavigationStack {
            page.view.navigationDestination(for: Page.self) { $0.view }
        }
    }
}

private struct PhoneTabs: View {
    @Binding var page: Page?
    private static let tabs: [(Page, String)] = [(.dashboard, "Accueil"), (.transactions, "Transactions"),
                                                 (.upcoming, "À venir"), (.accounts, "Comptes")]

    var body: some View {
        // Les autres pages vivent sous l'onglet « Plus » (nil).
        TabView(selection: Binding { Self.tabs.contains { $0.0 == page } ? page : nil } set: { page = $0 }) {
            ForEach(Self.tabs, id: \.0) { tab in
                Pile(page: tab.0).tabItem { Label(tab.1, systemImage: tab.0.icon) }.tag(Page?.some(tab.0))
            }
            MoreView(pages: Page.allCases.filter { p in !Self.tabs.contains { $0.0 == p } })
                .tabItem { Label("Plus", systemImage: "ellipsis") }.tag(Page?.none)
        }
    }
}

private struct MoreView: View {
    @Environment(Store.self) private var store
    let pages: [Page]

    var body: some View {
        NavigationStack {
            ThemedList {
                Section {
                    ForEach(pages) { p in
                        NavigationLink(value: p) { Label(p.title, systemImage: p.icon) }
                    }
                }
                Section {
                    Button("Verrouiller", systemImage: "lock", action: store.lock)
                } footer: {
                    Text("Profil : \(store.profileName)")
                }
            }
            .navigationTitle("Plus")
            .navigationDestination(for: Page.self) { $0.view }
        }
    }
}

private struct Sidebar: View {
    @Environment(Store.self) private var store
    @Binding var page: Page?

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { p in
                Label(p.title, systemImage: p.icon).tag(p)
            }
            .navigationTitle("FinanceApp")
            .safeAreaInset(edge: .bottom) {
                Button { store.lock() } label: {
                    Label("Verrouiller", systemImage: "lock").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding()
            }
        } detail: {
            let current = page ?? .dashboard
            Pile(page: current).id(current)
        }
        .navigationSplitViewStyle(.balanced)
    }
}

/// Bouton « + » : depense, revenu ou virement.
struct NewOperationMenu: View {
    @Environment(Store.self) private var store
    @Binding var editor: Editor?

    var body: some View {
        Menu("Nouvelle opération", systemImage: "plus") {
            Button("Dépense", systemImage: "minus") { editor = .newOperation(.expense) }
            Button("Revenu", systemImage: "plus") { editor = .newOperation(.income) }
            Button("Virement", systemImage: "arrow.left.arrow.right") { editor = .newOperation(.transfer) }
        }
        .disabled(!store.data.accounts.contains { !$0.archived })
    }
}
