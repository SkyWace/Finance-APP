import Foundation

// Donnees d'un profil : exactement le format du site (web/src/domain/types.ts), pour que les
// sauvegardes passent de l'un a l'autre et a l'application desktop. Ne pas renommer un champ.

/// Champ facultatif ecrit `null` quand il est vide : le site distingue `null` d'un champ absent.
@propertyWrapper
public struct Nullable<Value: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    public var wrappedValue: Value?

    public init(wrappedValue: Value?) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        wrappedValue = c.decodeNil() ? nil : try c.decode(Value.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let wrappedValue {
            try c.encode(wrappedValue)
        } else {
            try c.encodeNil()
        }
    }
}

extension KeyedDecodingContainer {
    public func decode<V>(_ type: Nullable<V>.Type, forKey key: Key) throws -> Nullable<V> {
        try decodeIfPresent(type, forKey: key) ?? Nullable(wrappedValue: nil)
    }
}

// MARK: comptes

public enum AccountGroup: String, Sendable {
    case current, savings, cash, other
}

public enum AccountType: String, Codable, CaseIterable, Sendable {
    case checking = "CHECKING", joint = "JOINT", cash = "CASH", prepaidCard = "PREPAID_CARD"
    case livretA = "LIVRET_A", ldds = "LDDS", lep = "LEP", livretJeune = "LIVRET_JEUNE", cel = "CEL"
    case passbook = "PASSBOOK", savings = "SAVINGS", pel = "PEL", lifeInsurance = "LIFE_INSURANCE"
    case pea = "PEA", per = "PER", employeeSavings = "EMPLOYEE_SAVINGS", securities = "SECURITIES"
    case crypto = "CRYPTO", other = "OTHER"

    public var label: String {
        switch self {
        case .checking: return "Compte courant"
        case .joint: return "Compte joint"
        case .cash: return "Espèces"
        case .prepaidCard: return "Carte prépayée"
        case .livretA: return "Livret A"
        case .ldds: return "LDDS (développement durable et solidaire)"
        case .lep: return "LEP (épargne populaire)"
        case .livretJeune: return "Livret Jeune"
        case .cel: return "CEL (compte épargne logement)"
        case .passbook: return "Livret bancaire"
        case .savings: return "Compte épargne"
        case .pel: return "PEL (plan épargne logement)"
        case .lifeInsurance: return "Assurance-vie"
        case .pea: return "PEA (plan d'épargne en actions)"
        case .per: return "PER (plan d'épargne retraite)"
        case .employeeSavings: return "Épargne salariale (PEE, PERCOL…)"
        case .securities: return "Compte-titres"
        case .crypto: return "Crypto-actifs"
        case .other: return "Autre"
        }
    }

    public var group: AccountGroup {
        switch self {
        case .checking, .joint: return .current
        case .cash, .prepaidCard: return .cash
        case .other: return .other
        default: return .savings
        }
    }

    /// Inclus dans le disponible reel a la creation.
    public var includedByDefault: Bool { group == .current || group == .cash }
}

public struct Account: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var type: AccountType
    public var initialBalance: Cents
    public var openingDate: Day
    public var includeInAvailable: Bool
    public var archived: Bool
    public var color: String?
}

// MARK: categories

public enum CategoryKind: String, Codable, CaseIterable, Sendable {
    case expense = "EXPENSE", income = "INCOME", both = "BOTH"

    public var label: String {
        switch self {
        case .expense: return "Dépenses"
        case .income: return "Revenus"
        case .both: return "Dépenses et revenus"
        }
    }
}

public struct Category: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    @Nullable public var parentId: Int?
    public var name: String
    public var kind: CategoryKind
    public var archived: Bool
    /// Identifiant stable des categories par defaut (meme renommees).
    public var code: String?
}

// MARK: operations

public enum TransactionType: String, Codable, CaseIterable, Sendable {
    case expense = "EXPENSE", income = "INCOME", transfer = "TRANSFER"

    public var label: String {
        switch self {
        case .expense: return "Dépense"
        case .income: return "Revenu"
        case .transfer: return "Virement"
        }
    }
}

public enum TransactionStatus: String, Codable, CaseIterable, Sendable {
    case planned = "PLANNED", pending = "PENDING", completed = "COMPLETED", cancelled = "CANCELLED"

    public var label: String {
        switch self {
        case .planned: return "Prévu"
        case .pending: return "En attente"
        case .completed: return "Effectué"
        case .cancelled: return "Annulé"
        }
    }

    /// Effectue et en attente : comptes dans le solde.
    public var countsInBalance: Bool { self == .pending || self == .completed }
}

