import XCTest
@testable import FinanceCore

func day(_ s: String) -> Day { Day(s)! }

private func plain(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{A0}", with: " ")
}

func assertRefused(_ fragment: String, line: UInt = #line, _ run: () throws -> Void) {
    XCTAssertThrowsError(try run(), line: line) { e in
        XCTAssertTrue((e as? BusinessError)?.message.contains(fragment) == true, "\(e)", line: line)
    }
}

/// Memes cas que web/src/domain/*.test.ts : toute regle modifiee d'un cote doit l'etre de l'autre.
final class DomainTests: XCTestCase {
    func testMoney() {
        XCTAssertEqual(Money.parse("1 234,56"), 123_456)
        XCTAssertEqual(Money.parse("1\u{202F}234,56\u{A0}€"), 123_456)
        XCTAssertEqual(Money.parse("-12.5"), -1250)
        XCTAssertEqual(Money.parse("0,1"), 10)
        XCTAssertEqual(Money.parse("12,"), 1200)
        for bad in ["12,345", "abc", "", "-", "1,2,3", ",5", "--1", "99999999999999999999"] {
            XCTAssertNil(Money.parse(bad), bad)
        }
        XCTAssertEqual(plain(Money.format(123_456)), "1 234,56 €")
        XCTAssertEqual(plain(Money.format(-123_456_789)), "-1 234 567,89 €")
        XCTAssertEqual(plain(Money.formatSigned(2500)), "+25,00 €")
        XCTAssertEqual(Money.editable(-123_456), "-1234,56")
        XCTAssertEqual(Money.editable(-5), "-0,05")
        XCTAssertEqual([5, 7, -5].map { Money.divideHalfEven($0, 2) }, [2, 4, -2])
        XCTAssertEqual(Money.divide(175_000, by: 15), 11_667)
        XCTAssertEqual([1, 3].map { Money.divide($0, by: 2) }, [0, 2])
    }

    func testDates() {
        XCTAssertEqual(day("2026-01-31").plus(months: 1), day("2026-02-28"))
        XCTAssertEqual(day("2028-01-31").plus(months: 1), day("2028-02-29"))
        XCTAssertEqual(day("2026-01-15").plus(months: -2), day("2025-11-15"))
        XCTAssertEqual(day("2026-01-31").months(until: day("2026-02-28")), 0)
        XCTAssertEqual(day("2026-10-01").endOfWeek, day("2026-10-04"))
        XCTAssertEqual(day("2026-10-04").endOfWeek, day("2026-10-04"))
        XCTAssertEqual(day("1970-01-01").epochDay, 0)
        for bad in ["2026-02-29", "2026-13-01", "2026-1-01", "+026-01-01", "x"] { XCTAssertNil(Day(bad), bad) }
        // Aller-retour sur 80 ans, y compris les annees bissextiles
        for n in stride(from: -10_000, to: 20_000, by: 1) {
            XCTAssertEqual(Day(Day(epochDay: n).iso)?.epochDay, n)
        }
        // Le passage par Date (champs de saisie) ne decale jamais le jour, changements d'heure compris
        for n in 20_000..<20_400 { XCTAssertEqual(Day(Day(epochDay: n).date).epochDay, n) }
    }

    private func rule(_ f: Frequency = .monthly, _ interval: Int = 1, start: String = "2026-01-31", end: String? = nil,
                      active: Bool = true) -> RecurringRule {
        RecurringRule(id: 1, accountId: 1, type: .expense, label: "Loyer", amount: 70_000, categoryId: nil, frequency: f,
                      interval: interval, startDate: day(start), endDate: end.map(day), trackedFrom: day(start),
                      certain: true, active: active, tags: [])
    }

