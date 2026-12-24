import Foundation

// Budgets mensuels et objectifs d'epargne : memes calculs que l'application desktop
// (BudgetEngine, SavingsGoalCalculator), au centime pres, arrondis compris.

private func prorate(_ amount: Cents, _ covered: Int, outOf: Int) -> Cents {
    covered >= outOf ? amount : Money.divide(amount * covered, by: outOf)
}

public enum BudgetStatus: String, Sendable {
    case ok = "OK", warning = "WARNING", reached = "REACHED", exceeded = "EXCEEDED"

    public var label: String {
        switch self {
        case .ok: return "Dans le budget"
        case .warning: return "Proche de la limite"
        case .reached: return "Budget atteint"
        case .exceeded: return "Budget dépassé"
        }
    }
}

public struct BudgetProgress: Identifiable, Sendable {
    public var budget: Budget
    public var categoryName: String
    /// Depenses effectuees ou en attente du mois (positif).
    public var spent: Cents
    /// Depenses encore prevues dans le mois (positif).
    public var planned: Cents
    public var id: Int { budget.id }
    /// Negatif en cas de depassement.
    public var remaining: Cents { budget.limit - spent }
    /// Part consommee en dixiemes de % (peut depasser 1000).
    public var permille: Int { Money.divideHalfEven(spent * 1000, budget.limit) }
    public var status: BudgetStatus {
        spent > budget.limit ? .exceeded : spent == budget.limit ? .reached : permille >= 800 ? .warning : .ok
    }
}

public struct GoalProgress: Identifiable, Sendable {
    public var goal: SavingsGoal
    public var saved: Cents
    public var remaining: Cents
    /// Part atteinte en dixiemes de % (0 a 1000).
    public var permille: Int
    /// Mois restants jusqu'au mois de l'echeance (nil sans echeance).
    public var monthsLeft: Int?
    /// Epargne mensuelle necessaire (nil sans echeance ou si atteint).
    public var monthlyNeeded: Cents?
    public var reached: Bool
    public var overdue: Bool
    public var id: Int { goal.id }

    init(goal: SavingsGoal, saved: Cents, today: Day) {
        self.goal = goal
        self.saved = saved
        reached = saved >= goal.target
        remaining = max(0, goal.target - saved)
        permille = min(1000, max(0, Money.divideHalfEven(saved * 1000, goal.target)))
        overdue = false
        if let date = goal.targetDate {
            let months = date.monthIndex - today.monthIndex
            monthsLeft = max(0, months)
            overdue = !reached && date < today
            monthlyNeeded = reached ? nil : Money.divide(remaining, by: max(1, months))
        }
    }
}

extension Budget {
    /// Somme a reserver entre aujourd'hui et l'echeance (incluse). Mois en cours : reste du budget
    /// diminue des depenses deja prevues, au prorata des jours couverts ; mois suivants : limite au
    /// prorata, diminuee des depenses prevues. `planned` est indexe par numero de mois.
    func reservation(spentThisMonth: Cents, planned: [Int: Cents], today: Day, horizonEnd: Day) -> Cents {
        guard horizonEnd >= today else { return 0 }
        var total = 0
        var start = today.startOfMonth
        while start <= horizonEnd {
            let end = start.endOfMonth
            let plannedHere = planned[start.monthIndex] ?? 0
            let covered = max(start, today).days(until: min(end, horizonEnd)) + 1
            if start <= today {
                let left = limit - spentThisMonth - plannedHere
                total += left > 0 ? prorate(left, covered, outOf: today.days(until: end) + 1) : 0
            } else {
                total += max(0, prorate(limit, covered, outOf: start.days(until: end) + 1) - plannedHere)
            }
            start = end.plus(days: 1)
        }
        return total
    }
}

extension FinanceData {
    /// La categorie et ses sous-categories (un budget "Alimentation" couvre "Courses").
    public func selfAndChildren(_ categoryId: Int) -> Set<Int> {
        Set([categoryId] + categories.filter { $0.parentId == categoryId }.map(\.id))
    }

