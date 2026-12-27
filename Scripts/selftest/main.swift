import Foundation

// SessionExport self-test (macOS CLI):
//   swiftc MitmCat/Capture.swift MitmCat/CaptureHistory.swift MitmCat/SessionExport.swift \
//          Scripts/selftest/main.swift -o /tmp/selftest && /tmp/selftest

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if condition { print("ok - \(message)") } else { failures += 1; print("FAIL - \(message)") }
}

let c1 = Capture(
    id: 1,
    time: "2026-12-27T10:00:00.123Z",
    method: "GET",
    scheme: "https",
    host: "example.com",
    path: "/api/items?x=1&y=two&flag",
    status: 200,
    durationMs: 120,
    reqSize: 0,
    respSize: 12,
    reqHeaders: ["Accept": ["*/*"], "Cookie": ["sid=abc; theme=dark"]],
    respHeaders: ["Content-Type": ["application/json"], "Set-Cookie": ["sid=xyz; Path=/; HttpOnly"]],
    reqPreview: "",
    respPreview: "{\"ok\":true}",
    error: nil
)

let c2 = Capture(
    id: 2,
    time: "2026-12-27T10:00:02.500Z",
    method: "POST",
    scheme: "https",
    host: "api.example.com",
    path: "/v1/login",
    status: 0,
    durationMs: 55,
    reqSize: 21,
    respSize: 0,
    reqHeaders: ["Content-Type": ["application/json"]],
    respHeaders: [:],
    reqPreview: "{\"user\":\"alice\"}",
    respPreview: "",
    error: "connection reset"
)

let session = CaptureSession(
    id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
    startedAt: Date(timeIntervalSince1970: 1798375200),
    endedAt: nil,
    captures: [c2, c1] // 新→旧，与 CaptureStore 一致
)

// ---------- HAR ----------
let harData = SessionExport.harData(for: session)
check(!harData.isEmpty, "HAR data non-empty")
let harObj = (try? JSONSerialization.jsonObject(with: harData)) as? [String: Any] ?? [:]
let log = harObj["log"] as? [String: Any] ?? [:]
check(log["version"] as? String == "1.2", "log.version == 1.2")
let creator = log["creator"] as? [String: Any] ?? [:]
check(creator["name"] as? String == "MitmCat", "log.creator.name == MitmCat")

let entries = log["entries"] as? [[String: Any]] ?? []
check(entries.count == 2, "entries.count == 2")
let first = entries.first ?? [:]
let firstReq = first["request"] as? [String: Any] ?? [:]
check(firstReq["method"] as? String == "GET", "entries reversed to chronological order (first is GET)")
check(firstReq["url"] as? String == "https://example.com/api/items?x=1&y=two&flag", "request.url")
check(first["startedDateTime"] as? String == "2026-12-27T10:00:00.123Z", "startedDateTime ISO8601 ms Z")
check((first["time"] as? NSNumber)?.int64Value == 120, "time == 120 ms")
let timings = first["timings"] as? [String: Any] ?? [:]
check((timings["wait"] as? NSNumber)?.int64Value == 120, "timings.wait == 120")

let qs = firstReq["queryString"] as? [[String: String]] ?? []
check(qs.count == 3, "queryString has 3 items")
check(qs.first?["name"] == "x" && qs.first?["value"] == "1", "queryString[0] = x=1")
check(qs.last?["name"] == "flag" && qs.last?["value"] == "", "queryString last flag has empty value")

let reqCookies = firstReq["cookies"] as? [[String: String]] ?? []
check(reqCookies.count == 2, "request cookies parsed from Cookie header")
let reqHeaders = firstReq["headers"] as? [[String: String]] ?? []
check(reqHeaders.contains { $0["name"] == "Accept" && $0["value"] == "*/*" }, "request headers flattened")

let firstResp = first["response"] as? [String: Any] ?? [:]
check((firstResp["status"] as? NSNumber)?.intValue == 200, "response.status == 200")
let content = firstResp["content"] as? [String: Any] ?? [:]
check(content["mimeType"] as? String == "application/json", "content.mimeType")
check(content["text"] as? String == "{\"ok\":true}", "content.text")
let respCookies = firstResp["cookies"] as? [[String: String]] ?? []
check(respCookies.count == 1 && respCookies.first?["value"] == "xyz", "Set-Cookie parsed (first pair only)")
check(firstReq["postData"] == nil, "GET without body has no postData")

