import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FinanceCore

final class GitHubSourceTests: XCTestCase {
    private func source(_ repo: String = "SkyWace/finance-sauvegardes", _ folder: String = "", _ token: String = "github_pat_A1") throws
        -> GitHubSource { try GitHubSource(repository: repo, folder: folder, token: token) }

    func testReadsWhatWasTyped() throws {
        for typed in [" https://github.com/SkyWace/finance-sauvegardes/ ", "https://github.com/SkyWace/finance-sauvegardes.git",
                      "github.com/SkyWace/finance-sauvegardes"] {
            XCTAssertEqual(try source(typed).repository, "SkyWace/finance-sauvegardes")
        }
        XCTAssertEqual(try source().folder, "sauvegarde")
        let r = try source("a/b", "/mes sauvegardes/pc/", " github_pat_A1\n").request("/x.json", accept: "y")
        XCTAssertEqual(r.url?.absoluteString, "https://api.github.com/repos/a/b/contents/mes%20sauvegardes/pc/x.json")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer github_pat_A1")
        for repo in ["", "seul", "a/b/c", "a/..", "a/b?x", "../x", "a b/c", "a/é"] { assertRefused("Dépôt") { _ = try self.source(repo) } }
        assertRefused("dossier") { _ = try self.source("a/b", "x/../y") }
        for token in ["", "avec espace", "a\r\nHost:x"] { assertRefused("Jeton") { _ = try self.source("a/b", "", token) } }
    }

    func testDownloadsPhoneProfilesOnly() async throws {
        let (record, _, _) = try ProfileRecord.create(name: "Perso", password: "essai essai", data: FinanceData())
        let file = try record.backup()
        let listing = Data(#"""
            [{"name":"financeapp-20261228-101200-PC.db","type":"file"},{"name":"financeapp-20261228-101200-PC.db.key","type":"file"},
             {"name":"financeapp-iphone-abc.json","type":"file"},{"name":"financeapp-iphone-x.json","type":"dir"},{"name":"LISEZMOI.md","type":"file"}]
            """#.utf8)
        let found = try await source().profiles { r in
            switch r.url!.path {
            case "/repos/SkyWace/finance-sauvegardes/contents/sauvegarde": return (listing, 200)
            case "/repos/SkyWace/finance-sauvegardes/contents/sauvegarde/financeapp-iphone-abc.json":
                XCTAssertEqual(r.value(forHTTPHeaderField: "Accept"), "application/vnd.github.raw+json")
                return (file, 200)
            default: XCTFail("\(r.url!)"); return (Data(), 500)
            }
        }
        XCTAssertEqual(found.map(\.id), [record.id])

        for (status, body, message) in [(200, "[]", "Activer pour iPhone"), (200, "{}", "pas un dossier"), (401, "", "refusé"),
                                        (403, "", "Read-only"), (404, "", "introuvable"), (301, "", "changé de nom"), (502, "", "502")] {
            do {
                _ = try await source().profiles { _ in (Data(body.utf8), status) }
                XCTFail("\(status)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains(message), error.localizedDescription)
            }
        }
    }

    func testReplacesDataButKeepsThisDevice() throws {
        var (phone, key, _) = try ProfileRecord.create(name: "Perso", password: "essai essai", data: FinanceData())
        var desktop = phone
        var data = FinanceData()
        _ = try data.saveAccount(AccountDraft(name: "Courant", type: .checking, initialBalance: 100, openingDate: day("2026-01-01"),
                                              includeInAvailable: true))
        try desktop.update(data, with: key)
        desktop.updatedAt = "2026-12-28T10:12:33.123456789Z" // precision de Java
        XCTAssertEqual(desktop.updatedDate, ISO8601DateFormatter().date(from: "2026-12-28T10:12:33Z"))

        try phone.changePassword(current: "essai essai", new: "mot de passe iPhone")
        var here = FinanceData()
        here.settings.autoLockMinutes = 1
        try phone.update(here, with: key)
        let result = try phone.replaceData(with: desktop, key: key)
        XCTAssertEqual(result.accounts.map(\.name), ["Courant"])
        XCTAssertEqual(result.settings.autoLockMinutes, 1)
        XCTAssertEqual(phone.updatedAt, desktop.updatedAt)
        XCTAssertEqual(try phone.open(with: phone.unlock(password: "mot de passe iPhone")), result)

        let (other, _, _) = try ProfileRecord.create(name: "Autre", password: "essai essai", data: data)
        assertRefused("n'appartient pas") { _ = try phone.replaceData(with: other, key: key) }
        var graft = other
        graft.id = phone.id
        assertRefused("n'appartient pas") { _ = try phone.replaceData(with: graft, key: key) }
    }
}
