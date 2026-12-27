import Foundation

/// 历史会话可导出的三种格式。
enum SessionExportFormat: String, CaseIterable {
    case har
    case json
    case zip

    var fileExtension: String { rawValue }

    var menuTitle: String {
        switch self {
        case .har: return "HAR"
        case .json: return "JSON"
        case .zip: return "ZIP"
        }
    }

    /// SF Symbol 名（菜单图标）
    var iconName: String {
        switch self {
        case .har: return "doc.text"
        case .json: return "curlybraces"
        case .zip: return "doc.zipper"
        }
    }
}

/// 把一个 CaptureSession 导出为 HAR / JSON / ZIP（纯 Foundation，可在命令行单测）。
enum SessionExport {

    static func data(for session: CaptureSession, format: SessionExportFormat) -> Data {
        switch format {
        case .har: return harData(for: session)
        case .json: return jsonData(for: session)
        case .zip: return zipData(for: session)
        }
    }

    static func data(for sessions: [CaptureSession], format: SessionExportFormat) -> Data {
        switch format {
        case .har: return harData(for: sessions)
        case .json: return jsonData(for: sessions)
        case .zip: return zipData(for: sessions)
        }
    }

    static func suggestedFilename(for session: CaptureSession, format: SessionExportFormat) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "MitmCat-\(formatter.string(from: session.startedAt)).\(format.fileExtension)"
    }

    /// 写到临时目录，返回可交给 UIActivityViewController 的 URL。
    static func temporaryFile(for session: CaptureSession, format: SessionExportFormat) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(suggestedFilename(for: session, format: format))
        do {
            try data(for: session, format: format).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// 所有会话的临时导出文件（MitmCat-all-yyyyMMdd-HHmmss.<ext>）。
    static func temporaryFile(for sessions: [CaptureSession], format: SessionExportFormat) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "MitmCat-all-\(formatter.string(from: Date())).\(format.fileExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data(for: sessions, format: format).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - HAR 1.2

    static func harData(for session: CaptureSession) -> Data {
        harDocument(entries: session.captures.reversed().map { harEntry(for: $0) })
    }

    /// 所有会话合并为一个 HAR：entries 按解析时间升序。
    static func harData(for sessions: [CaptureSession]) -> Data {
        let all = sessions.flatMap { $0.captures }
        let sorted = all.sorted { ($0.parsedDate ?? .distantPast) < ($1.parsedDate ?? .distantPast) }
        return harDocument(entries: sorted.map { harEntry(for: $0) })
    }

    private static func harDocument(entries: [[String: Any]]) -> Data {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let log: [String: Any] = [
            "version": "1.2",
            "creator": [
                "name": "MitmCat",
                "version": version,
            ],
            "entries": entries,
        ]
        let root: [String: Any] = ["log": log]
        return (try? JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )) ?? Data()
    }

    private static func harEntry(for capture: Capture) -> [String: Any] {
        var request: [String: Any] = [
            "method": capture.method,
            "url": capture.fullURL,
            "httpVersion": "HTTP/1.1",
            "cookies": harCookies(headerValues(named: "Cookie", in: capture.reqHeaders), firstOnly: false),
            "headers": harHeaders(capture.reqHeaders),
            "queryString": harQueryItems(urlString: capture.fullURL),
            "headersSize": -1,
            "bodySize": capture.reqSize,
        ]
        if !capture.reqPreview.isEmpty {
            request["postData"] = [
                "mimeType": capture.requestContentType ?? "application/octet-stream",
                "text": capture.reqPreview,
            ]
        }
        let response: [String: Any] = [
            "status": capture.status,
            "statusText": HTTPURLResponse.localizedString(forStatusCode: capture.status),
            "httpVersion": "HTTP/1.1",
            "cookies": harCookies(headerValues(named: "Set-Cookie", in: capture.respHeaders), firstOnly: true),
            "headers": harHeaders(capture.respHeaders),
            "content": [
                "size": capture.respSize,
                "mimeType": capture.responseContentType ?? "",
                "text": capture.respPreview,
            ],
            "redirectURL": "",
            "headersSize": -1,
            "bodySize": capture.respSize,
        ]
        var entry: [String: Any] = [
            "startedDateTime": harDateString(capture.parsedDate ?? Date()),
            "time": capture.durationMs,
            "request": request,
            "response": response,
            "cache": [String: Any](),
            "timings": [
                "send": 0,
                "wait": capture.durationMs,
                "receive": 0,
            ] as [String: Any],
        ]
        if let error = capture.error, !error.isEmpty {
            entry["_error"] = error
        }
        return entry
    }

    private static let harDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static func harDateString(_ date: Date) -> String {
        harDateFormatter.string(from: date)
    }

    private static func harHeaders(_ headers: [String: [String]]) -> [[String: String]] {
        var out: [[String: String]] = []
        let keys = headers.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        for key in keys {
            for value in headers[key] ?? [] {
                out.append(["name": key, "value": value])
            }
        }
        return out
    }

    private static func headerValues(named name: String, in headers: [String: [String]]) -> [String] {
        let target = name.lowercased()
        for (key, values) in headers where key.lowercased() == target {
            return values
        }
        return []
    }

    private static func harCookies(_ headerValues: [String], firstOnly: Bool) -> [[String: String]] {
        var cookies: [[String: String]] = []
        for line in headerValues {
            if firstOnly {
                // Set-Cookie 只有第一段是 name=value，后面是 Path/HttpOnly 等属性
                let head = line.split(separator: ";").first.map(String.init) ?? line
                let parts = head.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 {
                    cookies.append(["name": parts[0], "value": parts[1]])
                }
            } else {
                // Cookie 头一行里用 ; 分隔多个 cookie
                for part in line.split(separator: ";") {
                    let pieces = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                    if pieces.count == 2 {
                        cookies.append(["name": pieces[0], "value": pieces[1]])
                    }
                }
            }
        }
        return cookies
    }

    private static func harQueryItems(urlString: String) -> [[String: String]] {
        guard let components = URLComponents(string: urlString), let items = components.queryItems else { return [] }
        return items.map { ["name": $0.name, "value": $0.value ?? ""] }
    }

    // MARK: - JSON

    static func jsonData(for session: CaptureSession) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(session)) ?? Data()
    }

    /// 所有会话的 JSON 数组（CaptureSession[]）。
    static func jsonData(for sessions: [CaptureSession]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(sessions)) ?? Data()
    }

    // MARK: - ZIP

    static func zipData(for session: CaptureSession) -> Data {
        var zip = SimpleZipWriter()
        zip.addFile(name: "session.har", contents: harData(for: session))
        zip.addFile(name: "session.json", contents: jsonData(for: session))
        zip.addFile(name: "README.txt", contents: Data(readme(for: session).utf8))
        return zip.finalized()
    }

    /// 所有会话 ZIP：合并 HAR + 全部会话 JSON + 每个会话单独的 HAR。
    static func zipData(for sessions: [CaptureSession]) -> Data {
        var zip = SimpleZipWriter()
        zip.addFile(name: "all-sessions.har", contents: harData(for: sessions))
        zip.addFile(name: "sessions.json", contents: jsonData(for: sessions))
        for (index, session) in sessions.enumerated() {
            let name = String(format: "sessions/%02d-%@", index + 1, suggestedFilename(for: session, format: .har))
            zip.addFile(name: name, contents: harData(for: session))
        }
        zip.addFile(name: "README.txt", contents: Data(readme(for: sessions).utf8))
        return zip.finalized()
    }

    private static func readme(for session: CaptureSession) -> String {
        let formatter = ISO8601DateFormatter()
        var lines: [String] = []
        lines.append("MitmCat session export")
        lines.append("session id: \(session.id.uuidString)")
        lines.append("started: \(formatter.string(from: session.startedAt))")
        if let ended = session.endedAt {
            lines.append("ended: \(formatter.string(from: ended))")
        }
        lines.append("requests: \(session.requestCount)")
        lines.append("errors: \(session.errorCount)")
        lines.append("total bytes: \(session.totalBytes)")
        lines.append("")
        lines.append("session.har  - HAR 1.2 archive of this session")
        lines.append("session.json - MitmCat session JSON (CaptureSession)")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func readme(for sessions: [CaptureSession]) -> String {
        let formatter = ISO8601DateFormatter()
        let requests = sessions.reduce(0) { $0 + $1.requestCount }
        let errors = sessions.reduce(0) { $0 + $1.errorCount }
        var lines: [String] = []
        lines.append("MitmCat all-sessions export")
        lines.append("sessions: \(sessions.count)")
        lines.append("requests: \(requests)")
        lines.append("errors: \(errors)")
        lines.append("exported: \(formatter.string(from: Date()))")
        lines.append("")
        lines.append("all-sessions.har   - merged HAR 1.2 of every session (sorted by time)")
        lines.append("sessions.json      - MitmCat JSON array of all sessions")
        lines.append("sessions/NN-*.har  - per-session HAR, newest first")
        return lines.joined(separator: "\n") + "\n"
    }
}

