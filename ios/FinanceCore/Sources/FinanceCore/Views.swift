import Foundation

public struct Forecast: Sendable {
    public struct Point: Equatable, Sendable {
        public var date: Day
        public var balance: Cents
    }

    public var history: [Point]
    public var projection: [Point]
    public var lowest: Point
    public var firstNegative: Point?

    /// Historique reconstruit a rebours depuis le solde actuel ; projection = solde actuel +
    /// operations a venir jour par jour (retards appliques aujourd'hui). Les virements internes
    /// au perimetre sont neutres.
    static func compute(scope: Set<Int>, currentBalance: Cents, today: Day, historyFrom: Day, realized: [Transaction],
                        until: Day, planned: [PlannedItem]) -> Forecast {
        func counts(_ account: Int, _ type: TransactionType, _ other: Int?) -> Bool {
            scope.contains(account) && !(type == .transfer && other.map(scope.contains) == true)
        }
        var realizedByDay: [Day: Cents] = [:]
        for t in realized where counts(t.accountId, t.type, t.transferAccountId) && t.date >= historyFrom {
            realizedByDay[t.date, default: 0] += t.amount
        }
        // Operations reelles datees dans le futur : deja dans le solde actuel.
        var balance = currentBalance - realizedByDay.filter { $0.key > today }.values.reduce(0, +)
        let start = balance
        var history: [Point] = []
        var day = today
        while day >= historyFrom {
            history.append(Point(date: day, balance: balance))
            balance -= realizedByDay[day] ?? 0
            day = day.plus(days: -1)
        }
        history.reverse()

        var plannedByDay: [Day: Cents] = [:]
        for p in planned where counts(p.accountId, p.type, p.transferAccountId) && p.date <= until {
            plannedByDay[max(p.date, today), default: 0] += p.amount
        }
        var projection: [Point] = []
        balance = start
        day = today
        while day <= until {
            balance += plannedByDay[day] ?? 0
            projection.append(Point(date: day, balance: balance))
            day = day.plus(days: 1)
        }
        let lowest = projection.reduce(projection[0]) { $1.balance < $0.balance ? $1 : $0 }
        return Forecast(history: history, projection: projection, lowest: lowest,
                        firstNegative: projection.first { $0.balance < 0 })
    }
}

public struct DashboardSummary: Sendable {
    public var netWorth: Cents
    public var current: Cents
    public var savings: Cents
    public var available: Cents
    public var horizon: Horizon
    public var incomeThisMonth: Cents
    public var expensesThisMonth: Cents
    public var upcomingOutThisMonth: Cents
    public var next: [PlannedItem]
    public var recent: [Transaction]
}

extension FinanceData {
    /// Prevision du solde des comptes inclus dans le disponible.
    public func forecast(today: Day, historyDays: Int, days: Int) -> Forecast {
        let b = balances()
        let from = today.plus(days: -max(0, historyDays))
        let until = today.plus(days: max(0, days))
        return .compute(scope: Set(availableScope.map(\.id)),
                        currentBalance: availableScope.reduce(0) { $0 + (b[$1.id] ?? 0) },
                        today: today, historyFrom: from,
                        realized: transactions.filter { $0.status.countsInBalance && $0.date > from },
                        until: until, planned: upcoming(today: today, until: until))
    }

    public func dashboard(today: Day) -> DashboardSummary {
        let b = balances()
        let active = accounts.filter { !$0.archived }
        let ids = Set(active.map(\.id))
        func total(_ group: AccountGroup? = nil) -> Cents {
            active.filter { group == nil || $0.type.group == group }.reduce(0) { $0 + (b[$1.id] ?? 0) }
        }
        let month = today.startOfMonth...today.endOfMonth
        let real = transactions.filter { $0.status.countsInBalance && ids.contains($0.accountId) && month.contains($0.date) }
        func sum(_ type: TransactionType) -> Cents { real.filter { $0.type == type }.reduce(0) { $0 + $1.amount } }
        let (horizon, result) = available(settings.defaultHorizon, today: today)
        return DashboardSummary(
            netWorth: total(), current: total(.current), savings: total(.savings), available: result.available,
            horizon: horizon, incomeThisMonth: sum(.income), expensesThisMonth: sum(.expense),
            upcomingOutThisMonth: upcomingForDisplay(today: today, until: today.endOfMonth)
                .filter { ids.contains($0.accountId) && $0.type == .expense }.reduce(0) { $0 + $1.amount },
            next: Array(upcomingForDisplay(today: today, until: today.plus(days: 30))
                .filter { ids.contains($0.accountId) }.prefix(8)),
            recent: Array(transactions.filter { $0.status.countsInBalance && ($0.type != .transfer || $0.amount < 0) }
                .sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }.prefix(8)))
    }
}
