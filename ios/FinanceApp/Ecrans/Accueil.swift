import FinanceCore
import SwiftUI
import UniformTypeIdentifiers

/// Ecran verrouille : choix du profil, mot de passe, recuperation, creation, import.
struct LockView: View {
    private enum Mode {
        case picker, create
        case unlock(ProfileRecord), recover(ProfileRecord)
    }

    @Environment(Store.self) private var store
    @State private var mode = Mode.picker
    @State private var importing = false
    @State private var fromGitHub = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("FinanceApp").font(.largeTitle.bold()).foregroundStyle(Palette.accentText)
                Card {
                    switch mode {
                    case .picker: picker
                    case .unlock(let p): UnlockForm(profile: p, recover: { mode = .recover(p) }).id(p.id)
                    case .recover(let p): RecoverForm(profile: p, back: { mode = .unlock(p) })
                    case .create: CreateForm(first: store.profiles.isEmpty)
                    }
                }
                VStack(spacing: 14) {
                    switch mode {
                    case .picker: Button("Ajouter un utilisateur") { mode = .create }
                    case .unlock: Button(store.profiles.count > 1 ? "Changer d'utilisateur" : "Ajouter un utilisateur") {
                        mode = store.profiles.count > 1 ? .picker : .create
                    }
                    case .create where !store.profiles.isEmpty: Button("Retour", action: reset)
                    default: EmptyView()
                    }
                    Button("Importer une sauvegarde…", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Récupérer depuis GitHub…", systemImage: "icloud.and.arrow.down") { fromGitHub = true }
                }
                if store.unreadable > 0 {
                    Label("\(store.unreadable) profil(s) de cet appareil sont illisibles : importez leur dernière sauvegarde.",
                          systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Palette.warning)
                }
                Hint("Vos données restent sur cet appareil, chiffrées avec votre mot de passe. Elles ne sont jamais envoyées sur Internet.")
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 460)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .onAppear(perform: reset)
        .errorAlert($error)
        .modifier(SheetDiagnostic(shown: $fromGitHub) { mode = .unlock(try store.add($0)) })
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
            do {
                mode = .unlock(try store.importBackup(result.get()))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func reset() {
        let list = store.profiles
        if let preferred = list.first(where: { $0.id == store.preferredProfileId }) {
            store.preferredProfileId = nil
            mode = .unlock(preferred)
        } else {
            mode = list.isEmpty ? .create : list.count == 1 ? .unlock(list[0]) : .picker
        }
    }

    @ViewBuilder private var picker: some View {
        Text("Qui utilise FinanceApp ?").font(.title2.bold())
        ForEach(store.profiles, id: \.id) { p in
            Button { mode = .unlock(p) } label: {
                Label(p.name, systemImage: "person.circle").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}

/// Champ de l'ecran verrouille.
private struct Field: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Palette.background, in: .rect(cornerRadius: 12))
            .autocorrectionDisabled()
    }
}

/// Bouton qui lance une operation de chiffrement (une fraction de seconde) et montre son erreur.
private struct SlowButton: View {
    let title: String
    let busyTitle: String
    var disabled = false
    @Binding var trigger: Int
    let action: () async throws -> Void

    @State private var busy = false
    @State private var error: String?

    var body: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.negative)
        }
        Button(busy ? busyTitle : title) { trigger += 1 }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy || disabled)
            .onChange(of: trigger) {
                guard !busy && !disabled else { return }
                busy = true
                error = nil
                Task {
                    do {
                        try await action()
                    } catch {
                        self.error = error.localizedDescription
                    }
                    busy = false
                }
            }
    }
}

private func checkSame(_ a: String, _ b: String) throws {
    if a != b {
        throw BusinessError("Les deux mots de passe ne sont pas identiques")
    }
}

private struct UnlockForm: View {
    @Environment(Store.self) private var store
    let profile: ProfileRecord
    let recover: () -> Void
    @State private var password = ""
    @State private var submit = 0
    @FocusState private var focused: Bool

    var body: some View {
        Text("Bonjour \(profile.name)").font(.title2.bold())
        Text("Saisissez votre mot de passe maître pour accéder à vos données.").foregroundStyle(Palette.muted)
        SecureField("Mot de passe maître", text: $password)
            .textContentType(.password)
            .submitLabel(.go)
            .focused($focused)
            .onSubmit { submit += 1 }
            .modifier(Field())
            .onAppear { focused = true }
        SlowButton(title: "Déverrouiller", busyTitle: "Ouverture…", disabled: password.isEmpty, trigger: $submit) {
            do {
                try await store.unlock(profile, password: password)
            } catch {
                password = ""
                focused = true
                throw error
            }
        }
        Button("Mot de passe oublié ?", action: recover)
    }
}

