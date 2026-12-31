import Foundation

@main
struct DownloadTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let parts = try (1...9).map { try Data(contentsOf: URL(fileURLWithPath: String(format: "ThemeSources/YellowBowser.part%02d", $0))) }
        let hashes = parts.map(BloomStarterDownload.hash)
        var calls = 0
        do {
            _ = try await BloomStarterDownload.assemble(in: root, hashes: hashes, progress: { _ in }) { _ in
                calls += 1
                return calls == 4 ? Data([1]) : parts[calls - 1]
            }
            fatalError("Accepted corrupt download")
        } catch {
            precondition(calls == 4 && BloomStarterDownload.verified(in: root) == nil)
        }
        var resumed = 0
        _ = try await BloomStarterDownload.assemble(in: root, hashes: hashes, progress: { _ in }) { name in
            resumed += 1
            return parts[Int(name.suffix(2))! - 1]
        }
        precondition(resumed == 6 && BloomStarterDownload.verified(in: root) != nil)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.path)
        precondition(remaining.count == 1)
        print("PASS rejected corruption, resumed six remaining chunks, verified theme, removed parts")
    }
}
