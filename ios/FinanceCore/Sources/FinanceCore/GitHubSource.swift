import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Depot GitHub prive ou l'application desktop depose, a chaque envoi, une copie lisible ici
/// (Parametres → Sauvegarde sur GitHub → « Activer pour iPhone / iPad… »). Lecture seule.
public struct GitHubSource: Codable, Sendable {
    /// Envoie la requete ; renvoie le corps et le code HTTP.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public static let defaultFolder = "sauvegarde"

    public let repository: String
    public let folder: String
    let token: String

    /// Accepte « proprietaire/depot » ou l'adresse du depot.
    public init(repository: String, folder: String, token: String) throws {
        var repo = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "www.", "github.com/"] where repo.lowercased().hasPrefix(prefix) {
            repo.removeFirst(prefix.count)
        }
        while repo.hasSuffix("/") { repo.removeLast() }
        if repo.hasSuffix(".git") { repo.removeLast(4) }
        guard Self.isPath(repo), repo.split(separator: "/").count == 2 else {
            throw BusinessError("Dépôt attendu : propriétaire/nom, par exemple SkyWace/finance-sauvegardes")
        }
        let folder = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
        guard folder.isEmpty || Self.isPath(folder, spaces: true) else { throw BusinessError("Nom de dossier invalide") }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.utf8.allSatisfy({ $0 == 95 || Self.isLetterOrDigit($0) }) else {
            throw BusinessError("Jeton d'accès invalide : copiez-le en entier depuis GitHub (github_pat_…)")
        }
        self.repository = repo
        self.folder = folder.isEmpty ? Self.defaultFolder : folder
        self.token = token
    }

    /// Autre depot ou dossier, meme jeton.
    public func moved(to repository: String, folder: String) throws -> GitHubSource {
        try GitHubSource(repository: repository, folder: folder, token: token)
    }

    /// Profils que l'ordinateur a deposes pour l'iPhone, toujours chiffres.
    public func profiles(_ send: Transport) async throws -> [ProfileRecord] {
        struct Entry: Decodable {
            var name: String
            var type: String
        }
        let (body, status) = try await send(request("", accept: "application/vnd.github+json"))
        if status == 404 { throw BusinessError("Dépôt ou dossier introuvable, ou le jeton n'y a pas accès") }
        try Self.check(status)
        guard let entries = try? JSONDecoder().decode([Entry].self, from: body) else {
            throw BusinessError("« \(folder) » n'est pas un dossier du dépôt")
        }
        let names = entries.filter { $0.type == "file" && Self.isPhoneFile($0.name) }.map(\.name)
        guard !names.isEmpty else {
            throw BusinessError("Aucune copie pour iPhone dans ce dépôt. Sur l'ordinateur (application à jour) : Paramètres → "
                + "Sauvegarde sur GitHub → « Activer pour iPhone / iPad… »")
        }
        var found: [ProfileRecord] = []
        for name in names {
            let (file, status) = try await send(request("/" + name, accept: "application/vnd.github.raw+json"))
            try Self.check(status)
            found.append(try ProfileRecord(backup: file))
        }
        return found.sorted { alphabetical($0.name, $1.name) }
    }

    func request(_ path: String, accept: String) -> URLRequest {
        // Depot, dossier et nom de fichier sont verifies : seul l'espace d'un dossier est a echapper.
        let folder = folder.replacingOccurrences(of: " ", with: "%20")
        var r = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/contents/\(folder)\(path)")!,
                           cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        r.setValue("FinanceApp-ios", forHTTPHeaderField: "User-Agent")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    private static func check(_ status: Int) throws {
        switch status {
        case 200..<300: return
        case 300..<400: throw BusinessError("Ce dépôt a changé de nom : saisissez le nouveau")
        case 401: throw BusinessError("Jeton d'accès refusé (expiré ou révoqué ?)")
        case 403: throw BusinessError("Accès refusé : le jeton doit avoir le droit « Contents : Read-only » sur ce dépôt")
        case 404: throw BusinessError("La copie vient d'être remplacée : réessayez")
        default: throw BusinessError("GitHub a répondu \(status) : réessayez plus tard")
        }
    }

    private static func isPhoneFile(_ name: String) -> Bool {
        name.hasPrefix("financeapp-iphone-") && name.hasSuffix(".json") && isPath(name) && !name.contains("/")
    }

    private static func isLetterOrDigit(_ c: UInt8) -> Bool {
        (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c)
    }

    /// Lettres, chiffres, « _ », « - », « . », espace si `spaces` ; ni segment vide, ni « . » ou « .. ».
    private static func isPath(_ s: String, spaces: Bool = false) -> Bool {
        s.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.utf8.allSatisfy {
                isLetterOrDigit($0) || [45, 46, 95].contains($0) || spaces && $0 == 32
            }
        }
    }
}
