import FinanceCore
import SwiftUI

/// Feuille de saisie : Annuler / Enregistrer. Une saisie refusee garde la feuille ouverte.
struct EditorForm<Fields: View>: View {
    let title: String
    var action = "Enregistrer"
    let save: () throws -> Void
    @ViewBuilder let fields: Fields

    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group { fields }.listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CancelButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action) {
                        do {
                            try save()
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
            .errorAlert($error)
        }
        .interactiveDismissDisabled() // pas de saisie perdue sur un glissement
    }
}

/// Une croix : « Annuler » en toutes lettres coupait le titre des feuilles sur iPhone.
struct CancelButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: { Label("Annuler", systemImage: "xmark").labelStyle(.iconOnly) }
    }
}

extension View {
    /// Sans ce type, iOS remplace le clavier par « Utiliser un mot de passe securise ? » des qu'il voit
    /// deux champs secrets : il en inventerait un, range dans le trousseau, que personne n'aurait lu.
    /// Il n'existe pas de reglage officiel ; `.oneTimeCode` est le seul type qui ecarte cette proposition.
    func newMasterPassword() -> some View { textContentType(.oneTimeCode) }
}

func parsedAmount(_ text: String, allowNegative: Bool = false) throws -> Cents {
    guard let value = Money.parse(text), allowNegative || value > 0 else {
        throw BusinessError(allowNegative ? "Montant invalide (ex. 1250,30)" : "Le montant doit être un nombre positif (ex. 12,50)")
    }
    return value
}

struct TextRow: View {
    let label: String
    @Binding var text: String
    var prompt = ""

    var body: some View {
        LabeledContent(label) {
            TextField(label, text: $text, prompt: Text(prompt)).multilineTextAlignment(.trailing)
        }
    }
}

struct AmountRow: View {
    let label: String
    @Binding var text: String
    var allowNegative = false

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                TextField(label, text: $text, prompt: Text("0,00"))
                    .keyboardType(allowNegative ? .numbersAndPunctuation : .decimalPad) // le pave decimal n'a pas de signe moins
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                Text("€").foregroundStyle(Palette.muted)
            }
        }
    }
}

struct DayRow: View {
    let label: String
    @Binding var day: Day
    var from: Day?

    var body: some View {
        let binding = Binding { day.date } set: { day = Day($0) }
        if let from {
            DatePicker(label, selection: binding, in: from.date..., displayedComponents: .date)
        } else {
            DatePicker(label, selection: binding, displayedComponents: .date)
        }
    }
}

/// Date facultative.
struct OptionalDayRow: View {
    let toggle: String
    let label: String
    @Binding var day: Day?
    let initial: Day

    var body: some View {
        Toggle(toggle, isOn: Binding { day != nil } set: { day = $0 ? initial : nil })
        if day != nil {
            DayRow(label: label, day: Binding { day ?? initial } set: { day = $0 })
        }
    }
}

struct AccountPicker: View {
    @Environment(Store.self) private var store
    let label: String
    @Binding var selection: Int?
    var exclude: Int?
    /// Libelle du choix vide ; absent : un compte est obligatoire.
    var empty: String?

    var body: some View {
        Picker(label, selection: $selection) {
            if empty != nil || selection == nil {
                Text(empty ?? "Choisir").tag(Int?.none)
            }
            ForEach(store.data.accounts.filter { (!$0.archived || $0.id == selection) && $0.id != exclude }) {
                Text($0.name).tag(Int?.some($0.id))
            }
        }
    }
}

struct CategoryPicker: View {
    @Environment(Store.self) private var store
    @Binding var selection: Int?
    /// nil : toutes les categories (filtre).
    let income: Bool?
    var empty = "Aucune"

    var body: some View {
        let data = store.data
        let choices = income.map { data.categoryChoices(income: $0, keep: selection) }
            ?? data.categories.filter { $0.parentId == nil }.flatMap { p in [p] + data.categories.filter { $0.parentId == p.id } }
        Picker("Catégorie", selection: $selection) {
            Text(empty).tag(Int?.none)
            ForEach(choices) { Text(data.categoryPath($0.id)).tag(Int?.some($0.id)) }
        }
        .pickerStyle(.navigationLink) // longue liste
    }
}

struct TagsRow: View {
    @Environment(Store.self) private var store
    @Binding var text: String

    var body: some View {
        TextRow(label: "Étiquettes", text: $text, prompt: "vacances, travaux")
        let used = Set(Tags.split(text).map { $0.lowercased() })
        let known = store.data.allTags.filter { !used.contains($0.lowercased()) }
        if !known.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(known.prefix(12), id: \.self) { tag in
                        Button(tag) { text = (Tags.split(text) + [tag]).joined(separator: ", ") }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
        }
    }
}
