import XCTest
@testable import FinanceCore

/// Fichiers de reference partages avec le site et l'application desktop.
private func fixture(_ path: String) throws -> Data {
    try Data(contentsOf: webSources.appendingPathComponent(path))
}

private let webSources = URL(fileURLWithPath: #filePath).deletingLastPathComponent() // FinanceCoreTests
    .appendingPathComponent("../../../../web/src").standardizedFileURL

final class CompatibilityTests: XCTestCase {
    /// Resultats calcules par l'application desktop : memes montants au centime.
    func testSameResultsAsDesktop() throws {
        struct Fixture: Decodable {
            struct Line: Decodable, Equatable { var label: String; var amount: Int }
            struct H: Decodable {
                var type: HorizonType; var custom: Day?; var horizonEnd: Day; var available: Int
                var availableBeforeReservations: Int; var reservations: [Line]
            }
            struct B: Decodable, Equatable {
                var month: Day; var category: String; var spent, planned, remaining, permille: Int; var status: String
            }
            struct G: Decodable, Equatable {
                var name: String; var saved, remaining, permille: Int; var monthsLeft, monthlyNeeded: Int?
                var reached, overdue: Bool
            }
            struct Expected: Decodable { var today: Day; var horizons: [H]; var budgets: [B]; var goals: [G] }
            var data: FinanceData
            var expected: Expected
        }
        let f = try JSONDecoder().decode(Fixture.self, from: fixture("domain/fixtures/desktop-parity.json"))
        let today = f.expected.today
        XCTAssertFalse(f.expected.horizons.isEmpty)
        for h in f.expected.horizons {
            let (horizon, result) = f.data.available(h.type, today: today, custom: h.custom)
            XCTAssertEqual(horizon.end, h.horizonEnd)
            XCTAssertEqual(result.available, h.available, "\(h.type)")
            XCTAssertEqual(result.availableBeforeReservations, h.availableBeforeReservations)
            let lines = result.sections.first { $0.kind == .reservations }?.lines ?? []
            XCTAssertEqual(lines.map { Fixture.Line(label: $0.label, amount: $0.amount) }, h.reservations)
        }
        var months: [Day] = []
        for b in f.expected.budgets where !months.contains(b.month) { months.append(b.month) }
        XCTAssertEqual(months.flatMap { m in
            f.data.budgetProgress(month: m, today: today).map {
                Fixture.B(month: m, category: $0.categoryName, spent: $0.spent, planned: $0.planned,
                          remaining: $0.remaining, permille: $0.permille, status: $0.status.rawValue)
            }
        }, f.expected.budgets)
        XCTAssertEqual(f.data.goalProgress(today: today).map {
            Fixture.G(name: $0.goal.name, saved: $0.saved, remaining: $0.remaining, permille: $0.permille,
                      monthsLeft: $0.monthsLeft, monthlyNeeded: $0.monthlyNeeded, reached: $0.reached, overdue: $0.overdue)
        }, f.expected.goals)
    }

    /// Fichier chiffre par l'application desktop (cryptographie Java).
    func testOpensDesktopExport() throws {
        var record = try ProfileRecord(backup: fixture("store/fixtures/desktop-export.json"))
        XCTAssertEqual(record.name, "Profil principal")
        let data = try record.open(with: record.unlock(password: "Épargne sûre 2026 €"))
        let b = data.balances()
        XCTAssertEqual(data.accounts.map { "\($0.name) \(b[$0.id]!)" }.sorted(), ["Compte courant 78000", "Livret A 530000"])
        XCTAssertEqual(data.transactions.first { $0.label == "Courses \"Bio\"" }?.tags, ["vacances"])
        XCTAssertThrowsError(try record.unlock(password: "mauvais mot de passe")) { XCTAssertTrue($0 is WrongSecretError) }
        let key = try record.recover(recoveryKey: "84rw bfhu-gbmz-amr5-cnyr-cs6t-f8la-pxgt", newPassword: "nouveau mot de passe")
        XCTAssertEqual(try record.open(with: key).accounts.count, 2)
        XCTAssertEqual(try record.open(with: record.unlock(password: "nouveau mot de passe")).accounts.count, 2)
    }

    /// Sauvegarde produite par le site (WebCrypto).
    func testOpensWebBackup() throws {
        struct Expected: Decodable { var today: Day; var balances: [String: Int]; var endOfMonth: Int; var custom: Int }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("store/fixtures/web-backup-for-desktop.json")) as? [String: Any])
        let e = try JSONDecoder().decode(Expected.self, from: JSONSerialization.data(withJSONObject: json["expected"]!))
        let record = try ProfileRecord(backup: JSONSerialization.data(withJSONObject: json["backup"]!))
        let d = try record.open(with: record.unlock(password: json["password"] as! String))
        let b = d.balances()
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: d.accounts.map { ($0.name, b[$0.id]!) }), e.balances)
        XCTAssertEqual(d.available(.endOfMonth, today: e.today).result.available, e.endOfMonth)
        XCTAssertEqual(d.available(.customDate, today: e.today, custom: day("2026-11-20")).result.available, e.custom)
    }

    /// Le JSON reecrit est identique : aucun champ perdu ni renomme, `null` conserves.
    func testRoundTripKeepsEveryField() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("domain/fixtures/desktop-parity.json")) as? [String: Any])
        let original = try XCTUnwrap(json["data"] as? NSDictionary)
        let decoded = try JSONDecoder().decode(FinanceData.self, from: JSONSerialization.data(withJSONObject: original))
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? NSDictionary
        XCTAssertEqual(again, original)
    }

    func testVaultRoundTrip() throws {
        var (record, key, recovery) = try ProfileRecord.create(name: "A", password: "essai essai", data: FinanceData())
        XCTAssertEqual(recovery.count, 39)
        var data = FinanceData()
        data.settings.privacy = true
        try record.update(data, with: key)
        let copy = try ProfileRecord(backup: record.backup())
        XCTAssertEqual(try copy.open(with: copy.unlock(password: "essai essai")), data)
        try record.changePassword(current: "essai essai", new: "autre mot de passe")
        XCTAssertThrowsError(try record.unlock(password: "essai essai"))
        let renewed = try record.renewRecoveryKey(password: "autre mot de passe")
        XCTAssertThrowsError(try record.recover(recoveryKey: recovery, newPassword: "encore un autre"))
        XCTAssertEqual(try record.open(with: record.recover(recoveryKey: renewed, newPassword: "encore un autre")), data)
        // Contenu lie au profil : impossible de le greffer sur un autre
        record.id = "autre"
        XCTAssertThrowsError(try record.open(with: key))
        assertRefused("10 caractères") { _ = try ProfileRecord.create(name: "A", password: "court", data: data) }
        assertRefused("pas une sauvegarde") { _ = try ProfileRecord(backup: Data("{}".utf8)) }
        // Un identifiant ne peut pas designer un autre fichier de l'appareil
        record.id = "../../x"
        let hostile = try record.backup()
        assertRefused("altéré") { _ = try ProfileRecord(backup: hostile) }
    }

    /// Sauvegarde relue par le site (web/src/store/swiftBackup.test.ts).
    /// Regenerer : WRITE_FIXTURE=1 swift test --filter testBackupForWeb
    func testBackupForWeb() throws {
        let path = "store/fixtures/swift-backup.json", password = "Saisies de l'iPhone é 2026"
        if ProcessInfo.processInfo.environment["WRITE_FIXTURE"] != nil {
            var d = FinanceData()
            let c = try d.saveAccount(AccountDraft(name: "Courant", type: .checking, initialBalance: 100_000,
                                                   openingDate: day("2026-01-01"), includeInAvailable: true))
            let l = try d.saveAccount(AccountDraft(name: "Livret A", type: .livretA, initialBalance: 0,
                                                   openingDate: day("2026-01-01"), includeInAvailable: false))
            try d.saveTransaction(TransactionDraft(accountId: c, date: day("2026-10-02"), label: "Café", amount: 320, type: .expense))
            try d.createTransfer(TransferDraft(fromAccountId: c, toAccountId: l, date: day("2026-10-03"), label: "Épargne", amount: 5000))
            try d.saveRule(RuleDraft(accountId: c, type: .expense, label: "Loyer", amount: 65_000, startDate: day("2026-10-05")),
                           today: day("2026-10-01"))
            try d.saveBudget(categoryId: d.categories.first { $0.code == "FOOD" }!.id, limit: 31_000, reserveInAvailable: true)
            let (record, _, _) = try ProfileRecord.create(name: "iPhone", password: password, data: d)
            try record.backup().write(to: webSources.appendingPathComponent(path))
        }
        let record = try ProfileRecord(backup: fixture(path))
        let d = try record.open(with: record.unlock(password: password))
        XCTAssertEqual(d.available(.endOfMonth, today: day("2026-10-01")).result.available, 100_000 - 320 - 5000 - 65_000 - 31_000)
    }
}
