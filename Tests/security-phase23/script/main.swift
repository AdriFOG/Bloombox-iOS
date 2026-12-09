import Foundation
let extensionUniversal = try String(contentsOfFile: "ShareExtension/universal.js", encoding: .utf8)
// Contract failures are tested before any JS/native debugger callbacks run.
let protectedUniversal = try BloomBoxJITScriptSafety.harden(extensionUniversal, requireUniversal: true)
precondition(protectedUniversal.contains("bloomBoxReadRegister(brkResponse, '20', tid)"))
let customFixture = "log('benign custom fixture');"
let preservedCustom = try BloomBoxJITScriptSafety.harden(customFixture)
precondition(preservedCustom == customFixture)
for changed in [
    customFixture,
    extensionUniversal + "\n// changed bundled input",
    extensionUniversal.replacingOccurrences(of: "const CMD_DETACH = 0", with: "const CMD_DETACH = 2")
] {
    do { _ = try BloomBoxJITScriptSafety.harden(changed, requireUniversal: true); fatalError("Expected contract rejection") }
    catch is BloomBoxJITScriptSafety.ContractError { }
}
for changed in [
    extensionUniversal.replacingOccurrences(of: "    let tmpMatch =", with: "    let changedMatch ="),
    extensionUniversal.replacingOccurrences(of: "pc = tmpMatch ?", with: "pc = changedMatch ?"),
    extensionUniversal + extensionUniversal,
    "const CMD_DETACH = 0"
] {
    do { _ = try BloomBoxJITScriptSafety.harden(changed); fatalError("Expected partial/duplicate contract rejection") }
    catch is BloomBoxJITScriptSafety.ContractError { }
}
print("PASS: universal v1 contract rejects drift/partial/duplicate patches and preserves custom scripts.")