private struct RecoverForm: View {
    @Environment(Store.self) private var store
    let profile: ProfileRecord
    let back: () -> Void
    @State private var key = ""
    @State private var password = ""
    @State private var again = ""
    @State private var submit = 0

    var body: some View {
        Text("Clé de récupération").font(.title2.bold())
        Text("Saisissez la clé remise à la création du profil « \(profile.name) », puis choisissez un nouveau mot de passe.")
            .foregroundStyle(Palette.muted)
        TextField("XXXX-XXXX-XXXX-…", text: $key, axis: .vertical)
            .textInputAutocapitalization(.characters).monospaced().modifier(Field())
        SecureField("Nouveau mot de passe", text: $password).newMasterPassword().modifier(Field())
        SecureField("Confirmation", text: $again).newMasterPassword().modifier(Field())
        SlowButton(title: "Récupérer mon accès", busyTitle: "Vérification…", disabled: key.isEmpty || password.isEmpty,
                   trigger: $submit) {
            try checkSame(password, again)
            do {
                try await store.recover(profile, recoveryKey: key, newPassword: password)
            } catch is WrongSecretError {
                throw BusinessError("Clé de récupération incorrecte")
            }
        }
        Button("Retour", action: back)
    }
}

private struct CreateForm: View {
    private enum Focus { case name, password, again }

    @Environment(Store.self) private var store
    let first: Bool
    @State private var name = ""
    @State private var password = ""
    @State private var again = ""
    @State private var submit = 0
    @FocusState private var focus: Focus?

    var body: some View {
        Text(first ? "Bienvenue" : "Nouvel utilisateur").font(.title2.bold())
        Text("Choisissez un mot de passe maître : il chiffre vos données sur cet appareil et n'est enregistré nulle part.")
            .foregroundStyle(Palette.muted)
        TextField("Votre nom", text: $name).focused($focus, equals: .name).submitLabel(.next)
            .onSubmit { focus = .password }.modifier(Field())
        SecureField("Mot de passe maître", text: $password).newMasterPassword().focused($focus, equals: .password).submitLabel(.next)
            .onSubmit { focus = .again }.modifier(Field())
        SecureField("Confirmation", text: $again).newMasterPassword().focused($focus, equals: .again).submitLabel(.go)
            .onSubmit { submit += 1 }.modifier(Field())
        Hint("Au moins \(ProfileRecord.minPasswordLength) caractères. Une phrase facile à retenir est idéale.")
        SlowButton(title: "Créer le profil", busyTitle: "Création…", disabled: password.isEmpty, trigger: $submit) {
            try checkSame(password, again)
            try await store.create(name: name, password: password)
        }
    }
}

/// Cle de recuperation, a noter : montree une seule fois.
struct RecoveryKeyText: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.title3.monospaced().weight(.semibold))
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(Palette.background, in: .rect(cornerRadius: 12))
            .privacySensitive()
        Button("Copier la clé", systemImage: "doc.on.doc") {
            // Reste sur cet appareil et quitte le presse-papiers apres deux minutes.
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: key]],
                                          options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)])
        }
    }
}

struct RecoveryKeyView: View {
    @Environment(Store.self) private var store
    let key: String
    @State private var noted = false

    var body: some View {
        ScrollView {
            Card {
                Text("Votre clé de récupération").font(.title2.bold())
                Text("""
                    Si vous oubliez votre mot de passe, cette clé est **le seul moyen** de retrouver vos données. Notez-la sur papier \
                    ou dans un gestionnaire de mots de passe. Elle ne sera plus jamais affichée.
                    """)
                RecoveryKeyText(key: key)
                Toggle("J'ai noté ma clé en lieu sûr", isOn: $noted)
                Button("Continuer", action: store.recoveryKeyNoted).buttonStyle(PrimaryButtonStyle()).disabled(!noted)
            }
            .frame(maxWidth: 460)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .background(Palette.background)
    }
}

/// DIAGNOSTIC
private struct SheetDiagnostic: ViewModifier {
    @Binding var shown: Bool
    let choose: (ProfileRecord) throws -> Void

    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.environment["SANS_FEUILLE"] != nil {
            content
        } else {
            content.sheet(isPresented: $shown) { GitHubSheet(choose: choose) }
        }
    }
}
