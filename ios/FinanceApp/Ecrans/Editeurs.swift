import FinanceCore
import SwiftUI

/// Toutes les feuilles de saisie de l'application.
enum Editor: Hashable, Identifiable {
    case newOperation(TransactionType)
    case operation(Transaction)
    case account(Account?, savings: Bool = false)
    case rule(RecurringRule?)
    case confirm(PlannedItem, ruleId: Int)
    case category(Category?, parentId: Int?)
    case budget(Budget?)
    case goal(SavingsGoal?)
    case contribution(SavingsGoal)

    var id: Self { self }
}

extension View {
    func editor(_ item: Binding<Editor?>) -> some View {
        sheet(item: item) { editor in
            switch editor {
            case .newOperation(let type): OperationEditor(existing: nil, type: type)
            case .operation(let t): OperationEditor(existing: t, type: t.type)
            case .account(let a, let savings): AccountEditor(existing: a, savings: savings)
            case .rule(let r): RuleEditor(existing: r)
            case .confirm(let item, let rule): OccurrenceEditor(item: item, ruleId: rule)
            case .category(let c, let parent): CategoryEditor(existing: c, parentId: parent)
            case .budget(let b): BudgetEditor(existing: b)
            case .goal(let g): GoalEditor(existing: g)
            case .contribution(let g): ContributionEditor(goal: g)
            }
        }
    }
}

// MARK: operation

/// Un virement existant s'ouvre en mode virement : ses deux jambes sont modifiees ensemble.
private struct OperationEditor: View {
    let existing: Transaction?
    @State var type: TransactionType

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var label = ""
    @State private var accountId: Int?
    @State private var toAccountId: Int?
    @State private var day = Day.today
    @State private var categoryId: Int?
    @State private var status = TransactionStatus.completed
    @State private var statusTouched = false
    @State private var tags = ""
    @State private var note = ""
    @State private var loaded = false
    @State private var ask: Confirmation?

    private var transfer: Bool { type == .transfer }

