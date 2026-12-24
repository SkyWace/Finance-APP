import FinanceCore
import SwiftUI

/// Montant : signe ecrit en toutes lettres si demande, jamais la couleur seule.
struct MoneyText: View {
    @Environment(Store.self) private var store
    let cents: Cents
    var signed = false
    var tone = false

    var body: some View {
        Text(store.money(cents, signed: signed))
            .monospacedDigit()
            .foregroundColor(!tone || cents == 0 ? nil : cents < 0 ? Palette.negative : Palette.positive)
            .lineLimit(1)
    }
}

struct Badge: View {
    let text: String
    var color = Palette.muted

    init(_ text: String, _ color: Color = Palette.muted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: .capsule)
            .fixedSize()
    }
}

/// Texte d'explication, sous une carte ou une section.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Palette.muted)
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.surface, in: .rect(cornerRadius: 18))
    }
}

/// Chiffre cle : titre, montant, precision.
struct Tile: View {
    let title: String
    let cents: Cents
    var signed = false
    var tone = false
    var color: Color?
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Palette.muted).lineLimit(2)
            Spacer(minLength: 0) // montants alignes meme si un titre voisin prend deux lignes
            MoneyText(cents: cents, signed: signed, tone: tone)
                .font(.title2.weight(.semibold))
                .minimumScaleFactor(0.6)
                .foregroundStyle(color ?? .primary)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Palette.surface, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct Tiles<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) { content }
    }
}

/// Ligne d'operation : date, libelle, detail, montant.
struct OperationRow<Badges: View>: View {
    let day: Day?
    let label: String
    let detail: String
    let cents: Cents
    @ViewBuilder var badges: Badges

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let day {
                Text(day.short).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted).fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label).lineLimit(2)
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(2)
                }
                HStack(spacing: 6) { badges }
            }
            Spacer(minLength: 8)
            MoneyText(cents: cents, signed: true, tone: true).fontWeight(.medium).fixedSize()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension OperationRow where Badges == EmptyView {
    init(day: Day?, label: String, detail: String, cents: Cents) {
        self.init(day: day, label: label, detail: detail, cents: cents) { EmptyView() }
    }
}

struct ProgressLine: View {
    let permille: Int
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(min(1000, max(0, permille))), total: 1000).tint(color)
            Text(Money.percent(permille: permille)).font(.subheadline).monospacedDigit().foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

extension BudgetStatus {
    var color: Color {
        switch self {
        case .ok: Palette.positive
        case .warning: Palette.warning
        case .reached: Palette.accentText
        case .exceeded: Palette.negative
        }
    }
}

/// Liste aux couleurs du theme.
struct ThemedList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        List {
            Group { content }.listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }
}

/// Page de cartes qui defile ; largeur bornee pour rester lisible sur un grand iPad.
struct CardPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 12) { content }
                .padding(16)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
    }
}

/// Question posee avant une action qui efface ou arrete quelque chose.
struct Confirmation {
    let title: String
    let message: String
    let button: String
    let action: () -> Void
}

extension View {
    func confirmation(_ item: Binding<Confirmation?>) -> some View {
        alert(item.wrappedValue?.title ?? "", isPresented: Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } },
              presenting: item.wrappedValue) { c in
            Button(c.button, role: .destructive, action: c.action)
            Button("Annuler", role: .cancel) {}
        } message: { Text($0.message) }
    }

    /// Erreur d'un formulaire.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Action impossible", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {
            Button("OK") {}
        } message: { Text(message.wrappedValue ?? "") }
    }
}
