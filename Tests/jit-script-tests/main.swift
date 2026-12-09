import Foundation
import JavaScriptCore

// Both packaged scripts must keep identical runtime semantics. Their first
// comment line may differ (upstream's date format vs our resource header).
// A mismatch silently gives LiveProcess and Built-in JIT different behavior.
let hostUniversal = try String(contentsOfFile: "Resources/universal.js", encoding: .utf8)
let extensionUniversal = try String(contentsOfFile: "ShareExtension/universal.js", encoding: .utf8)
func normalizedScriptBody(_ source: String) -> String {
    source.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
}
precondition(normalizedScriptBody(hostUniversal) == normalizedScriptBody(extensionUniversal),
    "Host and extension universal.js scripts have diverged")
let source = CommandLine.arguments.contains("melonx")
    ? String(data: Data(base64Encoded: BloomBoxMeloNXProfile.scriptBase64)!, encoding: .utf8)!
    : try String(contentsOfFile: "ShareExtension/universal.js", encoding: .utf8)
precondition(BloomBoxMeloNXProfile.matches(bundleID: "com.stossy11.MeloNX", version: "2.6"))
precondition(!BloomBoxMeloNXProfile.matches(bundleID: "com.stossy11.MeloNX", version: "2.7"))
precondition(!BloomBoxMeloNXProfile.matches(bundleID: "other", version: "2.6"))

// Universal default, special MeloNX profile, override, OFF and RAM+ priority.
let universalSample = "bundled-universal"
precondition(BloomBoxMeloNXProfile.scriptForLaunch(custom: nil, isMeloNX26: false, isBuiltInProvider: true, jitRequested: true, crossAppExperiment: false, universalScript: universalSample) == universalSample)
precondition(BloomBoxMeloNXProfile.scriptForLaunch(custom: nil, isMeloNX26: true, isBuiltInProvider: true, jitRequested: true, crossAppExperiment: false, universalScript: universalSample) == BloomBoxMeloNXProfile.scriptBase64)
precondition(BloomBoxMeloNXProfile.scriptForLaunch(custom: "own", isMeloNX26: true, isBuiltInProvider: true, jitRequested: true, crossAppExperiment: false, universalScript: universalSample) == "own")
precondition(BloomBoxMeloNXProfile.scriptForLaunch(custom: nil, isMeloNX26: false, isBuiltInProvider: true, jitRequested: false, crossAppExperiment: false, universalScript: universalSample) == nil)
do {
    let suite = "BloomBoxEmulatorPreflight." + UUID().uuidString
    let d = UserDefaults(suiteName: suite)!
    defer { d.removePersistentDomain(forName: suite) }
    precondition(BloomBoxEmulatorPreflight.firstMissing(ramReady: false, jitReady: false, appKey: "app", defaults: d) == .ramPlus)
    precondition(BloomBoxEmulatorPreflight.firstMissing(ramReady: true, jitReady: false, appKey: "app", defaults: d) == .jit)
    BloomBoxEmulatorPreflight.suppress(.ramPlus, appKey: "app", defaults: d)
    precondition(BloomBoxEmulatorPreflight.firstMissing(ramReady: false, jitReady: false, appKey: "app", defaults: d) == .jit,
                 "Suppressing the RAM+ warning must not suppress the JIT warning.")
    precondition(BloomBoxEmulatorPreflight.firstMissing(ramReady: false, jitReady: false, appKey: "other", defaults: d) == .ramPlus,
                 "Warnings must be isolated per installed guest.")
    BloomBoxEmulatorPreflight.suppress(.jit, appKey: "app", defaults: d)
    precondition(BloomBoxEmulatorPreflight.firstMissing(ramReady: false, jitReady: false, appKey: "app", defaults: d) == nil,
                 "Both warnings can be dismissed independently.")
}
let originalScript = "my-own-compatible-script"
func routed(_ custom: String? = nil, _ melon: Bool = false,
            _ builtIn: Bool = true, _ requested: Bool = true,
            _ experimental: Bool = false) -> String? {
    BloomBoxMeloNXProfile.scriptForLaunch(custom: custom,
        isMeloNX26: melon, isBuiltInProvider: builtIn,
        jitRequested: requested, crossAppExperiment: experimental)
}
precondition(routed() == nil, "Other guests must default to no MeloNX script")
precondition(routed(nil, false, true, true, true) == BloomBoxMeloNXProfile.scriptBase64,
             "Opt-in built-in JIT must reuse the exact MeloNX script")