/// 最小 ZIP 写入器：只做 stored（不压缩），足够打包几个文本文件。
struct SimpleZipWriter {
    private struct Entry {
        let name: Data
        let crc32: UInt32
        let size: UInt32
        let offset: UInt32
        let dosTime: UInt16
        let dosDate: UInt16
    }

    private var buffer = Data()
    private var entries: [Entry] = []

    mutating func addFile(name: String, contents: Data, modified: Date = Date()) {
        let nameBytes = Data(name.utf8)
        let crc = ZipCRC32.checksum(contents)
        let size = UInt32(truncatingIfNeeded: contents.count)
        let offset = UInt32(truncatingIfNeeded: buffer.count)
        let dos = SimpleZipWriter.dosDateTime(modified)

        buffer.appendLE(UInt32(0x04034b50)) // local file header signature
        buffer.appendLE(UInt16(20))         // version needed to extract
        buffer.appendLE(UInt16(0x0800))     // bit 11: UTF-8 file name
        buffer.appendLE(UInt16(0))          // compression method: stored
        buffer.appendLE(dos.time)
        buffer.appendLE(dos.date)
        buffer.appendLE(crc)
        buffer.appendLE(size)               // compressed size
        buffer.appendLE(size)               // uncompressed size
        buffer.appendLE(UInt16(nameBytes.count))
        buffer.appendLE(UInt16(0))          // extra field length
        buffer.append(nameBytes)
        buffer.append(contents)

        entries.append(Entry(
            name: nameBytes, crc32: crc, size: size, offset: offset,
            dosTime: dos.time, dosDate: dos.date
        ))
    }

