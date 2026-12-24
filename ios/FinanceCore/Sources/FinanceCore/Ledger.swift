import Foundation

/// Operation a venir : operation "prevue" ou occurrence de recurrence non traitee.
public struct PlannedItem: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case planned(transactionId: Int)
        case recurring(ruleId: Int)
    }

    public var date: Day
    public var accountId: Int
    public var label: String
    /// Signe, vu du compte.
    public var amount: Cents
    public var type: TransactionType
    public var categoryId: Int?
    public var source: Source
    public var transferAccountId: Int?
    public var certain = true
}

public struct Horizon: Equatable, Sendable {
    public var type: HorizonType
    public var end: Day
    public var payday: Day?
}

/// Les occurrences non validees restent "a venir" (en retard) pendant ce nombre de jours.
let recurringOverdueDays = 14

extension FinanceData {
    /// Solde de chaque compte : solde initial + operations effectuees et en attente.
    public func balances() -> [Int: Cents] {
        var result = Dictionary(accounts.map { ($0.id, $0.initialBalance) }, uniquingKeysWith: { _, last in last })
        for t in transactions where t.status.countsInBalance {
            result[t.accountId]? += t.amount
        }
        return result
    }

    /// Comptes du disponible reel : actifs et marques "inclus dans le disponible".
    public var availableScope: [Account] {
        accounts.filter { !$0.archived && $0.includeInAvailable }
    }

    /// Occurrences de recurrences non encore traitees dans [from, to].
    func pendingOccurrences(from: Day, to: Day) -> [PlannedItem] {
        struct Key: Hashable { let rule: Int; let date: Day }
        var done = Set<Key>()
        for t in transactions {
            if let rule = t.recurringId, let date = t.occurrenceDate {
                done.insert(Key(rule: rule, date: date))
            }
        }
        var items: [PlannedItem] = []
        for rule in rules {
            for date in rule.occurrences(from: max(rule.trackedFrom, from), to: to)
            where !done.contains(Key(rule: rule.id, date: date)) {
                items.append(PlannedItem(date: date, accountId: rule.accountId, label: rule.label,
                                         amount: rule.signedAmount, type: rule.type, categoryId: rule.categoryId,
                                         source: .recurring(ruleId: rule.id), transferAccountId: rule.toAccountId,
                                         certain: rule.type != .income || rule.certain))
                if rule.type == .transfer, let to = rule.toAccountId {
                    items.append(PlannedItem(date: date, accountId: to, label: rule.label, amount: rule.amount,
                                             type: .transfer, categoryId: nil, source: .recurring(ruleId: rule.id),
                                             transferAccountId: rule.accountId))
                }
            }
        }
        return items.stableSorted { $0.date < $1.date }
    }

    /// Operations a venir jusqu'a until (inclus), retards compris, triees par date.
    public func upcoming(today: Day, until: Day) -> [PlannedItem] {
        var items = transactions.filter { $0.status == .planned && $0.date <= until }.map { t in
            PlannedItem(date: t.date, accountId: t.accountId, label: t.label, amount: t.amount, type: t.type,
                        categoryId: t.categoryId, source: .planned(transactionId: t.id),
                        transferAccountId: t.transferAccountId)
        }
        items += pendingOccurrences(from: today.plus(days: -recurringOverdueDays), to: until)
        return items.stableSorted { $0.date != $1.date ? $0.date < $1.date : $0.amount < $1.amount }
    }

    /// Une seule ligne par virement (la jambe debitrice), pour les listes affichees.
    public func upcomingForDisplay(today: Day, until: Day) -> [PlannedItem] {
        upcoming(today: today, until: until).filter { $0.type != .transfer || $0.amount < 0 }
    }

    /// Prochaine occurrence (apres aujourd'hui) du plus gros revenu recurrent du perimetre.
    func nextPayday(today: Day) -> Day? {
        let scope = Set(availableScope.map(\.id))
        return rules.filter { $0.type == .income && $0.active && scope.contains($0.accountId) }
            .stableSorted { $0.amount > $1.amount }.first?
            .next(from: today.plus(days: 1))
    }

    public func horizon(_ type: HorizonType, today: Day, custom: Day? = nil) -> Horizon {
        switch type {
        case .endOfWeek:
            return Horizon(type: type, end: today.endOfWeek)
        case .endOfMonth:
            return Horizon(type: type, end: today.endOfMonth)
        case .customDate:
            return Horizon(type: type, end: max(custom ?? today, today))
        case .nextPayday:
            // La paie elle-meme n'est pas comptee : ce qui doit tenir jusqu'a la veille.
            guard let payday = nextPayday(today: today) else {
                return Horizon(type: type, end: today.endOfMonth)
            }
            return Horizon(type: type, end: payday.plus(days: -1), payday: payday)
        }
    }
}