let second = entries.count > 1 ? entries[1] : [:]
let secondReq = second["request"] as? [String: Any] ?? [:]
let postData = secondReq["postData"] as? [String: Any] ?? [:]
check(postData["text"] as? String == "{\"user\":\"alice\"}", "POST postData.text")
check(postData["mimeType"] as? String == "application/json", "POST postData.mimeType")
check(second["_error"] as? String == "connection reset", "_error carries the failure message")

// ---------- JSON ----------
let jsonData = SessionExport.jsonData(for: session)
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
if let round = try? decoder.decode(CaptureSession.self, from: jsonData) {
    check(round.id == session.id, "JSON round-trip id")
    check(round.captures.count == 2, "JSON round-trip capture count")
    check(round.captures.first?.id == 2, "JSON preserves newest-first order")
} else {
    check(false, "JSON decodes back to CaptureSession")
}

// ---------- ZIP ----------
let zipData = SessionExport.zipData(for: session)
check(zipData.count > 200, "ZIP non-empty (\(zipData.count) bytes)")
check(zipData.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04]), "ZIP local file header signature")
// central directory signature 0x02014b50 should appear once per file (3 files)
let cdSig = Data([0x50, 0x4b, 0x01, 0x02])
var cdCount = 0
if zipData.count >= 4 {
    for i in 0..<(zipData.count - 3) where zipData[zipData.startIndex + i ..< zipData.startIndex + i + 4] == cdSig {
        cdCount += 1
    }
}
check(cdCount == 3, "ZIP central directory has 3 entries (got \(cdCount))")
let out = URL(fileURLWithPath: "/tmp/mitmcat-selftest.zip")
do {
    try zipData.write(to: out)
    print("ZIP written: \(out.path)")
} catch {
    check(false, "ZIP write failed: \(error)")
}

// ---------- 所有会话 ----------
let session2 = CaptureSession(
    id: UUID(),
    startedAt: Date(timeIntervalSince1970: 1798375300),
    endedAt: nil,
    captures: [c1]
)
let allSessions = [session, session2]
let allHar = SessionExport.harData(for: allSessions)
let allObj = (try? JSONSerialization.jsonObject(with: allHar)) as? [String: Any] ?? [:]
let allLog = allObj["log"] as? [String: Any] ?? [:]
let allEntries = allLog["entries"] as? [[String: Any]] ?? []
check(allEntries.count == 3, "all-sessions HAR merges 2+1 captures")
check(allEntries.first?["startedDateTime"] as? String == "2026-12-27T10:00:00.123Z",
      "all-sessions HAR sorted by time (first = 10:00:00.123)")
check(allEntries.last?["startedDateTime"] as? String == "2026-12-27T10:00:02.500Z",
      "all-sessions HAR sorted by time (last = 10:00:02.500)")

let allJson = SessionExport.jsonData(for: allSessions)
if let arr = try? decoder.decode([CaptureSession].self, from: allJson) {
    check(arr.count == 2, "all-sessions JSON decodes as [CaptureSession]")
    check(arr.first?.id == session.id, "all-sessions JSON preserves session order")
} else {
    check(false, "all-sessions JSON decodes")
}

let allZip = SessionExport.zipData(for: allSessions)
var allCdCount = 0
if allZip.count >= 4 {
    for i in 0..<(allZip.count - 3) where allZip[allZip.startIndex + i ..< allZip.startIndex + i + 4] == cdSig {
        allCdCount += 1
    }
}
check(allCdCount == 5, "all-sessions ZIP has 5 entries (merged har + sessions.json + 2 per-session har + README) got \(allCdCount)")
try? allZip.write(to: URL(fileURLWithPath: "/tmp/mitmcat-selftest-all.zip"))

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILURES")
if failures > 0 {
    fatalError("SessionExport self-test failed")
}
