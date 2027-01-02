import Foundation

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let library = root.appendingPathComponent("Inactive")
let staging = root.appendingPathComponent("Staging")
try fm.createDirectory(at: staging, withIntermediateDirectories: false)
var count = 0
func check(_ file: URL) throws {
    let expected = file.lastPathComponent.hasPrefix("good-")
    do {
        let review = try BloomDebInspector.inspect(file, staging: staging)
        precondition(expected && review.components.count == 1 && review.package == "org.example.demo")
        let name = review.components[0].name
        precondition(fm.fileExists(atPath: review.folder.appendingPathComponent(name).path))
        precondition((try? review.keep("../escape", in: library)) == nil)
        if file.lastPathComponent == "good-gz.deb" || name.hasSuffix(".framework") {
            try review.keep(name, in: library)
            precondition((try? review.keep(name, in: library)) == nil)
        }
    } catch {
        if expected { fatalError("Unexpected rejection \(file.lastPathComponent): \(error)") }
    }
}
for file in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where file.pathExtension == "deb" {
    try check(file)
    let leftovers = try fm.contentsOfDirectory(atPath: staging.path)
    precondition(leftovers.isEmpty && fm.fileExists(atPath: file.path))
    count += 1
}
let kept = try fm.contentsOfDirectory(atPath: library.path)
precondition(Set(kept) == ["Test.dylib", "Test.framework"])
precondition(!fm.fileExists(atPath: root.appendingPathComponent("escape").path))
print("PASS: \(count) Debian cases, inactive selection, no replacement, cancellation cleanup and originals intact")
