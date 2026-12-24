import Foundation

/// Date civile, sans heure ni fuseau : un simple numero de jour depuis le 1er janvier 1970.
/// Dans les fichiers : "AAAA-MM-JJ", comme le site et l'application desktop.
public struct Day: Hashable, Comparable, Codable, Sendable {
    public let epochDay: Int

    public init(epochDay: Int) {
        self.epochDay = epochDay
    }

    /// nil si la date n'existe pas (ex. 31 fevrier).
    public init?(year: Int, month: Int, day: Int) {
        guard (0...9999).contains(year), (1...12).contains(month), day >= 1,
              day <= Day.daysInMonth(year: year, month: month) else { return nil }
        self.init(checkedYear: year, month: month, day: day)
    }

    /// "AAAA-MM-JJ"
    public init?(_ iso: String) {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              iso.utf8.allSatisfy({ $0 == 45 || (48...57).contains($0) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// Jour courant sur l'appareil (heure locale).
    public init(_ date: Date, calendar: Calendar = Day.localCalendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(checkedYear: c.year!, month: c.month!, day: c.day!)
    }

    public static var today: Day { Day(Date()) }

    /// Calendrier gregorien, meme si l'appareil en affiche un autre.
    public static let localCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .autoupdatingCurrent
        return c
    }()

    /// Midi, heure locale : pour les champs de date et les graphiques.
    public var date: Date {
        let (y, m, d) = parts
        return Day.localCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    // Algorithme "days from civil" (H. Hinnant), valable pour tout le calendrier gregorien.
    private init(checkedYear year: Int, month: Int, day: Int) {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        epochDay = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    public var parts: (year: Int, month: Int, day: Int) {
        let z = epochDay + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 4, 6, 9, 11: return 30
        case 2: return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        default: return 31
        }
    }

    public static func < (a: Day, b: Day) -> Bool { a.epochDay < b.epochDay }

    public func plus(days: Int) -> Day { Day(epochDay: epochDay + days) }

    /// Ajoute des mois en ramenant au dernier jour si besoin (31 janv. + 1 mois = 28/29 fevr.).
    public func plus(months: Int) -> Day {
        let (y, m, d) = parts
        let index = y * 12 + (m - 1) + months
        let ny = Int((Double(index) / 12).rounded(.down))
        let nm = index - ny * 12 + 1
        return Day(checkedYear: ny, month: nm, day: min(d, Day.daysInMonth(year: ny, month: nm)))
    }

    public func days(until other: Day) -> Int { other.epochDay - epochDay }

    /// Mois entiers ecoules (comme ChronoUnit.MONTHS.between).
    public func months(until other: Day) -> Int {
        let a = parts, b = other.parts
        var months = (b.year - a.year) * 12 + (b.month - a.month)
        if months > 0 && b.day < a.day {
            months -= 1
        } else if months < 0 && b.day > a.day {
            months += 1
        }
        return months
    }

    /// Numero de mois : deux dates du meme mois ont le meme.
    public var monthIndex: Int {
        let (y, m, _) = parts
        return y * 12 + (m - 1)
    }

    public var startOfMonth: Day {
        let (y, m, _) = parts
        return Day(checkedYear: y, month: m, day: 1)
    }

    public var endOfMonth: Day {
        let (y, m, _) = parts
        return Day(checkedYear: y, month: m, day: Day.daysInMonth(year: y, month: m))
    }

    /// Dimanche de la semaine en cours (ce jour meme si c'est dimanche).
    public var endOfWeek: Day {
        let weekday = ((epochDay + 4) % 7 + 7) % 7 // 0 = dimanche ; le 1er janvier 1970 etait un jeudi
        return plus(days: weekday == 0 ? 0 : 7 - weekday)
    }

    // MARK: fichiers et affichage

    private static func pad(_ n: Int, _ width: Int = 2) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    public var iso: String {
        let (y, m, d) = parts
        return "\(Day.pad(y, 4))-\(Day.pad(m))-\(Day.pad(d))"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = Day(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Date illisible : \(text)")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }

    private static let months = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
                                 "septembre", "octobre", "novembre", "décembre"]

    /// "03/10/2026"
    public var numeric: String {
        let (y, m, d) = parts
        return "\(Day.pad(d))/\(Day.pad(m))/\(y)"
    }

    /// "03/10"
    public var short: String {
        let (_, m, d) = parts
        return "\(Day.pad(d))/\(Day.pad(m))"
    }

    /// "3 octobre 2026"
    public var long: String {
        let (y, m, d) = parts
        return "\(d) \(Day.months[m - 1]) \(y)"
    }

    /// "octobre 2026"
    public var longMonth: String {
        let (y, m, _) = parts
        return "\(Day.months[m - 1]) \(y)"
    }
}
