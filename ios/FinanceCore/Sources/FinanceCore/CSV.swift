import Foundation

public enum CSV {
    public struct Row: Equatable, Sendable {
        public var date: Day
        public var label: String
        public var amount: Cents
    }

    public struct ParseResult: Sendable {
        public var rows: [Row] = []
        /// Lignes ignorees, avec leur numero et la raison.
        public var rejected: [(line: Int, reason: String)] = []
    }

    /// Une cellule commencant par = + - @ est prefixee d'une apostrophe (injection de formules).
    private static func cell(_ value: String) -> String {
        var v = value
        if let first = v.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) {
            let digits = v.hasPrefix("-") ? v.dropFirst() : v[...]
            if !(digits.first?.isASCII == true && digits.first?.isNumber == true) {
                v = "'" + v
            }
        }
        let quote = v.unicodeScalars.contains { ";\"\n\r".unicodeScalars.contains($0) }
        return quote ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
    }

    /// Point-virgule, UTF-8 avec BOM : s'ouvre directement dans Excel, Numbers ou LibreOffice.
    public static func export(_ data: FinanceData, _ rows: [Transaction]) -> String {
        let names = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let header = ["Date", "Compte", "Libellé", "Montant", "Type", "Statut", "Catégorie", "Étiquettes", "Commentaire"]
        let lines = rows.map { t -> [String] in
            let category = t.type == .transfer
                ? "Virement \(t.amount < 0 ? "vers" : "depuis") \(t.transferAccountId.flatMap { names[$0] } ?? "")"
                : data.categoryPath(t.categoryId)
            return [t.date.numeric, names[t.accountId] ?? "", t.label, Money.editable(t.amount), t.type.label,
                    t.status.label, category, t.tags.joined(separator: ", "), t.note ?? ""]
        }
        return "\u{FEFF}" + ([header] + lines).map { $0.map(cell).joined(separator: ";") + "\r\n" }.joined()
    }

    /// Texte d'un fichier : UTF-8, sinon Windows-1252 (frequent dans les releves bancaires).
    public static func decode(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
    }

    private static func splitLine(_ line: String, _ separator: Character) -> [String] {
        var out: [String] = []
        var current = ""
        var quoted = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if quoted {
                if ch == "\"" && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else if ch == "\"" {
                    quoted = false
                } else {
                    current.append(ch)
                }
            } else if ch == "\"" {
                quoted = true
            } else if ch == separator {
                out.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        out.append(current)
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func parseDate(_ text: String) -> Day? {
        if let iso = Day(text) { return iso }
        let p = text.split(whereSeparator: { "/.-".contains($0) })
        guard p.count == 3, p[0].count <= 2, p[1].count <= 2, p[2].count == 4,
              let d = Int(p[0]), let m = Int(p[1]), let y = Int(p[2]) else { return nil }
        return Day(year: y, month: m, day: d)
    }

    /// Releve simple : colonnes Date ; Libelle ; Montant (ou Debit ; Credit). En-tete reconnu a
    /// ses noms de colonnes ; separateur ; ou ,.
    public static func parse(_ text: String) -> ParseResult {
        let lines = text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var result = ParseResult()
        guard let first = lines.first else { return result }
        let separator: Character = first.filter { $0 == ";" }.count >= first.filter { $0 == "," }.count ? ";" : ","
        let header = splitLine(first, separator)
            .map { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
        func find(_ names: String...) -> Int? {
            header.firstIndex { h in names.contains { h.contains($0) } }
        }
        var date = 0, label: Int? = 1, amount: Int? = 2, debit: Int?, credit: Int?, start = 0
        if let found = find("date") {
            date = found
            label = find("libelle", "label", "description", "intitule", "operation")
            amount = find("montant", "amount")
            debit = find("debit")
            credit = find("credit")
            start = 1
        }
        for i in lines.indices.dropFirst(start) {
            let cols = splitLine(lines[i], separator)
            func col(_ index: Int?) -> String { index.flatMap { cols.indices.contains($0) ? cols[$0] : nil } ?? "" }
            guard let d = parseDate(col(date)) else {
                result.rejected.append((i + 1, "date illisible"))
                continue
            }
            var value: Cents?
            if !col(amount).isEmpty {
                value = Money.parse(col(amount))
            } else if debit != nil || credit != nil {
                let dv = col(debit).isEmpty ? 0 : Money.parse(col(debit))
                let cv = col(credit).isEmpty ? 0 : Money.parse(col(credit))
                value = dv.flatMap { d in cv.map { $0 - abs(d) } }
            }
            guard let value, value != 0 else {
                result.rejected.append((i + 1, "montant illisible ou nul"))
                continue
            }
            guard !col(label).isEmpty else {
                result.rejected.append((i + 1, "libellé vide"))
                continue
            }
            result.rows.append(Row(date: d, label: String(col(label).prefix(200)), amount: value))
        }
        return result
    }

    /// Ligne deja presente : meme compte, date, montant et libelle.
    public static func isDuplicate(_ data: FinanceData, accountId: Int, _ row: Row) -> Bool {
        let label = row.label.lowercased()
        return data.transactions.contains {
            $0.accountId == accountId && $0.date == row.date && $0.amount == row.amount && $0.label.lowercased() == label
        }
    }
}