precondition(routed(nil, false, false, true, true) == nil,
             "External JIT providers must not receive the experimental script")
precondition(routed(nil, false, true, false, true) == nil,
             "The switch must never force JIT on a normal guest")
precondition(routed(nil, true, false, false, false) == BloomBoxMeloNXProfile.scriptBase64,
             "MeloNX 2.6 automatic script must remain unchanged")
precondition(routed(originalScript, false, true, true, true) == originalScript,
             "Existing app scripts must take precedence")
precondition(routed(originalScript, true, true, true, true) == originalScript,
             "A custom MeloNX script must still take precedence")
print("PASS: MeloNX script routing is opt-in, limited to built-in JIT, and preserves app overrides.")

// Launching with JIT must not silently reuse a window or private container.
precondition(BloomBoxJITLaunchGuard.mayReuseWindow(requestedJIT: false))
precondition(!BloomBoxJITLaunchGuard.mayReuseWindow(requestedJIT: true))
precondition(BloomBoxJITLaunchGuard.lacksLiveProcessAccess(builtInJIT: true, shared: false, privateDataAllowed: false))
precondition(!BloomBoxJITLaunchGuard.lacksLiveProcessAccess(builtInJIT: true, shared: false, privateDataAllowed: true))
precondition(!BloomBoxJITLaunchGuard.lacksLiveProcessAccess(builtInJIT: true, shared: true, privateDataAllowed: false))
precondition(!BloomBoxJITLaunchGuard.lacksLiveProcessAccess(builtInJIT: false, shared: false, privateDataAllowed: false))
print("PASS: new JIT sessions cannot be mistaken for resumed guests; private LiveProcess access is explicit.")

// Saved, per-installed-app policy: no global script blast radius.
do {
    let suite = "BloomBoxJITPolicyTests." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Cannot create test defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }
    let appA = "GuestA.app"
    let appB = "GuestB.app"
    precondition(BloomBoxJITGuestPolicy.mode(for: appA, defaults: defaults) == .automatic)
    precondition(BloomBoxJITGuestPolicy.wantsJIT(automatic: true, forced: nil, mode: .automatic))
    precondition(!BloomBoxJITGuestPolicy.wantsJIT(automatic: false, forced: nil, mode: .automatic))
    precondition(BloomBoxJITGuestPolicy.wantsJIT(automatic: false, forced: true, mode: .automatic))
    precondition(BloomBoxJITGuestPolicy.wantsJIT(automatic: false, forced: nil, mode: .enabled))
    precondition(!BloomBoxJITGuestPolicy.wantsJIT(automatic: true, forced: false, mode: .enabled))
    precondition(!BloomBoxJITGuestPolicy.wantsJIT(automatic: true, forced: true, mode: .disabled))

    BloomBoxJITGuestPolicy.setMode(.disabled, for: appA, defaults: defaults)
    precondition(BloomBoxJITGuestPolicy.mode(for: appA, defaults: defaults) == .disabled)
    precondition(BloomBoxJITGuestPolicy.mode(for: appB, defaults: defaults) == .automatic)
    BloomBoxJITGuestPolicy.setMode(.enabled, for: appB, defaults: defaults)
    precondition(BloomBoxJITGuestPolicy.mode(for: appB, defaults: defaults) == .enabled)
    BloomBoxJITGuestPolicy.setMode(.automatic, for: appA, defaults: defaults)
    precondition(BloomBoxJITGuestPolicy.mode(for: appA, defaults: defaults) == .automatic)

    precondition(!BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
        appKey: appA, isMeloNX26: false, enabled: true, defaults: defaults))
    BloomBoxJITGuestPolicy.setExperimentSelected(true, for: appA, defaults: defaults)
    precondition(BloomBoxJITGuestPolicy.isExperimentSelected(for: appA, defaults: defaults))
    precondition(!BloomBoxJITGuestPolicy.isExperimentSelected(for: appB, defaults: defaults))
    precondition(!BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
        appKey: appA, isMeloNX26: false, enabled: false, defaults: defaults))
    precondition(!BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
        appKey: appA, isMeloNX26: true, enabled: true, defaults: defaults))
    let selected = BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
        appKey: appA, isMeloNX26: false, enabled: true, defaults: defaults)
    precondition(selected)
    precondition(routed(nil, false, true, true, selected) == BloomBoxMeloNXProfile.scriptBase64)
    precondition(routed("my-script", false, true, true, selected) == "my-script")
    precondition(routed(nil, false, true, false, selected) == nil)
    precondition(routed(nil, false, false, true, selected) == nil)
    BloomBoxJITGuestPolicy.setExperimentSelected(false, for: appA, defaults: defaults)
    precondition(!BloomBoxJITGuestPolicy.isExperimentSelected(for: appA, defaults: defaults))
    precondition(!BloomBoxJITGuestPolicy.shouldTryMeloNXScript(
        appKey: appA, isMeloNX26: false, enabled: true, defaults: defaults))
    print("PASS: per-app JIT policies remain isolated, reversible and script opt-in is explicit.")
}


