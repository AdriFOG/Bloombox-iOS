import Foundation
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: root) }
func archive() -> URL { root.appendingPathComponent("BloomBox-GetMoreRam-\(UUID()).ipa") }
let old = archive(), link = archive(), directory = archive(), hard = archive()
let game = root.appendingPathComponent("save.dat")
let report = root.appendingPathComponent("BloomBox-Diagnostics-\(UUID()).txt")
for file in [old, game, report] { try Data([1]).write(to: file) }
try fm.createDirectory(at: directory, withIntermediateDirectories: false)
try fm.createSymbolicLink(at: link, withDestinationURL: game)
try fm.linkItem(at: game, to: hard)
precondition(!BloomTemporaryFiles.owned("BloomBox-GetMoreRam-save.ipa"))
precondition(BloomTemporaryFiles.clean(in: root) == 0)
precondition(BloomTemporaryFiles.clean(in: root, now: Date().addingTimeInterval(8 * 86400)) == 2)
for file in [link, game, directory, hard] { precondition(fm.fileExists(atPath: file.path)) }
print("BloomMemory temporary file isolation OK")
