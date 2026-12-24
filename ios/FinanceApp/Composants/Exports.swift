import CoreTransferable
import FinanceCore
import UniformTypeIdentifiers

/// Fichiers remis a la feuille de partage : ecrits au moment du partage, effaces au verrouillage.
enum Exports {
    private static let folder = URL.temporaryDirectory.appending(path: "Exports")

    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    static func write(_ name: String, _ data: Data) throws -> SentTransferredFile {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return SentTransferredFile(url)
    }
}

struct BackupFile: Transferable {
    let name: String
    let make: @MainActor @Sendable () throws -> Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            try Exports.write(file.name, try await file.make())
        }
    }
}

struct CSVFile: Transferable {
    let name: String
    let data: FinanceData
    let rows: [Transaction]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            try Exports.write(file.name, Data(CSV.export(file.data, file.rows).utf8))
        }
    }
}
