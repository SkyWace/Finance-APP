import Foundation

/// Montants en CENTIMES entiers : jamais de nombre a virgule pour un calcul.
public typealias Cents = Int

public enum Money {
    /// Au-dela, le site (nombres JavaScript) ne serait plus exact : montant refuse.
    static let limit = 9_007_199_254_740_991

    /// Lit un montant saisi en francais ("1 234,56", "-12.5", "12 €") ; nil si illisible.
    public static func parse(_ text: String) -> Cents? {
        var s = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "€"
        }))
        var negative = false
        if let first = s.first, first == "-" || first == "+" {
            negative = first == "-"
            s.removeFirst()
        }
        let parts = s.replacingOccurrences(of: ",", with: ".").split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), !parts[0].isEmpty,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let whole = Int(parts[0]), whole <= limit / 100 - 1 else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 2, let hundredths = Int((fraction + "00").prefix(2)) else { return nil }
        let cents = whole * 100 + hundredths
        return negative ? -cents : cents
    }

    /// "1 234,56 €" (signe moins si negatif), espaces insecables.
    public static func format(_ cents: Cents) -> String {
        let digits = Array(String(abs(cents) / 100))
        var whole = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 {
                whole.append("\u{202F}")
            }
            whole.append(c)
        }
        return (cents < 0 ? "-" : "") + whole + "," + twoDigits(abs(cents) % 100) + "\u{A0}€"
    }

    /// "+1 234,56 €" : le signe est toujours ecrit (jamais la couleur seule).
    public static func formatSigned(_ cents: Cents) -> String {
        (cents > 0 ? "+" : "") + format(cents)
    }

    /// Valeur a modifier dans un champ : "1234,56".
    public static func editable(_ cents: Cents) -> String {
        (cents < 0 ? "-" : "") + "\(abs(cents) / 100)," + twoDigits(abs(cents) % 100)
    }

    private static func twoDigits(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// Division entiere arrondie au plus proche, egalite vers le pair (HALF_EVEN), comme le desktop.
    public static func divideHalfEven(_ numerator: Int, _ denominator: Int) -> Int {
        precondition(denominator != 0, "Division par zero")
        let sign = numerator.signum() * denominator.signum()
        let (q, r) = abs(numerator).quotientAndRemainder(dividingBy: abs(denominator))
        let d = abs(denominator)
        return sign * (r * 2 > d || (r * 2 == d && q % 2 == 1) ? q + 1 : q)
    }

    /// Comme Money.divide du desktop : 4 decimales de centime, puis le centime (HALF_EVEN deux fois).
    public static func divide(_ cents: Cents, by divisor: Int) -> Cents {
        divideHalfEven(divideHalfEven(cents * 10_000, divisor), 10_000)
    }

    /// "43,4 %", depuis des dixiemes de %.
    public static func percent(permille: Int) -> String {
        "\(permille < 0 ? "-" : "")\(abs(permille) / 10),\(abs(permille) % 10)\u{A0}%"
    }
}

extension Sequence {
    /// Tri stable garanti : a egalite, l'ordre d'origine est garde (comme le site).
    func stableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            less(a.element, b.element) || (!less(b.element, a.element) && a.offset < b.offset)
        }.map(\.element)
    }
}