    private func spent(_ scope: Set<Int>, month: Day) -> Cents {
        let range = month.startOfMonth...month.endOfMonth
        return -transactions.reduce(0) { sum, t in
            t.status.countsInBalance && t.type == .expense && range.contains(t.date)
                && t.categoryId.map(scope.contains) == true ? sum + t.amount : sum
        }
    }

    /// Depenses prevues par numero de mois ; les retards comptent pour le mois en cours.
    private func plannedByMonth(_ items: [PlannedItem], _ scope: Set<Int>, today: Day, until: Day) -> [Int: Cents] {
        var result: [Int: Cents] = [:]
        for i in items where i.type == .expense && i.date <= until && i.categoryId.map(scope.contains) == true {
            result[max(i.date, today).monthIndex, default: 0] -= i.amount
        }
        return result
    }

    /// Actifs d'abord, puis par anciennete.
    private var sortedBudgets: [Budget] {
        budgets.sorted { $0.active != $1.active ? $0.active : $0.id < $1.id }
    }

    /// Situation des budgets actifs pour un mois, les plus consommes en premier.
    public func budgetProgress(month: Day, today: Day) -> [BudgetProgress] {
        let end = month.endOfMonth
        let current = month.monthIndex == today.monthIndex
        let items = current ? upcoming(today: today, until: end) : []
        return sortedBudgets.filter(\.active).map { b in
            let scope = selfAndChildren(b.categoryId)
            return BudgetProgress(
                budget: b, categoryName: categoryLabel(b.categoryId), spent: spent(scope, month: month),
                planned: plannedByMonth(items, scope, today: today, until: end)[month.monthIndex] ?? 0)
        }.stableSorted { $0.permille > $1.permille }
    }

    private func categoryLabel(_ id: Int) -> String {
        let path = categoryPath(id)
        return path.isEmpty ? "?" : path
    }

    /// Solde du compte lie (jamais negatif) ou montant tenu a la main.
    private func saved(_ goal: SavingsGoal, _ balances: [Int: Cents]) -> Cents {
        goal.linkedAccountId.map { max(0, balances[$0] ?? 0) } ?? goal.manualSaved
    }

    /// Objectifs actifs : echeance la plus proche, sans echeance a la fin, puis par nom.
    public func goalProgress(today: Day) -> [GoalProgress] {
        let b = balances()
        return goals.filter { !$0.archived }.stableSorted { x, y in
            let a = x.targetDate?.epochDay ?? .max, b = y.targetDate?.epochDay ?? .max
            return a != b ? a < b : x.name.lowercased() < y.name.lowercased()
        }.map { GoalProgress(goal: $0, saved: saved($0, b), today: today) }
    }

    /// Sommes a mettre de cote : reste des budgets, puis effort des objectifs, marques "a reserver".
    func reservations(today: Day, horizonEnd: Day) -> [Reservation] {
        guard horizonEnd >= today else { return [] }
        var result: [Reservation] = []
        let reserved = sortedBudgets.filter { $0.active && $0.reserveInAvailable }
        if !reserved.isEmpty {
            let items = upcoming(today: today, until: horizonEnd)
            for b in reserved {
                let scope = selfAndChildren(b.categoryId)
                let amount = b.reservation(
                    spentThisMonth: spent(scope, month: today),
                    planned: plannedByMonth(items, scope, today: today, until: horizonEnd),
                    today: today, horizonEnd: horizonEnd)
                result.append(Reservation(label: "Budget \(categoryLabel(b.categoryId)) (reste)", amount: amount))
            }
        }
        let months = horizonEnd.monthIndex - today.monthIndex + 1
        for p in goalProgress(today: today) where p.goal.reserveInAvailable {
            result.append(Reservation(label: "Objectif \(p.goal.name)", amount: (p.monthlyNeeded ?? 0) * months))
        }
        return result.filter { $0.amount != 0 }
    }
}
