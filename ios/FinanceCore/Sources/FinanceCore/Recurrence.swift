import Foundation

extension Frequency {
    enum Unit { case days, weeks, months }

    var unit: Unit {
        switch self {
        case .everyNDays: return .days
        case .weekly, .biweekly, .everyNWeeks: return .weeks
        default: return .months
        }
    }

    /// Intervalle choisi par l'utilisateur.
    public var isCustom: Bool {
        self == .everyNDays || self == .everyNWeeks || self == .everyNMonths
    }

    func step(_ interval: Int) -> Int {
        switch self {
        case .weekly, .monthly: return 1
        case .biweekly: return 2
        case .quarterly: return 3
        case .yearly: return 12
        case .everyNDays, .everyNWeeks, .everyNMonths: return max(1, interval)
        }
    }

    /// n-ieme occurrence, toujours calculee depuis la date de depart : 31 janv. -> 28 fevr. -> 31 mars.
    func nth(_ n: Int, from start: Day, interval: Int) -> Day {
        let s = step(interval) * n
        switch unit {
        case .days: return start.plus(days: s)
        case .weeks: return start.plus(days: s * 7)
        case .months: return start.plus(months: s)
        }
    }

    /// Nombre moyen d'occurrences par an (annee de 365,25 jours ; exact pour les mois).
    func perYear(_ interval: Int) -> Double {
        let s = Double(step(interval))
        switch unit {
        case .days: return 365.25 / s
        case .weeks: return 365.25 / (s * 7)
        case .months: return 12 / s
        }
    }
}

extension RecurringRule {
    /// Garde-fou contre une periode demesuree.
    private static let maxOccurrences = 10_000

    /// Occurrences dans [from, to], bornes incluses ; aucune si la regle est inactive.
    public func occurrences(from: Day, to: Day) -> [Day] {
        let last = min(endDate ?? to, to)
        guard active, to >= from, last >= startDate else { return [] }
        var result: [Day] = []
        var n = firstIndex(notAfter: from)
        while result.count < Self.maxOccurrences {
            let date = frequency.nth(n, from: startDate, interval: interval)
            if date > last {
                break
            }
            if date >= from {
                result.append(date)
            }
            n += 1
        }
        return result
    }

    /// Prochaine occurrence a partir de from (inclus), sur 5 ans au plus.
    public func next(from: Day) -> Day? {
        occurrences(from: from, to: from.plus(months: 60)).first
    }

    /// Indice estime par le bas, pour ne pas tout reparcourir depuis la date de depart.
    private func firstIndex(notAfter from: Day) -> Int {
        guard from > startDate else { return 0 }
        let step = frequency.step(interval)
        switch frequency.unit {
        case .days: return startDate.days(until: from) / step
        case .weeks: return startDate.days(until: from) / 7 / step
        case .months: return max(0, startDate.months(until: from) / step - 1)
        }
    }

    /// Montant signe vu du compte source.
    public var signedAmount: Cents { type == .income ? amount : -amount }

    /// Equivalent mensuel moyen, arrondi au centime (affichage uniquement).
    public var monthlyEquivalent: Cents {
        Int((Double(signedAmount) * frequency.perYear(interval) / 12 + 0.5).rounded(.down)) // comme Math.round
    }
}
