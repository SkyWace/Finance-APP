import FinanceCore
import SwiftUI

// Ces noms existent aussi dans les bibliotheques d'Apple : ici, ce sont toujours les notres.
typealias Transaction = FinanceCore.Transaction
typealias Category = FinanceCore.Category

@main
struct FinanceApp: App {
    @State private var store = Store()
    @AppStorage("theme") private var theme = Theme.system

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .preferredColorScheme(theme.scheme)
                .tint(Palette.accent)
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let key = store.newRecoveryKey {
                RecoveryKeyView(key: key)
            } else if store.isOpen {
                MainView()
            } else {
                LockView()
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .background(WindowGuard { store.touch() })
        .onChange(of: phase) {
            if phase == .active {
                store.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            store.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { _ in store.touch() }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { _ in store.touch() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                store.lockIfIdle()
            }
        }
    }
}
