import FinanceCore
import Foundation
import Security

/// Acces au depot GitHub : reglages ranges dans le trousseau (cet appareil seulement, jamais dans
/// une sauvegarde iCloud) et envoi des requetes.
enum GitHubAccess {
    /// Le trousseau survit a la suppression de l'application, pas ce temoin : un jeton laisse par une
    /// ancienne installation est efface au lieu d'etre repris.
    private static let flag = "github"

    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "com.skywace.financeapp.github",
        kSecAttrAccount: "depot",
    ]

    static func save(_ source: GitHubSource) throws {
        forget()
        var new = item
        new[kSecValueData] = try JSONEncoder().encode(source)
        new[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(new as CFDictionary, nil)
        guard status == errSecSuccess else { throw BusinessError("Le jeton n'a pas pu être rangé dans le trousseau (\(status))") }
        UserDefaults.standard.set(true, forKey: flag)
    }

    static func saved() -> GitHubSource? {
        guard UserDefaults.standard.bool(forKey: flag) else {
            forget()
            return nil
        }
        var query = item
        query[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(GitHubSource.self, from: data)
    }

    static func forget() {
        SecItemDelete(item as CFDictionary)
        UserDefaults.standard.removeObject(forKey: flag)
    }

    static let transport: GitHubSource.Transport = { request in
        #if DEBUG
        // Essais automatiques : un depot simule, sans reseau. Absent de l'application livree.
        if let file = ProcessInfo.processInfo.environment["DEPOT_SIMULE"] {
            let listing = request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json"
            return (Data((listing ? #"[{"name":"financeapp-iphone-essai.json","type":"file"}]"# : file).utf8), 200)
        }
        #endif
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError {
            throw BusinessError(e.code == .timedOut ? "GitHub n'a pas répondu à temps"
                : "Impossible de joindre GitHub : vérifiez la connexion à Internet")
        }
    }

    /// Le jeton ne suit jamais une redirection.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
