import Foundation

public struct Reservation: Equatable, Sendable {
    public var label: String
    public var amount: Cents
}

/// Resultat explicable : chaque montant du calcul figure dans une ligne.
public struct AvailableResult: Sendable {
    public enum SectionKind: Int, CaseIterable, Sendable {
        case currentBalance, plannedExpenses, savingsTransfers, reservations, expectedIncome, excludedIncome

        public var title: String {
            switch self {
            case .currentBalance: return "Solde actuel"
            case .plannedExpenses: return "Dépenses prévues"
            case .savingsTransfers: return "Épargne et virements prévus"
            case .reservations: return "Budgets et objectifs réservés"
            case .expectedIncome: return "Revenus prévus"
            case .excludedIncome: return "Revenus non comptés"
            }
        }
    }

    public struct Line: Equatable, Sendable {
        public var label: String
        public var date: Day?
        public var amount: Cents
        public var overdue = false
    }

    public struct Section: Sendable {
        public var kind: SectionKind
        public var lines: [Line]
        public var total: Cents { lines.reduce(0) { $0 + $1.amount } }
        /// false : section informative, non comptee dans le resultat.
        public var counted: Bool { kind != .excludedIncome }
    }

    public var sections: [Section]
    public var available: Cents { sections.filter(\.counted).reduce(0) { $0 + $1.total } }
    public var availableBeforeReservations: Cents { available - total(.reservations) }
    public func total(_ kind: SectionKind) -> Cents { sections.first { $0.kind == kind }?.total ?? 0 }

    /// Disponible reel = solde actuel des comptes du perimetre - depenses prevues (retards
    /// compris) +/- virements avec des comptes hors perimetre - reservations + revenus certains
    /// (si l'option est active). Un virement entre deux comptes du perimetre est neutre.
    static func compute(today: Day, horizonEnd: Day, balances: [(accountId: Int, name: String, balance: Cents)],
                        planned: [PlannedItem], reservations: [Reservation], includeCertainIncome: Bool) -> AvailableResult {
        let scope = Set(balances.map(\.accountId))
        var lines: [SectionKind: [Line]] = [:]
        lines[.currentBalance] = balances.map { Line(label: $0.name, amount: $0.balance) }
        for item in planned where scope.contains(item.accountId) && item.date <= horizonEnd {
            let line = Line(label: item.label, date: item.date, amount: item.amount, overdue: item.date < today)
            switch item.type {
            case .expense:
                lines[.plannedExpenses, default: []].append(line)
            case .transfer:
                if item.transferAccountId.map({ !scope.contains($0) }) ?? true {
                    lines[.savingsTransfers, default: []].append(line)
                }
            case .income:
                lines[includeCertainIncome && item.certain ? .expectedIncome : .excludedIncome, default: []].append(line)
            }
        }
        lines[.reservations] = reservations.filter { $0.amount != 0 }.map { Line(label: $0.label, amount: -$0.amount) }
        return AvailableResult(sections: SectionKind.allCases.compactMap { kind in
            let list = lines[kind] ?? []
            guard !list.isEmpty || kind == .currentBalance else { return nil }
            return Section(kind: kind, lines: list.stableSorted { a, b in
                (a.date?.epochDay ?? .min) < (b.date?.epochDay ?? .min)
            })
        })
    }
}

extension FinanceData {
    public func available(_ type: HorizonType, today: Day, custom: Day? = nil) -> (horizon: Horizon, result: AvailableResult) {
        let horizon = horizon(type, today: today, custom: custom)
        let b = balances()
        return (horizon, .compute(
            today: today, horizonEnd: horizon.end,
            balances: availableScope.map { ($0.id, $0.name, b[$0.id] ?? 0) },
            planned: upcoming(today: today, until: horizon.end),
            reservations: reservations(today: today, horizonEnd: horizon.end),
            includeCertainIncome: settings.includeCertainIncome))
    }
}
