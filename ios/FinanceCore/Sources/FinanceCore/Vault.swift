import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(CommonCrypto)
import CommonCrypto
#endif

/// Mot de passe ou cle de recuperation incorrect (ou fichier altere).
public struct WrongSecretError: LocalizedError {
    public var errorDescription: String? { "Mot de passe incorrect" }
}

/// Profil chiffre, tel qu'il est ecrit sur l'appareil et dans les sauvegardes : exactement le
/// schema du site (web/src/store/vault.ts).
///
/// - Donnees en AES-256-GCM avec une cle aleatoire (DEK), liees a l'identifiant du profil.
/// - DEK enveloppee deux fois : par le mot de passe maitre (PBKDF2-SHA-256, 600 000 iterations)
///   et par la cle de recuperation remise une seule fois.
/// - Seuls le nom et des parametres non secrets sont lisibles sans mot de passe.
public struct ProfileRecord: Codable, Sendable {
    public struct Sealed: Codable, Sendable {
        var iv: Data
        var data: Data // texte chiffre suivi de l'etiquette d'authentification, comme WebCrypto
    }

    public struct Wrapped: Codable, Sendable {
        var salt: Data
        var iterations: Int
        var key: Sealed
    }

    public var id: String
    public var name: String
    public var createdAt: String
    public var updatedAt: String
    var password: Wrapped
    var recovery: Wrapped
    var payload: Sealed

    public static let minPasswordLength = 10
    private static let passwordIterations = 600_000
    private static let recoveryIterations = 100_000 // cle de recuperation : 160 bits aleatoires

    // MARK: creation, ouverture

    /// Renvoie aussi la cle de recuperation, a montrer une seule fois.
    public static func create(name: String, password: String, data: FinanceData) throws
        -> (record: ProfileRecord, key: SymmetricKey, recoveryKey: String) {
        let name = try cleanName(name)
        try checkPassword(password)
        let key = SymmetricKey(size: .bits256)
        let recovery = newRecoveryKey()
        let id = UUID().uuidString.lowercased()
        let now = timestamp()
        let record = ProfileRecord(
            id: id, name: name, createdAt: now, updatedAt: now,
            password: try wrap(key, password, passwordIterations),
            recovery: try wrap(key, recovery, recoveryIterations),
            payload: try seal(JSONEncoder().encode(data), key, aad: Data(id.utf8)))
        return (record, key, recovery)
    }

    public func unlock(password secret: String) throws -> SymmetricKey {
        try Self.unwrap(password, secret)
    }

    /// Deverrouille avec la cle de recuperation et definit un nouveau mot de passe.
    public mutating func recover(recoveryKey: String, newPassword: String) throws -> SymmetricKey {
        try Self.checkPassword(newPassword)
        let key = try Self.unwrap(recovery, Self.normalize(recoveryKey))
        password = try Self.wrap(key, newPassword, Self.passwordIterations)
        return key
    }

    public mutating func changePassword(current: String, new: String) throws {
        try Self.checkPassword(new)
        password = try Self.wrap(try unlock(password: current), new, Self.passwordIterations)
    }

    /// Nouvelle cle de recuperation (l'ancienne ne fonctionne plus).
    public mutating func renewRecoveryKey(password: String) throws -> String {
        let fresh = Self.newRecoveryKey()
        recovery = try Self.wrap(try unlock(password: password), fresh, Self.recoveryIterations)
        return fresh
    }

    public func open(with key: SymmetricKey) throws -> FinanceData {
        do {
            return try JSONDecoder().decode(FinanceData.self, from: Self.unseal(payload, key, aad: Data(id.utf8)))
        } catch let e as BusinessError {
            throw e
        } catch { // la cle est la bonne : c'est le contenu qui ne l'est pas
            throw BusinessError("Les données de ce profil sont illisibles : importez votre dernière sauvegarde")
        }
    }

    public mutating func update(_ data: FinanceData, with key: SymmetricKey) throws {
        payload = try Self.seal(JSONEncoder().encode(data), key, aad: Data(id.utf8))
        updatedAt = Self.timestamp()
    }

    /// Remplace les donnees par celles d'une version plus recente du meme profil (deposee par
    /// l'ordinateur). Mot de passe, nom et reglages de cet appareil sont gardes.
    public mutating func replaceData(with newer: ProfileRecord, key: SymmetricKey) throws -> FinanceData {
        guard newer.id == id, var data = try? newer.open(with: key) else {
            throw BusinessError("Cette copie n'appartient pas au profil ouvert")
        }
        data.settings = try open(with: key).settings
        try update(data, with: key)
        updatedAt = newer.updatedAt // identique a celle de l'ordinateur tant que rien n'est modifie ici
        return data
    }

    // MARK: sauvegardes

    fileprivate struct Backup: Codable {
        var format: String
        var version: Int
        var exportedAt: String
        var profile: ProfileRecord
    }

    fileprivate static let backupFormat = "financeapp-web-backup"

    /// Illisible sans le mot de passe ou la cle de recuperation.
    public func backup() throws -> Data {
        try JSONEncoder().encode(Backup(format: Self.backupFormat, version: 1, exportedAt: Self.timestamp(), profile: self))
    }

