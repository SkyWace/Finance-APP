import Foundation

// Modifications des donnees : chaque regle refusee leve une BusinessError montree telle quelle.

private func fail(_ message: String) -> BusinessError { BusinessError(message) }

private func requireLabel(_ label: String, _ what: String = "Le libellé") throws -> String {
    let value = label.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.isEmpty { throw fail("\(what) est obligatoire") }
    if value.count > 200 { throw fail("\(what) est trop long (200 caractères au plus)") }
    return value
}

private func checkAmount(_ amount: Cents) throws {
    if amount <= 0 { throw fail("Le montant doit être strictement positif") }
}

private func cleanNote(_ note: String?) -> String? {
    let value = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return value.isEmpty ? nil : value
}

private func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

/// Ordre alphabetique francais, sans tenir compte de la casse ni des accents.
public func alphabetical(_ a: String, _ b: String) -> Bool {
    a.compare(b, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR")) == .orderedAscending
}

public enum Tags {
    /// "vacances, travaux" : sans doublon (casse ignoree), 30 caracteres, triees.
    public static func clean(_ tags: [String]) throws -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in tags {
            let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
            if tag.isEmpty { continue }
            if tag.count > 30 { throw fail("L'étiquette « \(tag.prefix(30))… » dépasse 30 caractères") }
            if seen.insert(tag.lowercased()).inserted { result.append(tag) }
        }
        return result.stableSorted(by: alphabetical)
    }

    public static func split(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

public struct AccountDraft {
    public var name: String
    public var type: AccountType
    public var initialBalance: Cents
    public var openingDate: Day
    public var includeInAvailable: Bool

    public init(name: String, type: AccountType, initialBalance: Cents, openingDate: Day, includeInAvailable: Bool) {
        self.name = name
        self.type = type
        self.initialBalance = initialBalance
        self.openingDate = openingDate
        self.includeInAvailable = includeInAvailable
    }
}

/// Depense ou revenu ; montant positif saisi, le sens vient du type.
public struct TransactionDraft {
    public var accountId: Int?
    public var date: Day
    public var label: String
    public var amount: Cents
    public var type: TransactionType
    public var status: TransactionStatus
    public var categoryId: Int?
    public var note: String?
    public var tags: [String]

    public init(accountId: Int?, date: Day, label: String, amount: Cents, type: TransactionType,
                status: TransactionStatus = .completed, categoryId: Int? = nil, note: String? = nil, tags: [String] = []) {
        self.accountId = accountId
        self.date = date
        self.label = label
        self.amount = amount
        self.type = type
        self.status = status
        self.categoryId = categoryId
        self.note = note
        self.tags = tags
    }
}

public struct TransferDraft {
    public var fromAccountId: Int?
    public var toAccountId: Int?
    public var date: Day
    public var label: String
    public var amount: Cents
    public var status: TransactionStatus
    public var note: String?

    public init(fromAccountId: Int?, toAccountId: Int?, date: Day, label: String, amount: Cents,
                status: TransactionStatus = .completed, note: String? = nil) {
        self.fromAccountId = fromAccountId
        self.toAccountId = toAccountId
        self.date = date
        self.label = label
        self.amount = amount
        self.status = status
        self.note = note
    }
}

public struct RuleDraft {
    public var accountId: Int?
    public var toAccountId: Int?
    public var type: TransactionType
    public var label: String
    public var amount: Cents
    public var categoryId: Int?
    public var frequency: Frequency
    public var interval: Int
    public var startDate: Day
    public var endDate: Day?
    public var certain: Bool
    public var active: Bool
    public var note: String?
    public var tags: [String]

    public init(accountId: Int?, toAccountId: Int? = nil, type: TransactionType, label: String, amount: Cents,
                categoryId: Int? = nil, frequency: Frequency = .monthly, interval: Int = 1, startDate: Day,
                endDate: Day? = nil, certain: Bool = true, active: Bool = true, note: String? = nil, tags: [String] = []) {
        self.accountId = accountId
        self.toAccountId = toAccountId
        self.type = type
        self.label = label
        self.amount = amount
        self.categoryId = categoryId
        self.frequency = frequency
        self.interval = interval
        self.startDate = startDate
        self.endDate = endDate
        self.certain = certain
        self.active = active
        self.note = note
        self.tags = tags
    }
}

public struct GoalDraft {
    public var name: String
    public var target: Cents
    public var targetDate: Day?
    public var linkedAccountId: Int?
    public var manualSaved: Cents
    public var reserveInAvailable: Bool

    public init(name: String, target: Cents, targetDate: Day? = nil, linkedAccountId: Int? = nil,
                manualSaved: Cents = 0, reserveInAvailable: Bool = false) {
        self.name = name
        self.target = target
        self.targetDate = targetDate
        self.linkedAccountId = linkedAccountId
        self.manualSaved = manualSaved
        self.reserveInAvailable = reserveInAvailable
    }
}

extension FinanceData {
    private func requireAccount(_ id: Int?, _ message: String = "Choisissez un compte") throws -> Int {
        guard let id, accounts.contains(where: { $0.id == id }) else { throw fail(message) }
        return id
    }

    private func index<T: Identifiable>(_ list: [T], _ id: Int, _ message: String) throws -> Int where T.ID == Int {
        guard let i = list.firstIndex(where: { $0.id == id }) else { throw fail(message) }
        return i
    }

    /// Etiquettes existantes, les plus utilisees d'abord.
    public var allTags: [String] {
        var counts: [String: (name: String, n: Int)] = [:]
        for tag in transactions.flatMap(\.tags) + rules.flatMap(\.tags) {
            let known = counts[tag.lowercased()]
            counts[tag.lowercased()] = (known?.name ?? tag, (known?.n ?? 0) + 1)
        }
        return counts.values.sorted { $0.n != $1.n ? $0.n > $1.n : alphabetical($0.name, $1.name) }.map(\.name)
    }

    // MARK: comptes

    @discardableResult
    public mutating func saveAccount(_ d: AccountDraft, id: Int? = nil) throws -> Int {
        let name = try requireLabel(d.name, "Le nom du compte")
        if accounts.contains(where: { $0.id != id && same($0.name, name) }) {
            throw fail("Un compte « \(name) » existe déjà")
        }
        if let id {
            let i = try index(accounts, id, "Compte introuvable")
            accounts[i].name = name
            accounts[i].type = d.type
            accounts[i].initialBalance = d.initialBalance
            accounts[i].openingDate = d.openingDate
            accounts[i].includeInAvailable = d.includeInAvailable
            return id
        }
        let account = Account(id: newId(), name: name, type: d.type, initialBalance: d.initialBalance,
                              openingDate: d.openingDate, includeInAvailable: d.includeInAvailable, archived: false)
        accounts.append(account)
        return account.id
    }

    public mutating func setAccountArchived(_ id: Int, _ archived: Bool) throws {
        accounts[try index(accounts, id, "Compte introuvable")].archived = archived
    }

    /// Seul un compte sans operation ni recurrence peut etre supprime (sinon : l'archiver).
    public mutating func deleteAccount(_ id: Int) throws {
        if transactions.contains(where: { $0.accountId == id || $0.transferAccountId == id })
            || rules.contains(where: { $0.accountId == id || $0.toAccountId == id }) {
            throw fail("Ce compte a des opérations ou des récurrences : archivez-le plutôt (l'historique est conservé)")
        }
        if goals.contains(where: { $0.linkedAccountId == id }) {
            throw fail("Un objectif d'épargne suit ce compte : modifiez ou supprimez d'abord cet objectif")
        }
        accounts.removeAll { $0.id == id }
    }

    // MARK: operations

    @discardableResult
    public mutating func saveTransaction(_ d: TransactionDraft, id: Int? = nil) throws -> Int {
        let account = try requireAccount(d.accountId)
        try checkAmount(d.amount)
        if let c = d.categoryId, !categories.contains(where: { $0.id == c }) { throw fail("Catégorie introuvable") }
        let label = try requireLabel(d.label)
        let tags = try Tags.clean(d.tags)
        let amount = d.type == .expense ? -d.amount : d.amount
        if let id {
            let i = try index(transactions, id, "Opération introuvable")
            if transactions[i].type == .transfer { throw fail("Un virement se modifie comme un virement") }
            transactions[i].accountId = account
            transactions[i].date = d.date
            transactions[i].label = label
            transactions[i].amount = amount
            transactions[i].type = d.type
            transactions[i].status = d.status
            transactions[i].categoryId = d.categoryId
            transactions[i].note = cleanNote(d.note)
            transactions[i].tags = tags
            return id
        }
        let t = Transaction(id: newId(), accountId: account, date: d.date, label: label, amount: amount, type: d.type,
                            status: d.status, categoryId: d.categoryId, note: cleanNote(d.note), tags: tags)
        transactions.append(t)
        return t.id
    }

    private func checked(_ d: TransferDraft) throws -> (from: Int, to: Int, label: String) {
        let from = try requireAccount(d.fromAccountId, "Choisissez le compte à débiter")
        let to = try requireAccount(d.toAccountId, "Choisissez le compte à créditer")
        if from == to { throw fail("Un virement doit relier deux comptes différents") }
        try checkAmount(d.amount)
        return (from, to, try requireLabel(d.label))
    }

    /// Virement interne : deux operations liees, neutre pour le patrimoine.
    public mutating func createTransfer(_ d: TransferDraft, recurring: (ruleId: Int, occurrence: Day)? = nil) throws {
        let c = try checked(d)
        let group = UUID().uuidString.lowercased()
        for (account, other, amount) in [(c.from, c.to, -d.amount), (c.to, c.from, d.amount)] {
            transactions.append(Transaction(
                id: newId(), accountId: account, date: d.date, label: c.label, amount: amount, type: .transfer,
                status: d.status, categoryId: nil, note: cleanNote(d.note), tags: [], transferGroup: group,
                transferAccountId: other, recurringId: recurring?.ruleId, occurrenceDate: recurring?.occurrence))
        }
    }

    public mutating func updateTransfer(group: String, _ d: TransferDraft) throws {
        let legs = transactions.indices.filter { transactions[$0].transferGroup == group }
        guard legs.count == 2 else { throw fail("Virement introuvable") }
        let c = try checked(d)
        for i in legs {
            let debit = transactions[i].amount < 0
            transactions[i].accountId = debit ? c.from : c.to
            transactions[i].transferAccountId = debit ? c.to : c.from
            transactions[i].amount = debit ? -d.amount : d.amount
            transactions[i].date = d.date
            transactions[i].label = c.label
            transactions[i].status = d.status
            transactions[i].note = cleanNote(d.note)
        }
    }

    /// Jambes d'un virement, la debitrice en premier.
    public func transferLegs(group: String) -> [Transaction] {
        transactions.filter { $0.transferGroup == group }.sorted { $0.amount < $1.amount }
    }

    /// Supprime une operation (les deux jambes pour un virement).
    public mutating func deleteTransaction(_ id: Int) {
        guard let t = transactions.first(where: { $0.id == id }) else { return }
        transactions.removeAll { $0.id == id || (t.transferGroup != nil && $0.transferGroup == t.transferGroup) }
    }

    // MARK: recurrences

    @discardableResult
    public mutating func saveRule(_ d: RuleDraft, today: Day, id: Int? = nil) throws -> Int {
        let account = try requireAccount(d.accountId)
        try checkAmount(d.amount)
        if let end = d.endDate, end < d.startDate { throw fail("La dernière échéance précède la première") }
        let interval = d.frequency.isCustom ? d.interval : 1
        if !(1...365).contains(interval) { throw fail("L'intervalle doit être compris entre 1 et 365") }
        let transfer = d.type == .transfer
        let to = transfer ? try requireAccount(d.toAccountId, "Choisissez le compte destinataire") : nil
        if to == account { throw fail("Un virement récurrent nécessite un compte destinataire différent") }
        var rule = RecurringRule(
            id: id ?? 0, accountId: account, toAccountId: to, type: d.type, label: try requireLabel(d.label),
            amount: d.amount, categoryId: transfer ? nil : d.categoryId, frequency: d.frequency, interval: interval,
            startDate: d.startDate, endDate: d.endDate,
            trackedFrom: max(d.startDate, today), // occurrences anterieures a la creation : deja traitees
            certain: d.type == .income ? d.certain : true, active: d.active, note: cleanNote(d.note),
            tags: transfer ? [] : try Tags.clean(d.tags))
        if let id {
            let i = try index(rules, id, "Récurrence introuvable")
            rule.trackedFrom = rules[i].trackedFrom
            rules[i] = rule
        } else {
            rule.id = newId()
            rules.append(rule)
        }
        return rule.id
    }

    /// Arrete une recurrence apres la date donnee (l'historique est conserve).
    public mutating func endRule(_ id: Int, lastDate: Day) throws {
        let i = try index(rules, id, "Récurrence introuvable")
        rules[i].endDate = max(lastDate, rules[i].startDate)
    }

    /// Supprime la regle ; les operations deja validees restent dans l'historique.
    public mutating func deleteRule(_ id: Int) {
        rules.removeAll { $0.id == id }
        for i in transactions.indices where transactions[i].recurringId == id {
            transactions[i].recurringId = nil
            transactions[i].occurrenceDate = nil
        }
    }

    private mutating func materialize(_ ruleId: Int, _ occurrence: Day, date: Day, amount: Cents?,
                                      status: TransactionStatus) throws {
        let rule = rules[try index(rules, ruleId, "Récurrence introuvable")]
        let amount = amount ?? rule.amount
        if rule.occurrences(from: occurrence, to: occurrence).isEmpty {
            throw fail("Cette date n'est pas une occurrence de la récurrence")
        }
        if transactions.contains(where: { $0.recurringId == ruleId && $0.occurrenceDate == occurrence }) {
            throw fail("Cette occurrence a déjà été traitée")
        }
        try checkAmount(amount)
        if rule.type == .transfer {
            try createTransfer(TransferDraft(fromAccountId: rule.accountId, toAccountId: rule.toAccountId, date: date,
                                             label: rule.label, amount: amount, status: status, note: rule.note),
                               recurring: (ruleId, occurrence))
            return
        }
        transactions.append(Transaction(
            id: newId(), accountId: rule.accountId, date: date, label: rule.label,
            amount: rule.type == .expense ? -amount : amount, type: rule.type, status: status,
            categoryId: rule.categoryId, note: rule.note, tags: rule.tags, recurringId: ruleId, occurrenceDate: occurrence))
    }

    /// Valide une occurrence : la date et le montant reels peuvent differer du prevu.
    public mutating func confirmOccurrence(ruleId: Int, occurrence: Day, actualDate: Day, amount: Cents) throws {
        try materialize(ruleId, occurrence, date: actualDate, amount: amount, status: .completed)
    }

    /// Ignore une occurrence : trace annulee, sans effet sur le solde.
    public mutating func skipOccurrence(ruleId: Int, occurrence: Day) throws {
        try materialize(ruleId, occurrence, date: occurrence, amount: nil, status: .cancelled)
    }

    // MARK: categories

    @discardableResult
    public mutating func saveCategory(name: String, parentId: Int?, kind: CategoryKind, id: Int? = nil) throws -> Int {
        let clean = try requireLabel(name, "Le nom de la catégorie")
        if let parentId {
            let parent = categories[try index(categories, parentId, "Catégorie parente introuvable")]
            if parent.parentId != nil { throw fail("Deux niveaux au plus : une sous-catégorie ne peut pas en contenir") }
            if parentId == id { throw fail("Une catégorie ne peut pas être sa propre parente") }
        }
        if categories.contains(where: { $0.parentId == parentId && $0.id != id && same($0.name, clean) }) {
            throw fail("La catégorie « \(clean) » existe déjà à cet endroit")
        }
        if let id {
            let i = try index(categories, id, "Catégorie introuvable")
            if parentId != nil && categories.contains(where: { $0.parentId == id }) {
                throw fail("Cette catégorie a des sous-catégories : elle ne peut pas devenir une sous-catégorie")
            }
            categories[i].name = clean
            categories[i].parentId = parentId
            categories[i].kind = kind
            return id
        }
        let category = Category(id: newId(), parentId: parentId, name: clean, kind: kind, archived: false)
        categories.append(category)
        return category.id
    }

    public func categoryUsage(_ id: Int) -> Int {
        transactions.filter { $0.categoryId == id }.count + rules.filter { $0.categoryId == id }.count
    }

    /// Une categorie utilisee ne se supprime pas : elle s'archive.
    public mutating func deleteCategory(_ id: Int) throws {
        if categories.contains(where: { $0.parentId == id }) {
            throw fail("Supprimez ou déplacez d'abord ses sous-catégories")
        }
        if categoryUsage(id) > 0 { throw fail("Catégorie utilisée par des opérations : archivez-la plutôt") }
        if budgets.contains(where: { $0.categoryId == id }) {
            throw fail("Cette catégorie a un budget : supprimez d'abord le budget")
        }
        categories.removeAll { $0.id == id }
    }

    public mutating func setCategoryArchived(_ id: Int, _ archived: Bool) throws {
        categories[try index(categories, id, "Catégorie introuvable")].archived = archived
    }

    /// "Logement › Loyer"
    public func categoryPath(_ id: Int?) -> String {
        guard let id, let c = categories.first(where: { $0.id == id }) else { return "" }
        let parent = c.parentId.flatMap { p in categories.first { $0.id == p } }
        return parent.map { "\($0.name) › \(c.name)" } ?? c.name
    }

    /// Categories proposees pour une depense ou un revenu, en ordre d'arbre ; garde celle deja choisie.
    public func categoryChoices(income: Bool, keep: Int?) -> [Category] {
        func fits(_ c: Category) -> Bool {
            c.id == keep || (!c.archived && (c.kind == .both || c.kind == (income ? .income : .expense)))
        }
        return categories.filter { $0.parentId == nil }.flatMap { p in
            ([p] + categories.filter { $0.parentId == p.id }).filter(fits)
        }
    }

    // MARK: budgets

    @discardableResult
    public mutating func saveBudget(categoryId: Int?, limit: Cents, reserveInAvailable: Bool, id: Int? = nil) throws -> Int {
        guard let category = categories.first(where: { $0.id == categoryId }) else { throw fail("Choisissez une catégorie") }
        if category.kind == .income { throw fail("Un budget porte sur une catégorie de dépenses") }
        if limit <= 0 { throw fail("Le montant du budget doit être strictement positif") }
        if budgets.contains(where: { $0.active && $0.categoryId == category.id && $0.id != id }) {
            throw fail("Cette catégorie a déjà un budget")
        }
        if let id {
            let i = try index(budgets, id, "Budget introuvable")
            budgets[i].categoryId = category.id
            budgets[i].limit = limit
            budgets[i].reserveInAvailable = reserveInAvailable
            return id
        }
        let budget = Budget(id: newId(), categoryId: category.id, limit: limit, reserveInAvailable: reserveInAvailable,
                            active: true)
        budgets.append(budget)
        return budget.id
    }

    public mutating func deleteBudget(_ id: Int) {
        budgets.removeAll { $0.id == id }
    }

    // MARK: objectifs

    @discardableResult
    public mutating func saveGoal(_ d: GoalDraft, id: Int? = nil) throws -> Int {
        let name = try requireLabel(d.name, "Le nom de l'objectif")
        if d.target <= 0 { throw fail("Le montant visé doit être strictement positif") }
        if d.manualSaved < 0 { throw fail("Le montant épargné ne peut pas être négatif") }
        if let account = d.linkedAccountId { _ = try requireAccount(account, "Compte introuvable") }
        var goal = SavingsGoal(id: id ?? 0, name: name, target: d.target, targetDate: d.targetDate,
                               linkedAccountId: d.linkedAccountId, manualSaved: d.manualSaved,
                               reserveInAvailable: d.reserveInAvailable, archived: false)
        if let id {
            let i = try index(goals, id, "Objectif introuvable")
            goal.archived = goals[i].archived
            goals[i] = goal
        } else {
            goal.id = newId()
            goals.append(goal)
        }
        return goal.id
    }

    /// Ajoute (ou retire, si negatif) un montant a un objectif suivi a la main.
    public mutating func addContribution(goalId: Int, amount: Cents) throws {
        let i = try index(goals, goalId, "Objectif introuvable")
        if goals[i].linkedAccountId != nil {
            throw fail("Cet objectif suit le solde d'un compte : enregistrez plutôt un virement vers ce compte")
        }
        if goals[i].manualSaved + amount < 0 { throw fail("Le montant épargné ne peut pas devenir négatif") }
        goals[i].manualSaved += amount
    }

    public mutating func setGoalArchived(_ id: Int, _ archived: Bool) throws {
        goals[try index(goals, id, "Objectif introuvable")].archived = archived
    }

    public mutating func deleteGoal(_ id: Int) {
        goals.removeAll { $0.id == id }
    }
}
