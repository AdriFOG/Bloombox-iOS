import Foundation

func fixture(pid: Any = 1201, capture: String = "2026-12-16 10:53:40.4000 -0600",
             fault: Int = 1, conflicting: Bool = false, offset: Any = 0x34,
             bugType: String = "309") throws -> Data {
    let id = "9B0AE783-B6D1-4B99-9873-7540C0F7B221"
    let payload: [String: Any] = [
        "pid": pid, "captureTime": capture, "procLaunch": "2026-12-16 10:53:32.0000 -0600",
        "faultingThread": fault,
        "exception": ["type": "EXC_BREAKPOINT", "signal": "SIGTRAP", "message": "fake-token-42"],
        "usedImages": [["uuid": id, "size": 4096, "path": "/private/guest/secret-path"]],
        "threads": [
            ["triggered": conflicting, "frames": [["imageIndex": 0, "imageOffset": 14, "symbol": "WrongThread"]]],
            ["triggered": true, "frames": [["imageIndex": 0, "imageOffset": offset, "symbol": "probeCrashHere()"]]]
        ]
    ]
    return Data("{\"bug_type\":\"\(bugType)\"}\n".utf8) + (try JSONSerialization.data(withJSONObject: payload))
}

let observedAt = ISO8601DateFormatter().date(from: "2026-12-16T16:53:41Z")!
let report = try BloomGuestImportedCrash.decode(fixture(), pid: 1201, observedAt: observedAt)
let local = report.text(english: false, includeSymbols: true)
let copied = report.text(english: false, includeSymbols: false)
precondition(report.frames.count == 1 && report.frames.first?.offset == 0x34)
precondition(local.contains("probeCrashHere()") && !local.contains("WrongThread"))
precondition(report.signal == "SIGTRAP" && report.exception == "EXC_BREAKPOINT")
precondition(copied.contains("+0x34") && !copied.contains("probeCrashHere()"))
precondition(!local.contains("secret-path") && !copied.contains("fake-token-42"))
let bad = try [fixture(pid: 1202), fixture(pid: true), fixture(capture: "2026-12-16 10:52:32.0000 -0600"),
               fixture(fault: 0), fixture(conflicting: true), fixture(offset: 4096),
               fixture(offset: -1), fixture(bugType: "298"),
               Data(repeating: 65, count: BloomGuestImportedCrash.maxBytes + 1)]
for data in bad {
    precondition((try? BloomGuestImportedCrash.decode(data, pid: 1201, observedAt: observedAt)) == nil)
}
precondition((try? BloomGuestImportedCrash.decode(fixture(), pid: 0, observedAt: observedAt)) == nil)
print("15 guest crash checks passed")