/// Montant signe : negatif pour une depense ou la jambe debitrice d'un virement.
/// Un virement = deux operations liees par `transferGroup`.
public struct Transaction: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var accountId: Int
    public var date: Day
    public var label: String
    public var amount: Cents
    public var type: TransactionType
    public var status: TransactionStatus
    @Nullable public var categoryId: Int?
    public var note: String?
    public var tags: [String]
    public var transferGroup: String?
    public var transferAccountId: Int?
    /// Occurrence de recurrence dont l'operation est issue.
    public var recurringId: Int?
    public var occurrenceDate: Day?
}

extension Transaction {
    enum CodingKeys: String, CodingKey {
        case id, accountId, date, label, amount, type, status, categoryId, note, tags, transferGroup
        case transferAccountId, recurringId, occurrenceDate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        accountId = try c.decode(Int.self, forKey: .accountId)
        date = try c.decode(Day.self, forKey: .date)
        label = try c.decode(String.self, forKey: .label)
        amount = try c.decode(Int.self, forKey: .amount)
        type = try c.decode(TransactionType.self, forKey: .type)
        status = try c.decode(TransactionStatus.self, forKey: .status)
        _categoryId = try c.decode(Nullable<Int>.self, forKey: .categoryId)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? [] // absent des anciennes versions
        transferGroup = try c.decodeIfPresent(String.self, forKey: .transferGroup)
        transferAccountId = try c.decodeIfPresent(Int.self, forKey: .transferAccountId)
        recurringId = try c.decodeIfPresent(Int.self, forKey: .recurringId)
        occurrenceDate = try c.decodeIfPresent(Day.self, forKey: .occurrenceDate)
    }
}

// MARK: recurrences

public enum Frequency: String, Codable, CaseIterable, Sendable {
    case weekly = "WEEKLY", biweekly = "BIWEEKLY", monthly = "MONTHLY", quarterly = "QUARTERLY", yearly = "YEARLY"
    case everyNDays = "EVERY_N_DAYS", everyNWeeks = "EVERY_N_WEEKS", everyNMonths = "EVERY_N_MONTHS"

    public var label: String {
        switch self {
        case .weekly: return "Hebdomadaire"
        case .biweekly: return "Toutes les deux semaines"
        case .monthly: return "Mensuelle"
        case .quarterly: return "Trimestrielle"
        case .yearly: return "Annuelle"
        case .everyNDays: return "Tous les N jours"
        case .everyNWeeks: return "Toutes les N semaines"
        case .everyNMonths: return "Tous les N mois"
        }
    }
}

/// Regle recurrente : ses occurrences sont calculees, jamais stockees ; seules les occurrences
/// validees ou ignorees deviennent des operations.
public struct RecurringRule: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var accountId: Int
    public var toAccountId: Int?
    public var type: TransactionType
    public var label: String
    /// Toujours positif ; le sens est donne par le type.
    public var amount: Cents
    @Nullable public var categoryId: Int?
    public var frequency: Frequency
    public var interval: Int
    public var startDate: Day
    public var endDate: Day?
    /// Les occurrences anterieures sont reputees traitees.
    public var trackedFrom: Day
    /// Revenu assez certain pour etre compte dans le disponible reel.
    public var certain: Bool
    public var active: Bool
    public var note: String?
    public var tags: [String]
}

extension RecurringRule {
    enum CodingKeys: String, CodingKey {
        case id, accountId, toAccountId, type, label, amount, categoryId, frequency, interval, startDate, endDate
        case trackedFrom, certain, active, note, tags
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        accountId = try c.decode(Int.self, forKey: .accountId)
        toAccountId = try c.decodeIfPresent(Int.self, forKey: .toAccountId)
        type = try c.decode(TransactionType.self, forKey: .type)
        label = try c.decode(String.self, forKey: .label)
        amount = try c.decode(Int.self, forKey: .amount)
        _categoryId = try c.decode(Nullable<Int>.self, forKey: .categoryId)
        frequency = try c.decode(Frequency.self, forKey: .frequency)
        interval = try c.decode(Int.self, forKey: .interval)
        startDate = try c.decode(Day.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(Day.self, forKey: .endDate)
        trackedFrom = try c.decode(Day.self, forKey: .trackedFrom)
        certain = try c.decode(Bool.self, forKey: .certain)
        active = try c.decode(Bool.self, forKey: .active)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }
}

// MARK: budgets, objectifs, reglages

/// Plafond mensuel d'une categorie de depenses (sous-categories comprises).
public struct Budget: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var categoryId: Int
    public var limit: Cents
    public var reserveInAvailable: Bool
    public var active: Bool
}

public struct SavingsGoal: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var target: Cents
    public var targetDate: Day?
    /// Compte dont le solde represente l'epargne ; absent = montant tenu a la main.
    public var linkedAccountId: Int?
    public var manualSaved: Cents
    public var reserveInAvailable: Bool
    public var archived: Bool
}