func run(_ mode: String) -> (String?, [String]) {
    let context = JSContext()!
    var commands: [String] = []
    let pid: @convention(block) () -> Int = { 123 }
    let send: @convention(block) (String) -> String? = { command in
        commands.append(command)
        if command.hasPrefix("vAttach;") { if mode == "detail" { return "E96;6e6f20737563682070726f63657373" }; return mode == "reject" ? "E96" : "T05thread:2a;" }
        if command == "c" {
            if mode == "disconnect" { return nil }
            if mode == "exit" { return "W00" }
            if mode == "missing-thread" { return "T05reason:breakpoint;" }
            return "T05thread:p7b.2A;"
        }
        if command == "qC" { return "QCp7b.2A" }
        if command.hasPrefix("p20;") { return "0010000000000000" }
        if command.hasPrefix("p10;") || command.hasPrefix("p00;") || command.hasPrefix("p01;") { return "0000000000000000" }
        if command.hasPrefix("m1000,") { return "a0013ed4" }
        if command.hasPrefix("P20=") || command == "D" { return "OK" }
        return "E01"
    }
    let prepare: @convention(block) (Double, Double) -> String? = { _, _ in "OK" }
    let error: @convention(block) () -> String = { "Debugger transport closed" }
    let log: @convention(block) (JSValue?) -> Void = { _ in }
    context.setObject(pid, forKeyedSubscript: "get_pid" as NSString)
    context.setObject(send, forKeyedSubscript: "__bloombox_send_command" as NSString)
    context.setObject(prepare, forKeyedSubscript: "__bloombox_prepare_memory_region" as NSString)
    context.setObject(error, forKeyedSubscript: "__bloombox_last_error" as NSString)
    context.setObject(log, forKeyedSubscript: "log" as NSString)
    context.evaluateScript(BloomBoxJITScriptSafety.bridge)
    context.evaluateScript(try! BloomBoxJITScriptSafety.harden(source))
    return (context.exception?.toString(), commands)
}
for mode in ["minimal", "missing-thread"] {
    let (error, commands) = run(mode)
    precondition(error == nil, error ?? "")
    precondition(commands.contains("D"))
    precondition(commands.contains { $0.hasPrefix("p20;thread:p7b.2A;") })
}
let reject = run("reject")
precondition(reject.0?.contains("E96") == true && reject.1.count == 1)
let disconnect = run("disconnect")
precondition(disconnect.0?.contains("transport closed") == true && disconnect.1.count == 2)
let exit = run("exit")
precondition(exit.0?.contains("Guest exited") == true && exit.1.count == 2)
print("PASS: real universal script handles qualified threads and missing registers; rejects attach errors, disconnects and exited guests without retry loops.")

let detail = run("detail")
precondition(detail.0?.contains("no such process") == true && detail.1.count == 1)
print("Detailed debugger rejection: PASS")

precondition(BloomBoxJITProgressMarker.attached("Debugger attach reply: T11thread:abc;"),
             "A successful debugger stop reply means attached, not JIT completed.")
precondition(!BloomBoxJITProgressMarker.attached("Debugger attach reply: E96"))
precondition(!BloomBoxJITProgressMarker.attached("JIT request completed."))
precondition(BloomBoxJITProgressMarker.awaitingGuest("Handling signal 1"))
precondition(BloomBoxJITProgressMarker.awaitingGuest("Handling signal 12"))
precondition(!BloomBoxJITProgressMarker.awaitingGuest("Handling signal abc"))
precondition(!BloomBoxJITProgressMarker.awaitingGuest("Debugger attach reply: T11"))
precondition(BloomBoxJITProgressMarker.didTimeOut("JIT timed out. Check LocalDevVPN."))
precondition(BloomBoxJITProgressMarker.didTimeOut("Debugger attached, but the guest did not finish the JIT protocol."))
precondition(!BloomBoxJITProgressMarker.didTimeOut("JIT script completed and detached."))
print("PASS: attached/awaiting/timeout markers cannot be mistaken for confirmed JIT success.")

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