    public static func checkPassword(_ password: String) throws {
        if password.count < minPasswordLength {
            throw BusinessError("Le mot de passe doit contenir au moins \(minPasswordLength) caractères")
        }
    }

    public mutating func rename(_ name: String) throws {
        self.name = try Self.cleanName(name)
    }

    private static func cleanName(_ name: String) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { throw BusinessError("Le nom est obligatoire") }
        if clean.count > 40 { throw BusinessError("Le nom est trop long (40 caractères au plus)") }
        return clean
    }

    public static func timestamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }

    /// Jour de la derniere modification, pour comparer une sauvegarde au profil present.
    public var updatedDay: Day? { Day(String(updatedAt.prefix(10))) }

    /// Date et heure de la derniere modification (fractions de seconde ignorees : leur precision varie).
    public var updatedDate: Date? { ISO8601DateFormatter().date(from: String(updatedAt.prefix(19)) + "Z") }

    // MARK: cryptographie (celle du systeme, aucun algorithme maison)

    private static func random(_ n: Int) -> Data {
        SymmetricKey(size: SymmetricKeySize(bitCount: n * 8)).withUnsafeBytes { Data($0) }
    }

    private static func seal(_ plain: Data, _ key: SymmetricKey, aad: Data) throws -> Sealed {
        let box = try AES.GCM.seal(plain, using: key, authenticating: aad)
        return Sealed(iv: Data(box.nonce), data: box.ciphertext + box.tag)
    }

    private static func unseal(_ sealed: Sealed, _ key: SymmetricKey, aad: Data) throws -> Data {
        guard sealed.data.count >= 16, let nonce = try? AES.GCM.Nonce(data: sealed.iv),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: sealed.data.dropLast(16),
                                              tag: sealed.data.suffix(16)),
              let plain = try? AES.GCM.open(box, using: key, authenticating: aad) else { throw WrongSecretError() }
        return plain
    }

    private static func wrap(_ key: SymmetricKey, _ secret: String, _ iterations: Int) throws -> Wrapped {
        let salt = random(16)
        let kek = try derive(secret, salt, iterations)
        return Wrapped(salt: salt, iterations: iterations,
                       key: try seal(key.withUnsafeBytes { Data($0) }, kek, aad: Data()))
    }

    private static func unwrap(_ w: Wrapped, _ secret: String) throws -> SymmetricKey {
        SymmetricKey(data: try unseal(w.key, derive(secret, w.salt, w.iterations), aad: Data()))
    }

    private static func derive(_ secret: String, _ salt: Data, _ iterations: Int) throws -> SymmetricKey {
        let password = Data(secret.precomposedStringWithCanonicalMapping.utf8)
        #if canImport(CommonCrypto)
        var out = [UInt8](repeating: 0, count: 32)
        let status = password.withUnsafeBytes { p in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.bindMemory(to: CChar.self).baseAddress, password.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
            }
        }
        guard status == kCCSuccess else { throw BusinessError("Erreur de chiffrement (\(status))") }
        return SymmetricKey(data: out)
        #else
        // Linux (tests) : PBKDF2 d'un seul bloc de 32 octets, sur le HMAC de la bibliotheque.
        let mac = HMAC<SHA256>(key: SymmetricKey(data: password))
        func prf(_ d: Data) -> Data {
            var h = mac
            h.update(data: d)
            return Data(h.finalize())
        }
        var u = prf(salt + Data([0, 0, 0, 1]))
        var out = [UInt8](u)
        for _ in 1..<iterations {
            u = prf(u)
            for (i, b) in u.enumerated() { out[i] ^= b }
        }
        return SymmetricKey(data: out)
        #endif
    }

    // MARK: cle de recuperation

    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") // sans I, O, 0, 1

    /// 32 caracteres en 8 groupes, ex. "K7QF-3MZP-…" (160 bits).
    static func newRecoveryKey() -> String {
        // 256 est un multiple de 32 : chaque caractere est equiprobable.
        group(String(random(32).map { alphabet[Int($0) % 32] }))
    }

    /// Accepte espaces, tirets et minuscules.
    static func normalize(_ text: String) -> String {
        group(String(text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }))
    }

    private static func group(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { String(s.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }
}

extension ProfileRecord {
    /// Sauvegarde de cette application, du site, ou export du desktop "pour la version web".
    public init(backup: Data) throws {
        guard let file = try? JSONDecoder().decode(Backup.self, from: backup), file.format == Self.backupFormat,
              file.version == 1 else {
            throw BusinessError("Ce fichier n'est pas une sauvegarde FinanceApp pour téléphone ou pour le web. Depuis "
                + "l'ordinateur : Paramètres → Sauvegardes → Exporter pour la version web…")
        }
        self = file.profile
        // L'identifiant nomme le fichier sur l'appareil : rien d'autre que des lettres, chiffres et tirets.
        guard !id.isEmpty, id.count <= 64, id.utf8.allSatisfy({
            $0 == 45 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }), [password, recovery].allSatisfy({ (1...10_000_000).contains($0.iterations) }) else {
            throw BusinessError("Ce fichier de sauvegarde est altéré")
        }
        name = String(name.prefix(40))
    }
}