    var body: some View {
        EditorForm(title: existing != nil ? (transfer ? "Modifier le virement" : "Modifier l'opération")
            : transfer ? "Nouveau virement" : "Nouvelle opération", save: save) {
            Section {
                if existing?.type != .transfer {
                    Picker("Type", selection: $type) {
                        ForEach(TransactionType.allCases.filter { existing == nil || $0 != .transfer }, id: \.self) {
                            Text($0.label).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                AmountRow(label: "Montant", text: $amount)
                TextRow(label: "Libellé", text: $label, prompt: transfer ? "Ex. Épargne mensuelle" : "Ex. Carrefour")
                if !transfer {
                    CategoryPicker(selection: $categoryId, income: type == .income)
                }
            }
            Section {
                AccountPicker(label: transfer ? "Depuis le compte" : "Compte", selection: $accountId)
                if transfer {
                    AccountPicker(label: "Vers le compte", selection: $toAccountId, exclude: accountId)
                }
                DayRow(label: "Date", day: $day)
                Picker("Statut", selection: Binding { status } set: { status = $0; statusTouched = true }) {
                    ForEach(TransactionStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section {
                if !transfer {
                    TagsRow(text: $tags)
                }
                TextField("Commentaire", text: $note, axis: .vertical).lineLimit(1...5)
            }
            if let existing {
                Section {
                    Button("Supprimer", role: .destructive) {
                        ask = Confirmation(title: "Supprimer ?", message: transfer
                            ? "Ce virement (ses deux opérations) sera définitivement supprimé."
                            : "Cette opération sera définitivement supprimée.", button: "Supprimer") {
                            store.perform { $0.deleteTransaction(existing.id) }
                            dismiss()
                        }
                    }
                }
            }
        }
        .confirmation($ask)
        .onChange(of: day) {
            // Une operation datee dans le futur est "prevue" par defaut.
            if loaded && !statusTouched {
                status = day > store.today ? .planned : .completed
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        defer { loaded = true }
        day = store.today
        accountId = store.data.accounts.first { !$0.archived }?.id
        guard let t = existing else { return }
        let legs = t.transferGroup.map(store.data.transferLegs) ?? []
        accountId = legs.first?.accountId ?? t.accountId
        toAccountId = legs.last?.accountId
        amount = Money.editable(abs(t.amount))
        label = t.label
        day = t.date
        categoryId = t.categoryId
        status = t.status
        statusTouched = true
        tags = t.tags.joined(separator: ", ")
        note = t.note ?? ""
    }

    private func save() throws {
        let cents = try parsedAmount(amount)
        try store.change { d in
            if transfer {
                let draft = TransferDraft(fromAccountId: accountId, toAccountId: toAccountId, date: day, label: label,
                                          amount: cents, status: status, note: note)
                if let group = existing?.transferGroup {
                    try d.updateTransfer(group: group, draft)
                } else {
                    try d.createTransfer(draft)
                }
            } else {
                try d.saveTransaction(TransactionDraft(accountId: accountId, date: day, label: label, amount: cents, type: type,
                                                       status: status, categoryId: categoryId, note: note, tags: Tags.split(tags)),
                                      id: existing?.id)
            }
        }
    }
}

// MARK: compte

private struct AccountEditor: View {
    let existing: Account?
    let savings: Bool

    @Environment(Store.self) private var store
    @State private var name: String
    @State private var type: AccountType
    @State private var balance: String
    @State private var opening: Day
    @State private var include: Bool

    init(existing: Account?, savings: Bool) {
        self.existing = existing
        self.savings = savings
        let type = existing?.type ?? (savings ? .livretA : .checking)
        _name = State(initialValue: existing?.name ?? "")
        _type = State(initialValue: type)
        _balance = State(initialValue: existing.map { Money.editable($0.initialBalance) } ?? "")
        _opening = State(initialValue: existing?.openingDate ?? .today)
        _include = State(initialValue: existing?.includeInAvailable ?? type.includedByDefault)
    }

    var body: some View {
        EditorForm(title: existing != nil ? "Modifier le compte" : savings ? "Ajouter une épargne" : "Nouveau compte") {
            let cents = balance.isEmpty ? 0 : try parsedAmount(balance, allowNegative: true)
            try store.change {
                try $0.saveAccount(AccountDraft(name: name, type: type, initialBalance: cents, openingDate: opening,
                                                includeInAvailable: include), id: existing?.id)
            }
        } fields: {
            Section {
                TextRow(label: "Nom", text: $name, prompt: savings ? "Ex. Livret A" : "Ex. Compte courant")
                Picker("Type", selection: $type) {
                    ForEach(AccountType.allCases.filter { !savings || $0.group == .savings }, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.navigationLink)
                AmountRow(label: existing == nil ? "Solde actuel" : "Solde initial", text: $balance, allowNegative: true)
                DayRow(label: existing == nil ? "Solde au" : "Date d'ouverture", day: $opening)
            }
            Section {
                Toggle("Inclus dans le disponible réel et les prévisions", isOn: $include)
            } footer: {
                Text("En général : comptes courants et espèces, pas l'épargne.")
            }
        }
        .onChange(of: type) {
            if existing == nil {
                include = type.includedByDefault
            }
        }
    }
}

// MARK: recurrence

private struct RuleEditor: View {
    let existing: RecurringRule?

    @Environment(Store.self) private var store
    @State private var type: TransactionType
    @State private var accountId: Int?
    @State private var toAccountId: Int?
    @State private var label: String
    @State private var amount: String
    @State private var categoryId: Int?
    @State private var frequency: Frequency
    @State private var interval: Int
    @State private var start: Day
    @State private var end: Day?
    @State private var certain: Bool
    @State private var active: Bool
    @State private var note: String
    @State private var tags: String

    init(existing r: RecurringRule?) {
        existing = r
        _type = State(initialValue: r?.type ?? .expense)
        _accountId = State(initialValue: r?.accountId)
        _toAccountId = State(initialValue: r?.toAccountId)
        _label = State(initialValue: r?.label ?? "")
        _amount = State(initialValue: r.map { Money.editable($0.amount) } ?? "")
        _categoryId = State(initialValue: r?.categoryId)
        _frequency = State(initialValue: r?.frequency ?? .monthly)
        _interval = State(initialValue: r?.interval ?? 1)
        _start = State(initialValue: r?.startDate ?? .today)
        _end = State(initialValue: r?.endDate)
        _certain = State(initialValue: r?.certain ?? true)
        _active = State(initialValue: r?.active ?? true)
        _note = State(initialValue: r?.note ?? "")
        _tags = State(initialValue: r?.tags.joined(separator: ", ") ?? "")
    }

    private var transfer: Bool { type == .transfer }

    var body: some View {
        EditorForm(title: existing != nil ? "Modifier la récurrence" : "Nouvelle récurrence") {
            let cents = try parsedAmount(amount)
            try store.change {
                try $0.saveRule(RuleDraft(accountId: accountId, toAccountId: toAccountId, type: type, label: label,
                                          amount: cents, categoryId: categoryId, frequency: frequency, interval: interval,
                                          startDate: start, endDate: end, certain: certain, active: active, note: note,
                                          tags: Tags.split(tags)), today: store.today, id: existing?.id)
            }
        } fields: {
            Section {
                Picker("Type", selection: $type) {
                    ForEach(TransactionType.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                AmountRow(label: "Montant", text: $amount)
                TextRow(label: "Libellé", text: $label, prompt: "Ex. Loyer")
                if !transfer {
                    CategoryPicker(selection: $categoryId, income: type == .income)
                }
                AccountPicker(label: transfer ? "Depuis le compte" : "Compte", selection: $accountId)
                if transfer {
                    AccountPicker(label: "Vers le compte", selection: $toAccountId, exclude: accountId)
                }
            }
            Section {
                Picker("Fréquence", selection: $frequency) {
                    ForEach(Frequency.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if frequency.isCustom {
                    Stepper("N = \(interval)", value: $interval, in: 1...365)
                }
                DayRow(label: "Première échéance", day: $start)
                OptionalDayRow(toggle: "S'arrête à une date", label: "Dernière échéance", day: $end, initial: max(start, store.today))
            }
            Section {
                if type == .income {
                    Toggle("Revenu assez certain pour être compté dans le disponible réel", isOn: $certain)
                }
                Toggle("Récurrence active", isOn: $active)
                if !transfer {
                    TagsRow(text: $tags)
                }
                TextField("Commentaire", text: $note, axis: .vertical).lineLimit(1...5)
            }
        }
        .onAppear {
            if existing == nil && accountId == nil {
                accountId = store.data.accounts.first { !$0.archived }?.id
            }
        }
    }
}

// MARK: validation d'une occurrence

private struct OccurrenceEditor: View {
    let item: PlannedItem
    let ruleId: Int

    @Environment(Store.self) private var store
    @State private var day: Day
    @State private var amount: String

    init(item: PlannedItem, ruleId: Int) {
        self.item = item
        self.ruleId = ruleId
        _day = State(initialValue: max(item.date, .today))
        _amount = State(initialValue: Money.editable(abs(item.amount)))
    }

    var body: some View {
        EditorForm(title: item.label, action: "Valider") {
            let cents = try parsedAmount(amount)
            try store.change { try $0.confirmOccurrence(ruleId: ruleId, occurrence: item.date, actualDate: day, amount: cents) }
        } fields: {
            Section {
                DayRow(label: "Date réelle", day: $day)
                AmountRow(label: "Montant réel", text: $amount)
            } footer: {
                Text("Échéance prévue le \(item.date.long). Indiquez la date et le montant réels.")
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: categorie, budget, objectif

private struct CategoryEditor: View {
    let existing: Category?

    @Environment(Store.self) private var store
    @State private var name: String
    @State private var parentId: Int?
    @State private var kind: CategoryKind

    init(existing: Category?, parentId: Int?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _parentId = State(initialValue: existing?.parentId ?? parentId)
        _kind = State(initialValue: existing?.kind ?? .expense)
    }

    var body: some View {
        EditorForm(title: existing == nil ? "Nouvelle catégorie" : "Modifier la catégorie") {
            try store.change { try $0.saveCategory(name: name, parentId: parentId, kind: kind, id: existing?.id) }
        } fields: {
            TextRow(label: "Nom", text: $name)
            Picker("Dans", selection: $parentId) {
                Text("Catégorie principale").tag(Int?.none)
                ForEach(store.data.categories.filter { $0.parentId == nil && $0.id != existing?.id }) {
                    Text($0.name).tag(Int?.some($0.id))
                }
            }
            Picker("Usage", selection: $kind) {
                ForEach(CategoryKind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        }
    }
}

private struct BudgetEditor: View {
    let existing: Budget?

    @Environment(Store.self) private var store
    @State private var categoryId: Int?
    @State private var limit: String
    @State private var reserve: Bool

    init(existing: Budget?) {
        self.existing = existing
        _categoryId = State(initialValue: existing?.categoryId)
        _limit = State(initialValue: existing.map { Money.editable($0.limit) } ?? "")
        _reserve = State(initialValue: existing?.reserveInAvailable ?? true)
    }

    var body: some View {
        EditorForm(title: existing == nil ? "Nouveau budget" : "Modifier le budget") {
            let cents = try parsedAmount(limit)
            try store.change {
                try $0.saveBudget(categoryId: categoryId, limit: cents, reserveInAvailable: reserve, id: existing?.id)
            }
        } fields: {
            Section {
                CategoryPicker(selection: $categoryId, income: false, empty: "Choisir")
                AmountRow(label: "Plafond mensuel", text: $limit)
            } footer: {
                Text("Le budget couvre aussi les sous-catégories : « Alimentation » compte « Courses ».")
            }
            Section {
                Toggle("Réserver le reste dans le disponible réel", isOn: $reserve)
            } footer: {
                Text("Ce qu'il reste à dépenser ce mois-ci (au prorata des jours) est mis de côté, sans compter deux fois les dépenses déjà prévues.")
            }
        }
    }
}

private struct GoalEditor: View {
    let existing: SavingsGoal?

    @Environment(Store.self) private var store
    @State private var name: String
    @State private var target: String
    @State private var date: Day?
    @State private var accountId: Int?
    @State private var saved: String
    @State private var reserve: Bool

    init(existing: SavingsGoal?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _target = State(initialValue: existing.map { Money.editable($0.target) } ?? "")
        _date = State(initialValue: existing?.targetDate)
        _accountId = State(initialValue: existing?.linkedAccountId)
        _saved = State(initialValue: existing.map { Money.editable($0.manualSaved) } ?? "")
        _reserve = State(initialValue: existing?.reserveInAvailable ?? false)
    }

    var body: some View {
        EditorForm(title: existing == nil ? "Nouvel objectif" : "Modifier l'objectif") {
            let cents = try parsedAmount(target)
            let already = accountId != nil ? existing?.manualSaved ?? 0
                : saved.isEmpty ? 0 : try parsedAmount(saved, allowNegative: true)
            try store.change {
                try $0.saveGoal(GoalDraft(name: name, target: cents, targetDate: date, linkedAccountId: accountId,
                                          manualSaved: already, reserveInAvailable: reserve), id: existing?.id)
            }
        } fields: {
            Section {
                TextRow(label: "Nom", text: $name, prompt: "Ex. Vacances")
                AmountRow(label: "Montant visé", text: $target)
                OptionalDayRow(toggle: "Avec une échéance", label: "Échéance", day: $date, initial: store.today.plus(months: 12))
            }
            Section {
                AccountPicker(label: "Épargne suivie", selection: $accountId, empty: "À la main")
                if accountId == nil {
                    AmountRow(label: "Déjà épargné", text: $saved)
                }
            } footer: {
                Text("Lié à un compte (ex. un livret dédié), l'objectif suit son solde.")
            }
            Section {
                Toggle("Réserver chaque mois l'effort nécessaire dans le disponible réel", isOn: $reserve)
            } footer: {
                Text("À laisser décoché si un virement récurrent alimente déjà l'objectif : il est déjà déduit du disponible.")
            }
        }
    }
}

private struct ContributionEditor: View {
    let goal: SavingsGoal

    @Environment(Store.self) private var store
    @State private var amount = ""
    @State private var withdraw = false

    var body: some View {
        EditorForm(title: goal.name) {
            let cents = try parsedAmount(amount)
            try store.change { try $0.addContribution(goalId: goal.id, amount: withdraw ? -cents : cents) }
        } fields: {
            Picker("Sens", selection: $withdraw) {
                Text("Verser").tag(false)
                Text("Retirer").tag(true)
            }
            .pickerStyle(.segmented)
            AmountRow(label: "Montant", text: $amount)
        }
        .presentationDetents([.medium])
    }
}
