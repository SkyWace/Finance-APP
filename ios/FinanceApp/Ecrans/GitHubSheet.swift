import FinanceCore
import SwiftUI

/// Recupere un profil depose par l'ordinateur dans un depot GitHub prive.
struct GitHubSheet: View {
    /// Appele avec le profil choisi ; une erreur garde la feuille ouverte.
    let choose: (ProfileRecord) throws -> Void

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var repository = ""
    @State private var folder = GitHubSource.defaultFolder
    @State private var token = ""
    @State private var saved: GitHubSource?
    @State private var found: [ProfileRecord] = []
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("propriétaire/dépôt", text: $repository).keyboardType(.URL)
                        TextField("Dossier", text: $folder)
                        SecureField(saved == nil ? "Jeton d'accès" : "Jeton enregistré (inchangé)", text: $token)
                            .textContentType(.oneTimeCode) // pas de proposition de mot de passe
                    } header: {
                        Text("Dépôt GitHub privé")
                    } footer: {
                        Text("""
                        Les mêmes que sur l'ordinateur. Pour cet appareil, créez de préférence un jeton limité à ce dépôt, avec \
                        l'autorisation « Contents : Read-only ». Il reste dans le trousseau de cet appareil.
                        """)
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Section {
                        Link("Créer un jeton sur GitHub", destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!)
                        Button(action: fetch) {
                            HStack {
                                Text("Récupérer")
                                if busy {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(busy || repository.isEmpty || (token.isEmpty && saved == nil))
                    }
                    if !found.isEmpty {
                        Section("Quel profil ?") {
                            ForEach(found, id: \.id) { p in
                                Button("\(p.name) — \(p.updatedDay?.long ?? "date inconnue")") { select(p) }
                            }
                        }
                    }
                    if saved != nil {
                        Section {
                            Button("Oublier ce dépôt et son jeton", role: .destructive) {
                                GitHubAccess.forget()
                                dismiss()
                            }
                        }
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Depuis GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CancelButton() } }
            .errorAlert($error)
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            saved = GitHubAccess.saved()
            if let saved {
                repository = saved.repository
                folder = saved.folder
            }
        }
    }

    private func fetch() {
        busy = true
        found = []
        Task {
            do {
                let source = try token.isEmpty && saved != nil ? saved!.moved(to: repository, folder: folder)
                    : GitHubSource(repository: repository, folder: folder, token: token)
                let profiles = try await store.fetch(from: source)
                saved = source
                if profiles.count == 1 {
                    select(profiles[0])
                } else {
                    found = profiles
                }
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }

    private func select(_ profile: ProfileRecord) {
        do {
            try choose(profile)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