    func finalized() -> Data {
        var out = buffer
        let centralOffset = UInt32(truncatingIfNeeded: out.count)
        for entry in entries {
            out.appendLE(UInt32(0x02014b50)) // central directory header
            out.appendLE(UInt16(20))         // version made by
            out.appendLE(UInt16(20))         // version needed to extract
            out.appendLE(UInt16(0x0800))     // UTF-8 file name
            out.appendLE(UInt16(0))          // compression: stored
            out.appendLE(entry.dosTime)
            out.appendLE(entry.dosDate)
            out.appendLE(entry.crc32)
            out.appendLE(entry.size)
            out.appendLE(entry.size)
            out.appendLE(UInt16(entry.name.count))
            out.appendLE(UInt16(0))          // extra field length
            out.appendLE(UInt16(0))          // file comment length
            out.appendLE(UInt16(0))          // disk number start
            out.appendLE(UInt16(0))          // internal attributes
            out.appendLE(UInt32(0))          // external attributes
            out.appendLE(entry.offset)
            out.append(entry.name)
        }
        let centralSize = UInt32(truncatingIfNeeded: out.count) - centralOffset
        out.appendLE(UInt32(0x06054b50))     // end of central directory
        out.appendLE(UInt16(0))              // disk number
        out.appendLE(UInt16(0))              // disk with central directory
        out.appendLE(UInt16(entries.count))  // entries on this disk
        out.appendLE(UInt16(entries.count))  // total entries
        out.appendLE(centralSize)
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))              // comment length
        return out
    }

    private static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        let comps = Calendar(identifier: .gregorian).dateComponents(in: TimeZone.current, from: date)
        let year = max(1980, min(2107, comps.year ?? 1980))
        let month = max(1, min(12, comps.month ?? 1))
        let day = max(1, min(31, comps.day ?? 1))
        let hour = max(0, min(23, comps.hour ?? 0))
        let minute = max(0, min(59, comps.minute ?? 0))
        let second = max(0, min(59, comps.second ?? 0))
        let time = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dateBytes = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (time, dateBytes)
    }
}

enum ZipCRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? (0xEDB88320 ^ (value >> 1)) : (value >> 1)
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