public enum HorizonType: String, Codable, CaseIterable, Sendable {
    case endOfWeek = "END_OF_WEEK", nextPayday = "NEXT_PAYDAY", endOfMonth = "END_OF_MONTH", customDate = "CUSTOM_DATE"

    public var label: String {
        switch self {
        case .endOfWeek: return "Fin de semaine"
        case .nextPayday: return "Prochaine paie"
        case .endOfMonth: return "Fin du mois"
        case .customDate: return "Date personnalisée"
        }
    }
}

public struct Settings: Codable, Hashable, Sendable {
    public var defaultHorizon: HorizonType = .endOfMonth
    public var includeCertainIncome = true
    /// 0 : jamais.
    public var autoLockMinutes = 5
    public var privacy = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Settings()
        defaultHorizon = try c.decodeIfPresent(HorizonType.self, forKey: .defaultHorizon) ?? base.defaultHorizon
        includeCertainIncome = try c.decodeIfPresent(Bool.self, forKey: .includeCertainIncome) ?? base.includeCertainIncome
        autoLockMinutes = try c.decodeIfPresent(Int.self, forKey: .autoLockMinutes) ?? base.autoLockMinutes
        privacy = try c.decodeIfPresent(Bool.self, forKey: .privacy) ?? base.privacy
    }
}

/// Toutes les donnees d'un profil, chiffrees ensemble.
public struct FinanceData: Codable, Hashable, Sendable {
    public var version = 1
    public var nextId = 1
    public var settings = Settings()
    public var accounts: [Account] = []
    public var categories: [Category] = []
    public var transactions: [Transaction] = []
    public var rules: [RecurringRule] = []
    public var budgets: [Budget] = []
    public var goals: [SavingsGoal] = []

    /// Nouveau profil : reglages par defaut et categories usuelles (comme le desktop).
    public init() {
        for (name, kind, code, children) in FinanceData.defaultCategories {
            let parent = newId()
            categories.append(Category(id: parent, parentId: nil, name: name, kind: kind, archived: false, code: code))
            for (child, childCode) in children {
                categories.append(Category(id: newId(), parentId: parent, name: child, kind: kind, archived: false,
                                           code: "\(code).\(childCode)"))
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        guard version == 1 else {
            throw BusinessError("Ces données viennent d'une version plus récente de FinanceApp : mettez l'application à jour")
        }
        nextId = try c.decode(Int.self, forKey: .nextId)
        settings = try c.decode(Settings.self, forKey: .settings)
        accounts = try c.decode([Account].self, forKey: .accounts)
        categories = try c.decode([Category].self, forKey: .categories)
        transactions = try c.decode([Transaction].self, forKey: .transactions)
        rules = try c.decode([RecurringRule].self, forKey: .rules)
        budgets = try c.decodeIfPresent([Budget].self, forKey: .budgets) ?? [] // absents des anciennes versions
        goals = try c.decodeIfPresent([SavingsGoal].self, forKey: .goals) ?? []
    }

    mutating func newId() -> Int {
        defer { nextId += 1 }
        return nextId
    }

    private static let defaultCategories: [(String, CategoryKind, String, [(String, String)])] = [
        ("Logement", .expense, "HOUSING", [("Loyer", "RENT"), ("Électricité", "ELECTRICITY"), ("Gaz", "GAS"),
                                           ("Eau", "WATER"), ("Internet", "INTERNET")]),
        ("Transport", .expense, "TRANSPORT", [("Carburant", "FUEL"), ("Assurance", "INSURANCE"),
                                              ("Entretien", "MAINTENANCE"), ("Péage", "TOLL"), ("Parking", "PARKING"),
                                              ("Crédit véhicule", "CAR_LOAN")]),
        ("Alimentation", .expense, "FOOD", [("Courses", "GROCERIES"), ("Restaurant", "RESTAURANT"),
                                            ("Fast-food", "FAST_FOOD")]),
        ("Abonnements", .expense, "SUBSCRIPTIONS", [("Streaming", "STREAMING"), ("Musique", "MUSIC"),
                                                    ("Téléphone", "PHONE"), ("Sport", "SPORT")]),
        ("Loisirs", .expense, "LEISURE", []),
        ("Santé", .expense, "HEALTH", []),
        ("Shopping", .expense, "SHOPPING", []),
        ("Épargne", .both, "SAVINGS", []),
        ("Revenus", .income, "INCOME", [("Salaire", "SALARY"), ("Remboursement", "REFUND"),
                                        ("Autres revenus", "OTHER_INCOME")]),
        ("Autres", .both, "OTHER", []),
    ]
}

/// Erreur de saisie : son message est montre tel quel a l'utilisateur.
public struct BusinessError: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
