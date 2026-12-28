import CryptoKit
import FinanceCore
import SwiftUI

/// Profils enregistres sur l'appareil et profil ouvert. Les donnees dechiffrees et la cle ne
/// vivent qu'en memoire, et disparaissent au verrouillage.
@MainActor @Observable
final class Store {
    private struct Opened {
        var record: ProfileRecord
        var key: SymmetricKey
        var data: FinanceData
    }

    private(set) var profiles: [ProfileRecord] = []
    /// Fichiers presents mais illisibles : signales plutot que passes sous silence.
    private(set) var unreadable = 0
    private var opened: Opened?
    /// Montree une seule fois, juste apres la creation d'un profil.
    private(set) var newRecoveryKey: String?
    private(set) var today = Day.today
    /// Erreur d'une action sans formulaire (archiver, supprimer…).
    var errorMessage: String?
    /// Profil a proposer a l'ecran d'accueil (ex. juste importe depuis les parametres).
    var preferredProfileId: String?

    @ObservationIgnored private var lastActivity = ContinuousClock.now

    init() {
        loadProfiles()
        Exports.clear()
    }

    var isOpen: Bool { opened != nil }
    var profileName: String { opened?.record.name ?? "" }
    /// Vide quand l'application est verrouillee.
    var data: FinanceData { opened?.data ?? Self.empty }
    private static let empty = FinanceData()

    // MARK: ouverture

    // La derivation de cle est lente par conception (600 000 iterations) : hors du fil principal.

    func create(name: String, password: String) async throws {
        let new = try await Task.detached(priority: .userInitiated) {
            let data = FinanceData()
            let (record, key, recovery) = try ProfileRecord.create(name: name, password: password, data: data)
            return (Opened(record: record, key: key, data: data), recovery)
        }.value
        try write(new.0.record)
        newRecoveryKey = new.1
        enter(new.0)
    }

    func recoveryKeyNoted() {
        newRecoveryKey = nil
    }

    func unlock(_ profile: ProfileRecord, password: String) async throws {
        enter(try await Task.detached(priority: .userInitiated) {
            let key = try profile.unlock(password: password)
            return Opened(record: profile, key: key, data: try profile.open(with: key))
        }.value)
    }

    func recover(_ profile: ProfileRecord, recoveryKey: String, newPassword: String) async throws {
        let recovered = try await Task.detached(priority: .userInitiated) {
            var record = profile
            let key = try record.recover(recoveryKey: recoveryKey, newPassword: newPassword)
            return Opened(record: record, key: key, data: try record.open(with: key))
        }.value
        try write(recovered.record)
        enter(recovered)
    }

    private func enter(_ value: Opened) {
        lastActivity = .now
        today = .today
        errorMessage = nil
        opened = value
    }

    func lock() {
        opened = nil
        newRecoveryKey = nil
        errorMessage = nil
        Exports.clear()
        loadProfiles()
    }

    // MARK: verrouillage automatique

    /// Le delai est verifie AVANT de compter le geste : apres une longue absence, le premier
    /// toucher verrouille au lieu de relancer le compte a rebours.
    func touch() {
        lockIfIdle()
        lastActivity = .now
    }

    func lockIfIdle() {
        let minutes = data.settings.autoLockMinutes
        // ContinuousClock avance aussi quand l'appareil dort.
        if isOpen && minutes > 0 && lastActivity.duration(to: .now) >= .seconds(minutes * 60) {
            lock()
        }
    }

    /// Retour au premier plan ou changement de jour.
    func refresh() {
        lockIfIdle()
        if today != .today {
            today = .today
        }
    }

    // MARK: modifications

    /// Applique une modification sur une copie, l'enregistre chiffree, puis l'affiche : une erreur
    /// (saisie refusee, disque plein…) laisse les donnees intactes.
    func change(_ edit: (inout FinanceData) throws -> Void) throws {
        guard var next = opened else { throw BusinessError("L'application est verrouillée") }
        try edit(&next.data)
        try next.record.update(next.data, with: next.key)
        try write(next.record)
        opened = next
        lastActivity = .now
    }

