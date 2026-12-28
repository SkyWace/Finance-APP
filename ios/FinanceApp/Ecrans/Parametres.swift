import FinanceCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    private enum Sheet: Identifiable {
        case password, recovery, delete, csv, gitHub
        var id: Self { self }
    }

    @Environment(Store.self) private var store
    @AppStorage("theme") private var theme = Theme.system
    @State private var name = ""
    @State private var sheet: Sheet?
    @State private var importing = false
    @State private var imported: ProfileRecord?
    @State private var gitHubReady = GitHubAccess.saved() != nil
    @State private var updating = false
    @State private var update: ProfileRecord?
    @State private var confirmation: Confirmation?
    @State private var updateResult: String?
    @State private var error: String?

    var body: some View {
        ThemedList {
            Section("Utilisateur") {
                HStack {
                    TextField("Nom du profil", text: $name).onSubmit(rename)
                    if name != store.profileName {
                        Button("Renommer", action: rename).buttonStyle(.borderless)
                    }
                }
                Button("Changer le mot de passe…") { sheet = .password }
                Button("Nouvelle clé de récupération…") { sheet = .recovery }
            }
            Section("Affichage et sécurité") {
                Picker("Thème", selection: $theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Toggle("Masquer tous les montants", isOn: store.setting(\.privacy))
                Picker("Verrouillage automatique", selection: store.setting(\.autoLockMinutes)) {
                    ForEach([1, 2, 5, 10, 15, 30, 60], id: \.self) { Text("après \($0) min").tag($0) }
                    Text("jamais (déconseillé)").tag(0)
                }
                Picker("Échéance du disponible", selection: store.setting(\.defaultHorizon)) {
                    ForEach(HorizonType.allCases.filter { $0 != .customDate }, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section {
                ShareLink(item: BackupFile(name: "financeapp-sauvegarde-\(store.today.iso).json", make: { [store] in try store.backup() }),
                          preview: SharePreview("Sauvegarde FinanceApp")) {
                    Label("Enregistrer une sauvegarde chiffrée…", systemImage: "square.and.arrow.up")
                }
                Button("Importer une sauvegarde…", systemImage: "square.and.arrow.down") { importing = true }
            } header: {
                Text("Sauvegardes")
            } footer: {
                Text("""
                Enregistrez régulièrement une sauvegarde ailleurs (iCloud Drive, AirDrop…). Elle ne s'ouvre qu'avec votre mot de \
                passe ou votre clé de récupération. Pour la relire sur l'ordinateur : « Importer depuis la version web… ».
                """)
            }
            Section {
                if gitHubReady {
                    Button(action: checkUpdate) {
                        HStack {
                            Label("Mettre à jour depuis GitHub", systemImage: "arrow.clockwise.icloud")
                            if updating {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(updating)
                    if let updateResult {
                        Text(updateResult).foregroundStyle(Palette.muted)
                    }
                }
                Button(gitHubReady ? "Dépôt et jeton…" : "Récupérer depuis GitHub…", systemImage: "icloud.and.arrow.down") { sheet = .gitHub }
                if let imported {
                    Button("Ouvrir le profil « \(imported.name) » ajouté") {
                        store.preferredProfileId = imported.id
                        store.lock()
                    }
                }
            } header: {
                Text("Données de l'ordinateur")
            } footer: {
                Text("""
                Reprend la copie que l'application de l'ordinateur dépose dans votre dépôt GitHub privé. À activer là-bas : \
                Paramètres → Sauvegarde sur GitHub → « Activer pour iPhone / iPad… ». Ce que vous saisissez ici n'est pas renvoyé \
                à l'ordinateur.
                """)
            }
            Section {
                Button("Importer un relevé CSV…", systemImage: "tablecells") { sheet = .csv }.disabled(store.data.accounts.isEmpty)
            } header: {
                Text("Relevé bancaire")
            } footer: {
                Text("Un aperçu est montré avant l'import ; les lignes déjà présentes sont ignorées.")
            }
            Section {
                Button("Supprimer ce profil…", role: .destructive) { sheet = .delete }
            } footer: {
                Text("FinanceApp \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · vos données ne "
                    + "sont jamais envoyées sur Internet. Aucune publicité, aucun suivi.")
            }
        }
        .onAppear { name = store.profileName }
        .errorAlert($error)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
            do {
                imported = try store.importBackup(result.get())
            } catch {
                self.error = error.localizedDescription
            }
        }
        .confirmation($confirmation)
        .sheet(item: $sheet, onDismiss: sheetClosed) {
            switch $0 {
            case .gitHub: GitHubSheet { found in
                if found.id == store.openedProfile?.id {
                    update = found
                } else {
                    imported = try store.add(found)
                }
            }
            case .password: PasswordSheet()
            case .recovery: RecoverySheet()
            case .delete: DeleteSheet()
            case .csv: CSVImportSheet()
            }
        }
    }

    private func sheetClosed() {
        gitHubReady = GitHubAccess.saved() != nil
        if let update { // une question ne peut s'afficher qu'une fois la feuille refermee
            self.update = nil
            propose(update)
        }
    }

    private func checkUpdate() {
        updating = true
        updateResult = nil
        Task {
            do {
                propose(try await store.fetchUpdate())
            } catch {
                self.error = error.localizedDescription
            }
            updating = false
        }
    }

    private func propose(_ newer: ProfileRecord) {
        guard let current = store.openedProfile else { return }
        if newer.updatedAt == current.updatedAt {
            updateResult = "Déjà à jour (\(moment(newer)))"
            return
        }
        confirmation = Confirmation(
            title: "Reprendre les données de l'ordinateur ?",
            message: "Copie de l'ordinateur : \(moment(newer)).\nDernière modification ici : \(moment(current)).\n\n"
                + "Tout ce que vous avez saisi sur cet appareil et qui n'est pas dans la copie sera perdu.",
            button: "Remplacer") {
            do {
                try store.replaceData(with: newer)
                updateResult = "Mis à jour (\(moment(newer)))"
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func moment(_ profile: ProfileRecord) -> String {
        profile.updatedDate?.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr_FR"))) ?? "date inconnue"
    }

    private func rename() {
        do {
            try store.rename(name)
            name = store.profileName
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Feuille dont l'action demande une derivation de cle.
private struct SecretSheet<Fields: View>: View {
    let title: String
    let action: String
    var role: ButtonRole?
    let run: () async throws -> Void
    @ViewBuilder let fields: Fields

    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    fields
                    Section {
                        Button(role: role) {
                            busy = true
                            Task {
                                do {
                                    try await run()
                                } catch {
                                    self.error = error.localizedDescription
                                }
                                busy = false
                            }
                        } label: {
                            HStack {
                                Text(action)
                                if busy {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(busy)
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .errorAlert($error)
        }
        .interactiveDismissDisabled(busy)
    }
}

private struct PasswordSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var next = ""
    @State private var again = ""

    var body: some View {
        SecretSheet(title: "Mot de passe", action: "Changer le mot de passe") {
            if next != again {
                throw BusinessError("Les deux nouveaux mots de passe ne sont pas identiques")
            }
            try await store.changePassword(current: current, new: next)
            dismiss()
        } fields: {
            Section {
                SecureField("Mot de passe actuel", text: $current).textContentType(.password)
                SecureField("Nouveau mot de passe", text: $next).newMasterPassword()
                SecureField("Confirmation", text: $again).newMasterPassword()
            } footer: {
                Text("Au moins \(ProfileRecord.minPasswordLength) caractères. Votre clé de récupération reste valable.")
            }
        }
    }
}

private struct RecoverySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var key: String?

    var body: some View {
        if let key {
            NavigationStack {
                CardPage {
                    Card(title: "Votre nouvelle clé") {
                        Text("L'ancienne ne fonctionne plus. Notez celle-ci en lieu sûr : elle ne sera plus jamais affichée.")
                        RecoveryKeyText(key: key)
                        Button("Je l'ai notée") { dismiss() }.buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            .interactiveDismissDisabled()
        } else {
            SecretSheet(title: "Clé de récupération", action: "Générer une nouvelle clé") {
                key = try await store.renewRecoveryKey(password: password)
            } fields: {
                SecureField("Mot de passe maître", text: $password).textContentType(.password)
            }
        }
    }
}

private struct DeleteSheet: View {
    @Environment(Store.self) private var store
    @State private var password = ""

    var body: some View {
        SecretSheet(title: "Supprimer le profil", action: "Supprimer définitivement", role: .destructive) {
            try await store.deleteProfile(password: password)
        } fields: {
            Section {
                SecureField("Mot de passe maître", text: $password).textContentType(.password)
            } footer: {
                Text("Toutes les données de « \(store.profileName) » seront effacées de cet appareil. Les sauvegardes enregistrées "
                    + "ailleurs ne sont pas touchées.")
            }
        }
    }
}

private struct CSVImportSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var accountId: Int?
    @State private var parsed: CSV.ParseResult?
    @State private var picking = false
    @State private var error: String?

    var body: some View {
        let data = store.data
        let fresh = accountId.flatMap { id in parsed?.rows.filter { !CSV.isDuplicate(data, accountId: id, $0) } } ?? []
        NavigationStack {
            Form {
                Group {
                    Section {
                        AccountPicker(label: "Compte", selection: $accountId)
                        Button(parsed == nil ? "Choisir le fichier…" : "Choisir un autre fichier…") { picking = true }
                    } footer: {
                        Text("Colonnes attendues : Date ; Libellé ; Montant (ou Débit ; Crédit). Les montants négatifs sont des dépenses.")
                    }
                    if let parsed {
                        Section {
                            LabeledContent("Nouvelles", value: "\(fresh.count)")
                            LabeledContent("Déjà présentes, ignorées", value: "\(parsed.rows.count - fresh.count)")
                            LabeledContent("Lignes illisibles, ignorées", value: "\(parsed.rejected.count)")
                        } footer: {
                            Text(parsed.rejected.prefix(10).map { "Ligne \($0.line) : \($0.reason)" }.joined(separator: "\n"))
                        }
                        Section("Aperçu") {
                            ForEach(Array(fresh.prefix(100).enumerated()), id: \.offset) { _, r in
                                OperationRow(day: r.date, label: r.label, detail: "", cents: r.amount)
                            }
                        }
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Importer un relevé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CancelButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Importer (\(fresh.count))") { save(fresh) }.disabled(fresh.isEmpty)
                }
            }
            .errorAlert($error)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .data]) { result in
                do {
                    parsed = CSV.parse(CSV.decode(try result.get().readImported()))
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
        .onAppear { accountId = accountId ?? data.accounts.first { !$0.archived }?.id }
    }

    private func save(_ rows: [CSV.Row]) {
        do {
            try store.change { d in
                for r in rows {
                    try d.saveTransaction(TransactionDraft(accountId: accountId, date: r.date, label: r.label, amount: abs(r.amount),
                                                           type: r.amount < 0 ? .expense : .income))
                }
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
