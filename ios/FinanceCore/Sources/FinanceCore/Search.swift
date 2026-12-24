import Foundation

public enum Period: String, CaseIterable, Sendable {
    case all, thisMonth, lastMonth, last90Days, thisYear

    public var label: String {
        switch self {
        case .all: return "Toutes les dates"
        case .thisMonth: return "Ce mois-ci"
        case .lastMonth: return "Le mois dernier"
        case .last90Days: return "90 derniers jours"
        case .thisYear: return "Cette année"
        }
    }

    func range(_ today: Day) -> ClosedRange<Day>? {
        switch self {
        case .all: return nil
        case .thisMonth: return today.startOfMonth...today.endOfMonth
        case .lastMonth:
            let month = today.plus(months: -1)
            return month.startOfMonth...month.endOfMonth
        case .last90Days: return today.plus(days: -90)...today
        case .thisYear:
            let y = today.parts.year
            return Day(year: y, month: 1, day: 1)!...Day(year: y, month: 12, day: 31)!
        }
    }
}

public struct TransactionFilter: Equatable, Sendable {
    public var text = ""
    public var accountId: Int?
    /// Sous-categories comprises.
    public var categoryId: Int?
    public var tag: String?
    public var period = Period.all
    public var status: TransactionStatus?
    /// Montants sans signe.
    public var min: Cents?
    public var max: Cents?

    public init() {}

    /// Nombre de criteres actifs, hors recherche par texte.
    public var count: Int {
        [accountId != nil, categoryId != nil, tag != nil, period != .all, status != nil, min != nil || max != nil]
            .filter { $0 }.count
    }
}

extension FinanceData {
    /// Operations correspondantes, les plus recentes d'abord.
    public func search(_ f: TransactionFilter, today: Day) -> [Transaction] {
        let needle = f.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let categories = f.categoryId.map(selfAndChildren)
        let range = f.period.range(today)
        func contains(_ s: String?) -> Bool {
            s?.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return transactions.filter { t in
            (f.accountId == nil || t.accountId == f.accountId)
                && range?.contains(t.date) != false
                && (f.status == nil || t.status == f.status)
                && (categories == nil || t.categoryId.map(categories!.contains) == true)
                && (f.tag == nil || t.tags.contains { $0.lowercased() == f.tag!.lowercased() })
                && abs(t.amount) >= f.min ?? 0 && abs(t.amount) <= f.max ?? .max
                && (needle.isEmpty || contains(t.label) || contains(t.note))
        }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.id > $1.id }
    }

    /// Solde actuel d'un compte et solde prevu en fin de mois (retards compris).
    public func balanceOutlook(accountId: Int, today: Day) -> (current: Cents, endOfMonth: Cents) {
        let current = balances()[accountId] ?? 0
        return (current, upcoming(today: today, until: today.endOfMonth)
            .filter { $0.accountId == accountId }.reduce(current) { $0 + $1.amount })
    }
}