    /// Pour un bouton : l'erreur eventuelle s'affiche en bas de l'ecran.
    func perform(_ edit: (inout FinanceData) throws -> Void) {
        do {
            try change(edit)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setting<T>(_ path: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding { self.data.settings[keyPath: path] } set: { value in
            self.perform { $0.settings[keyPath: path] = value }
        }
    }

    /// Montant affiche, masque en mode confidentialite.
    func money(_ cents: Cents, signed: Bool = false) -> String {
        data.settings.privacy ? "•••• €" : signed ? Money.formatSigned(cents) : Money.format(cents)
    }

    // MARK: profil

    /// Applique au profil ouvert une operation lente sur son mot de passe ou sa cle.
    private func rekey<T: Sendable>(_ edit: @escaping @Sendable (inout ProfileRecord) throws -> T) async throws -> T {
        guard let before = opened?.record else { throw BusinessError("L'application est verrouillée") }
        let (record, result) = try await Task.detached(priority: .userInitiated) {
            var record = before
            let result = try edit(&record)
            return (record, result)
        }.value
        guard var next = opened, next.record.id == record.id else { throw BusinessError("L'application a été verrouillée") }
        next.record = record
        try next.record.update(next.data, with: next.key)
        try write(next.record)
        opened = next
        return result
    }

    func changePassword(current: String, new: String) async throws {
        try await rekey { try $0.changePassword(current: current, new: new) }
    }

    func renewRecoveryKey(password: String) async throws -> String {
        try await rekey { try $0.renewRecoveryKey(password: password) }
    }

    func rename(_ name: String) throws {
        guard var next = opened else { return }
        try next.record.rename(name)
        try write(next.record)
        opened = next
    }

    func deleteProfile(password: String) async throws {
        guard let record = opened?.record else { return }
        _ = try await Task.detached(priority: .userInitiated) { try record.unlock(password: password) }.value
        try FileManager.default.removeItem(at: Self.file(record.id))
        lock()
    }

    func backup() throws -> Data {
        guard let record = opened?.record else { throw BusinessError("L'application est verrouillée") }
        return try record.backup()
    }

    /// Ajoute le profil d'une sauvegarde ; un profil deja present n'est jamais remplace.
    @discardableResult
    func importBackup(_ url: URL) throws -> ProfileRecord {
        try add(ProfileRecord(backup: url.readImported()))
    }

    @discardableResult
    func add(_ record: ProfileRecord) throws -> ProfileRecord {
        loadProfiles()
        if let existing = profiles.first(where: { $0.id == record.id }) {
            let days = [existing, record].map { $0.updatedDay?.long ?? "date inconnue" }
            throw BusinessError("Le profil « \(existing.name) » est déjà sur cet appareil (modifié le \(days[0]) ; sauvegarde "
                + "du \(days[1])). Pour reprendre les données de l'ordinateur : ouvrez-le, puis Paramètres → "
                + "« Mettre à jour depuis GitHub ». Pour le remplacer par un fichier, supprimez-le d'abord.")
        }
        try write(record)
        loadProfiles()
        return record
    }

    // MARK: copie deposee sur GitHub par l'ordinateur

    /// Profils disponibles dans le depot ; l'acces est retenu s'il fonctionne.
    func fetch(from source: GitHubSource) async throws -> [ProfileRecord] {
        let found = try await source.profiles(GitHubAccess.transport)
        try GitHubAccess.save(source)
        return found
    }

    /// Version du profil ouvert presente dans le depot.
    func fetchUpdate() async throws -> ProfileRecord {
        guard let source = GitHubAccess.saved() else { throw BusinessError("Dépôt GitHub non renseigné") }
        guard let found = try await source.profiles(GitHubAccess.transport).first(where: { $0.id == opened?.record.id }) else {
            throw BusinessError("La copie de ce profil n'est pas dans le dépôt. Si vous avez redéfini le mot de passe iPhone sur "
                + "l'ordinateur, passez par « Dépôt et jeton… » pour récupérer le nouveau profil.")
        }
        return found
    }

    var openedProfile: ProfileRecord? { opened?.record }

    /// Remplace les donnees du profil ouvert par celles de l'ordinateur.
    func replaceData(with newer: ProfileRecord) throws {
        guard var next = opened else { throw BusinessError("L'application est verrouillée") }
        next.data = try next.record.replaceData(with: newer, key: next.key)
        try write(next.record)
        opened = next
        lastActivity = .now
    }

    // MARK: fichiers

    /// Dossier prive de l'application, inclus dans la sauvegarde de l'appareil (iCloud ou ordinateur).
    private static let folder = URL.applicationSupportDirectory.appending(path: "Profils")

    private static func file(_ id: String) -> URL {
        folder.appending(path: "\(id).json")
    }

    private func write(_ record: ProfileRecord) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        // En plus de notre chiffrement, iOS rend le fichier illisible quand l'appareil est verrouille.
        try JSONEncoder().encode(record).write(to: Self.file(record.id), options: [.atomic, .completeFileProtection])
    }

    private func loadProfiles() {
        let files = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        profiles = files.compactMap { try? JSONDecoder().decode(ProfileRecord.self, from: Data(contentsOf: $0)) }
            .sorted { alphabetical($0.name, $1.name) }
        unreadable = files.count - profiles.count
    }
}

extension URL {
    /// Lit un fichier choisi dans Fichiers (acces accorde le temps de la lecture).
    func readImported() throws -> Data {
        let scoped = startAccessingSecurityScopedResource()
        defer { if scoped { stopAccessingSecurityScopedResource() } }
        if let size = try resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 50_000_000 {
            throw BusinessError("Fichier trop volumineux")
        }
        return try Data(contentsOf: self)
    }
}
