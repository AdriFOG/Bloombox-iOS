import Foundation

func rejects(_ work: () throws -> Void) {
    do { try work(); fatalError("Expected rejection") } catch { }
}
for input in ["https://example.test/path", "http://example.test/", "file:///tmp/fixture.txt"] {
    _ = try ShareInputPolicy.url(from: input)
    _ = try ShareInputPolicy.url(from: Data(input.utf8))
    _ = try ShareInputPolicy.url(from: URL(string: input)!)
}
for input in ["javascript:void(0)", "relative/path", "https://u:p@example.test/",
              "file://remote/tmp/file", "file:///tmp/file?query=1", "https://example.test/" + String(repeating: "a", count: 8192)] {
    rejects { _ = try ShareInputPolicy.url(from: input) }
}
rejects { _ = try ShareInputPolicy.url(from: Data([0xff, 0xfe])) }
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: root) }
let file = root.appendingPathComponent("fixture.txt")
try Data("benign fixture".utf8).write(to: file)
try ShareInputPolicy.validateFile(file)
rejects { try ShareInputPolicy.validateFile(root) }
let symbolic = root.appendingPathComponent("symbolic.txt")
try fm.createSymbolicLink(at: symbolic, withDestinationURL: file)
rejects { try ShareInputPolicy.validateFile(symbolic) }
let hard = root.appendingPathComponent("hard.txt")
try fm.linkItem(at: file, to: hard)
rejects { try ShareInputPolicy.validateFile(hard) }
try fm.removeItem(at: hard)
let handle = try FileHandle(forWritingTo: file)
try handle.truncate(atOffset: UInt64(ShareInputPolicy.maximumFileBytes + 1))
try handle.close()
rejects { try ShareInputPolicy.validateFile(file) }
print("PASS: shared URL policy and regular-file limits with benign temporary fixtures.")

let link = "https://example.org/watch?v=BloomBox%2BTest&t=42#chapter"
let accepted = try ShareInputPolicy.url(from: link)
var launch = URLComponents(string: "livecontainer://livecontainer-launch")!
launch.queryItems = [URLQueryItem(name: "bundle-name", value: "Receiver.app"),
                     ShareInputPolicy.launchItem(accepted.absoluteString)]
let envelope = URLComponents(url: launch.url!, resolvingAgainstBaseURL: false)!
let encoded = envelope.queryItems!.first { $0.name == "open-url" }!.value!
let received = String(data: Data(base64Encoded: encoded)!, encoding: .utf8)
precondition(received == link)
print("PASS: HTTPS handoff preserves query, percent encoding and fragment.")
