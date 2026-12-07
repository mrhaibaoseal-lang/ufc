import SwiftUI
import UniformTypeIdentifiers

// 預言家備份：把所有預測與已解鎖徽章存成一個 JSON 檔（用分享面板存到「檔案」或傳給自己），
// 換手機或重裝 App 後再從檔案匯入。匯入是「合併」，不會洗掉現有資料。

struct PicksBackup: Codable {
    static let formatId = "ufc-fightcard-picks"
    static let currentVersion = 1

    var format = PicksBackup.formatId
    var version = PicksBackup.currentVersion
    var exportedAt = Date()
    var appVersion = Bundle.main.versionText
    var picks: [Pick]
    var badges: [String: Date]

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    enum ImportError: LocalizedError {
        case notBackup, newerVersion, unreadable
        var errorDescription: String? {
            switch self {
            case .notBackup: return "這不是 UFC FightCard 的預言家備份檔。"
            case .newerVersion: return "這份備份來自較新版的 App，請先更新 App 再匯入。"
            case .unreadable: return "讀不到這個檔案。"
            }
        }
    }

    static func parse(_ data: Data) throws -> PicksBackup {
        // 先只看格式欄位，免得內容格式不同時錯誤訊息很怪
        struct Head: Decodable { var format: String?; var version: Int? }
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.format == formatId else { throw ImportError.notBackup }
        if (head.version ?? 1) > currentVersion { throw ImportError.newerVersion }
        guard let b = try? decoder().decode(PicksBackup.self, from: data) else { throw ImportError.notBackup }
        return b
    }
}

/// 匯入結果
struct PicksImportResult {
    var added = 0, updated = 0, kept = 0, badgesAdded = 0
    var text: String {
        "新增 \(added) 筆、更新 \(updated) 筆預測（\(kept) 筆已經是最新）" + (badgesAdded > 0 ? "，補回 \(badgesAdded) 個徽章" : "")
    }
}

/// ShareLink 用：點下去才編碼成檔案
struct PicksBackupFile: Transferable {
    let backup: PicksBackup
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let data = try PicksBackup.encoder().encode(item.backup)
            let dir = FileManager.default.temporaryDirectory
            let url = dir.appendingPathComponent(item.name)
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

extension PicksStore {
    /// 合併：沒有的新增；兩邊都有時，已結算的勝過待結算，其餘取較新的那筆。永遠不會把已結算的蓋回待結算。
    func merge(_ list: [Pick]) -> PicksImportResult {
        var r = PicksImportResult()
        var next = picks
        for p in list {
            guard let cur = next[p.id] else { next[p.id] = p; r.added += 1; continue }
            let curDone = cur.outcome != .pending, newDone = p.outcome != .pending
            let takeNew: Bool
            if curDone != newDone { takeNew = newDone }
            else if curDone { takeNew = (p.gradedAt ?? .distantPast) > (cur.gradedAt ?? .distantPast) }
            else { takeNew = p.madeAt > cur.madeAt }
            if takeNew, p != cur { next[p.id] = p; r.updated += 1 } else { r.kept += 1 }
        }
        replaceAll(next)
        return r
    }
}

// MARK: - 畫面

/// 戰績頁裡的「備份與還原」區塊
struct PicksBackupSection: View {
    @EnvironmentObject var picks: PicksStore
    @EnvironmentObject var badges: BadgeStore
    @State private var importing = false
    @State private var message: String?

    private var fileName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.timeZone = TW.zone
        return "UFC-FightCard-picks-\(f.string(from: Date())).json"
    }

    var body: some View {
        Section {
            ShareLink(item: PicksBackupFile(backup: PicksBackup(picks: Array(picks.picks.values), badges: badges.unlocked), name: fileName),
                      preview: SharePreview(fileName)) {
                Label("匯出備份（\(picks.picks.count) 筆預測）", systemImage: "square.and.arrow.up")
            }
            .disabled(picks.picks.isEmpty)
            Button { importing = true } label: {
                Label("從備份檔匯入", systemImage: "square.and.arrow.down")
            }
            // 只掛在這一列上，免得 Section 的每一列都各自開一個（SwiftUI 會把修飾子套用到每個子列）
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                handle(result)
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("好") {}
            }
        } header: {
            Text("備份與還原")
        } footer: {
            Text("備份是一個 JSON 檔，匯出時選「儲存到檔案」或傳給自己。換手機後在這裡匯入即可，匯入會跟現有資料合併，不會覆蓋已結算的結果。")
        }
        .listRowBackground(Color.octCard)
    }

    private func handle(_ result: Result<URL, Error>) {
        switch result {
        case .failure:
            message = PicksBackup.ImportError.unreadable.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                guard let data = try? Data(contentsOf: url) else { throw PicksBackup.ImportError.unreadable }
                let b = try PicksBackup.parse(data)
                var r = picks.merge(b.picks)
                r.badgesAdded = badges.merge(b.badges)
                message = "匯入完成：" + r.text
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