    func testRecurrences() {
        XCTAssertEqual(rule().occurrences(from: day("2026-01-01"), to: day("2026-05-31")).map(\.iso),
                       ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"])
        XCTAssertEqual(rule(.everyNWeeks, 2, start: "2026-10-01", end: "2026-11-01")
            .occurrences(from: day("2026-10-01"), to: day("2026-12-31")).map(\.iso),
                       ["2026-10-01", "2026-10-15", "2026-10-29"])
        XCTAssertEqual(rule(active: false).occurrences(from: day("2026-01-01"), to: day("2026-12-31")), [])
        XCTAssertEqual(rule(start: "1990-01-31").occurrences(from: day("2026-02-01"), to: day("2026-03-31")).map(\.iso),
                       ["2026-02-28", "2026-03-31"])
        XCTAssertEqual(rule(.yearly).monthlyEquivalent, -5833)
    }

    private func item(_ account: Int, _ d: Int, _ amount: Cents, _ type: TransactionType, to other: Int? = nil) -> PlannedItem {
        PlannedItem(date: day("2026-10-01").plus(days: d - 1), accountId: account, label: "x", amount: amount, type: type,
                    categoryId: nil, source: .recurring(ruleId: 1), transferAccountId: other)
    }

    private func available(_ balances: [Cents], _ planned: [PlannedItem], _ reserved: Cents = 0, income: Bool = true)
        -> AvailableResult {
        .compute(today: day("2026-10-01"), horizonEnd: day("2026-10-31"),
                 balances: balances.enumerated().map { ($0.offset + 1, "C", $0.element) }, planned: planned,
                 reservations: [Reservation(label: "R", amount: reserved)], includeCertainIncome: income)
    }

    func testAvailable() {
        let planned = [item(1, 5, -70_000, .expense), item(1, 10, -20_000, .expense), item(1, 28, 180_000, .income)]
        XCTAssertEqual(available([100_000], planned, 30_000).available, 160_000)
        XCTAssertEqual(available([100_000], planned, 30_000).availableBeforeReservations, 190_000)
        let without = available([100_000], planned, 30_000, income: false)
        XCTAssertEqual(without.available, -20_000)
        XCTAssertEqual(without.total(.excludedIncome), 180_000)
        XCTAssertEqual(available([142_000], [item(1, 3, -93_400, .expense), item(1, 2, -10_000, .transfer, to: 3)],
                                 30_000).available, 8600)
        XCTAssertEqual(available([1000, 1000], [item(1, 5, -500, .transfer, to: 2), item(2, 5, 500, .transfer, to: 1)])
            .available, 2000)
    }

    func testForecast() {
        let t = Transaction(id: 1, accountId: 1, date: day("2026-10-09"), label: "Courses", amount: -5000, type: .expense,
                            status: .completed, categoryId: nil, tags: [])
        let f = Forecast.compute(scope: [1], currentBalance: 100_000, today: day("2026-10-10"),
                                 historyFrom: day("2026-10-08"), realized: [t], until: day("2026-10-12"),
                                 planned: [item(1, 5, -1000, .expense), item(1, 12, -200_000, .expense)])
        XCTAssertEqual(f.history.map(\.balance), [105_000, 100_000, 100_000])
        XCTAssertEqual(f.projection.map(\.balance), [99_000, 99_000, -101_000])
        XCTAssertEqual(f.firstNegative?.date, day("2026-10-12"))
        XCTAssertEqual(f.lowest.balance, -101_000)
    }

    private func withAccounts() throws -> (FinanceData, checking: Int, livret: Int) {
        var d = FinanceData()
        let c = try d.saveAccount(AccountDraft(name: "Courant", type: .checking, initialBalance: 100_000,
                                               openingDate: day("2026-01-01"), includeInAvailable: true))
        let l = try d.saveAccount(AccountDraft(name: "Livret A", type: .livretA, initialBalance: 0,
                                               openingDate: day("2026-01-01"), includeInAvailable: false))
        return (d, c, l)
    }

    func testTransactionsAndTransfers() throws {
        var (d, c, l) = try withAccounts()
        try d.saveTransaction(TransactionDraft(accountId: c, date: day("2026-10-02"), label: "Courses", amount: 4550,
                                               type: .expense, tags: ["Maison", "maison", " vacances "]))
        try d.saveTransaction(TransactionDraft(accountId: c, date: day("2026-10-20"), label: "Prévu", amount: 9900,
                                               type: .expense, status: .planned))
        try d.createTransfer(TransferDraft(fromAccountId: c, toAccountId: l, date: day("2026-10-03"), label: "Épargne",
                                           amount: 10_000))
        XCTAssertEqual(d.balances(), [c: 85_450, l: 10_000])
        XCTAssertEqual(d.transactions[0].tags, ["Maison", "vacances"])
        assertRefused("archivez") { try d.deleteAccount(l) }
        let group = try XCTUnwrap(d.transactions.last?.transferGroup)
        // Sens inverse : les jambes restent coherentes
        try d.updateTransfer(group: group, TransferDraft(fromAccountId: l, toAccountId: c, date: day("2026-10-04"),
                                                         label: "Retour", amount: 2000))
        XCTAssertEqual(d.balances(), [c: 97_450, l: -2000])
        XCTAssertEqual(d.transferLegs(group: group).map(\.accountId), [l, c])
        assertRefused("différents") {
            try d.createTransfer(TransferDraft(fromAccountId: c, toAccountId: c, date: day("2026-10-04"), label: "x", amount: 1))
        }
        d.deleteTransaction(d.transactions.last!.id)
        XCTAssertEqual(d.transactions.count, 2)
        assertRefused("30 caractères") { _ = try Tags.clean([String(repeating: "x", count: 31)]) }
        assertRefused("obligatoire") {
            try d.saveTransaction(TransactionDraft(accountId: c, date: day("2026-10-04"), label: "  ", amount: 1, type: .income))
        }
    }

    func testSearch() throws {
        var (d, c, l) = try withAccounts()
        let today = day("2026-10-15"), fuel = d.categories.first { $0.code == "TRANSPORT.FUEL" }!
        for (date, label, amount) in [("2026-10-02", "Café crème", 320), ("2026-09-30", "Essence", 6000), ("2025-12-31", "Essence", 5000)] {
            try d.saveTransaction(TransactionDraft(accountId: c, date: day(date), label: label, amount: amount, type: .expense,
                                                   categoryId: label == "Essence" ? fuel.id : nil))
        }
        try d.saveTransaction(TransactionDraft(accountId: l, date: day("2026-10-20"), label: "Intérêts", amount: 100, type: .income, status: .planned))
        func search(_ set: (inout TransactionFilter) -> Void) -> [Cents] {
            var f = TransactionFilter()
            set(&f)
            return d.search(f, today: today).map(\.amount)
        }
        XCTAssertEqual(search { _ in }, [100, -320, -6000, -5000])
        XCTAssertEqual(search { $0.text = "creme" }, [-320])
        XCTAssertEqual(search { $0.categoryId = fuel.parentId }, [-6000, -5000])
        XCTAssertEqual(search { $0.period = .lastMonth }, [-6000])
        XCTAssertEqual(search { $0.period = .thisYear; $0.accountId = c }, [-320, -6000])
        XCTAssertEqual(search { $0.min = 320; $0.max = 5000 }, [-320, -5000])
        XCTAssertEqual(search { $0.status = .planned }, [100])
        XCTAssertEqual(d.balanceOutlook(accountId: l, today: today).endOfMonth, 100)
    }

    func testRules() throws {
        var (d, c, _) = try withAccounts()
        let today = day("2026-10-01")
        let r = try d.saveRule(RuleDraft(accountId: c, type: .expense, label: "Loyer", amount: 65_000,
                                         startDate: day("2026-10-05"), tags: ["maison"]), today: today)
        XCTAssertEqual(d.upcoming(today: today, until: day("2026-11-30")).map(\.date.iso), ["2026-10-05", "2026-11-05"])
        try d.confirmOccurrence(ruleId: r, occurrence: day("2026-10-05"), actualDate: day("2026-10-06"), amount: 66_000)
        XCTAssertEqual(d.transactions.last?.amount, -66_000)
        XCTAssertEqual(d.transactions.last?.tags, ["maison"])
        assertRefused("déjà") {
            try d.confirmOccurrence(ruleId: r, occurrence: day("2026-10-05"), actualDate: today, amount: 1)
        }
        assertRefused("occurrence") {
            try d.confirmOccurrence(ruleId: r, occurrence: day("2026-10-07"), actualDate: today, amount: 1)
        }
        try d.skipOccurrence(ruleId: r, occurrence: day("2026-11-05"))
        XCTAssertEqual(d.upcoming(today: today, until: day("2026-11-30")), [])
        XCTAssertEqual(d.balances()[c], 34_000)
        d.deleteRule(r)
        XCTAssertTrue(d.transactions.allSatisfy { $0.recurringId == nil })
        XCTAssertEqual(d.balances()[c], 34_000)
    }

    func testPaydayAndDashboard() throws {
        var (d, c, _) = try withAccounts()
        let today = day("2026-10-01")
        try d.saveRule(RuleDraft(accountId: c, type: .income, label: "Salaire", amount: 180_000, startDate: day("2026-10-28")), today: today)
        try d.saveRule(RuleDraft(accountId: c, type: .expense, label: "Loyer", amount: 70_000, startDate: day("2026-10-05")), today: today)
        XCTAssertEqual(d.available(.endOfMonth, today: today).result.available, 210_000)
        let payday = d.available(.nextPayday, today: today)
        XCTAssertEqual(payday.horizon, Horizon(type: .nextPayday, end: day("2026-10-27"), payday: day("2026-10-28")))
        XCTAssertEqual(payday.result.available, 30_000)
        XCTAssertEqual(d.dashboard(today: today).next.map(\.label), ["Loyer", "Salaire"])
        XCTAssertEqual(d.dashboard(today: today).netWorth, 100_000)
    }

    func testBudgetsAndGoals() throws {
        var (d, _, livret) = try withAccounts()
        func code(_ c: String) -> Int { d.categories.first { $0.code == c }!.id }
        assertRefused("catégorie de dépenses") {
            try d.saveBudget(categoryId: code("INCOME.SALARY"), limit: 100, reserveInAvailable: true)
        }
        try d.saveBudget(categoryId: code("FOOD"), limit: 31_000, reserveInAvailable: false)
        assertRefused("déjà un budget") { try d.saveBudget(categoryId: code("FOOD"), limit: 1, reserveInAvailable: true) }
        assertRefused("sous-catégories") { try d.deleteCategory(code("FOOD")) }
        let today = day("2026-10-01"), end = day("2026-10-31")
        XCTAssertEqual(d.reservations(today: today, horizonEnd: end), [])
        try d.saveBudget(categoryId: code("TRANSPORT"), limit: 31_000, reserveInAvailable: true)
        XCTAssertEqual(d.reservations(today: today, horizonEnd: end),
                       [Reservation(label: "Budget Transport (reste)", amount: 31_000)])
        XCTAssertEqual(d.reservations(today: today, horizonEnd: day("2026-10-10")).first?.amount, 10_000)

        let linked = try d.saveGoal(GoalDraft(name: "Urgence", target: 300_000, linkedAccountId: livret))
        assertRefused("virement") { try d.addContribution(goalId: linked, amount: 1000) }
        assertRefused("objectif") { try d.deleteAccount(livret) }
        let manual = try d.saveGoal(GoalDraft(name: "Vacances", target: 100_000, manualSaved: 2000))
        assertRefused("négatif") { try d.addContribution(goalId: manual, amount: -5000) }
        try d.addContribution(goalId: manual, amount: 3000)
        XCTAssertEqual(d.goals.last?.manualSaved, 5000)
        let p = GoalProgress(goal: SavingsGoal(id: 1, name: "V", target: 500_000, targetDate: day("2027-12-15"),
                                               manualSaved: 0, reserveInAvailable: true, archived: false),
                             saved: 325_000, today: day("2026-09-10"))
        XCTAssertEqual([p.monthsLeft, p.monthlyNeeded, p.permille], [15, 11_667, 650])
    }

    func testCSV() throws {
        let r = CSV.parse("\u{FEFF}Date;Libellé;Montant\r\n31/10/2026;CB CARREFOUR;-45,50\r\n01/11/2026;\"VIR \"\"SALAIRE\"\"\";1 800,00\r\n"
            + "demain;X;1\r\n02/11/2026;Rien;0\r\n")
        XCTAssertEqual(r.rows, [CSV.Row(date: day("2026-10-31"), label: "CB CARREFOUR", amount: -4550),
                                CSV.Row(date: day("2026-11-01"), label: "VIR \"SALAIRE\"", amount: 180_000)])
        XCTAssertEqual(r.rejected.map(\.line), [4, 5])
        XCTAssertEqual(CSV.parse("date,description,debit,credit\n2026-10-02,Loyer,650.00,\n2026-10-03,Remb,,25.00\n")
            .rows.map(\.amount), [-65_000, 2500])
        XCTAssertEqual(CSV.parse(CSV.decode("Date;Libellé;Débit;Crédit\n1/2/2026;Café;3,20;".data(using: .windowsCP1252)!))
            .rows, [CSV.Row(date: day("2026-02-01"), label: "Café", amount: -320)])

        var (d, c, _) = try withAccounts()
        try d.saveTransaction(TransactionDraft(accountId: c, date: day("2026-10-31"), label: "=HYPERLINK(\"http://x\")",
                                               amount: 1234, type: .expense, tags: ["a", "b"]))
        let csv = CSV.export(d, d.transactions)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Date;Compte;Libellé"))
        XCTAssertTrue(csv.contains("\"'=HYPERLINK(\"\"http://x\"\")\""))
        XCTAssertTrue(csv.contains(";-12,34;"))
        let back = CSV.parse(csv).rows[0]
        XCTAssertEqual(back.amount, -1234)
        XCTAssertTrue(CSV.isDuplicate(d, accountId: c, CSV.Row(date: day("2026-10-31"), label: "=hyperlink(\"http://x\")", amount: -1234)))
    }
}
