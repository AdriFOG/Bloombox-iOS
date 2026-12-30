from pathlib import Path
views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views/BloomBox"
read = lambda name: (views / (name + ".swift")).read_text()
root = read("BloomBoxLauncherRoot")
assert "if !wizardCompleted {" in root and "showFirstRunWizard = true" in root
assert ".fullScreenCover(isPresented: $showFirstRunWizard" in root
assert "BloomBoxWizardFlowView(isPreview: false)" in root
assert "Button(action: onFinish)" in read("BloomBoxWizardWelcome")
flow = read("BloomBoxProfileScreens")
assert "onFinish: { go(.profile) }" in flow
assert "onContinue: { completeProfile() }" in flow and "go(.provider)" in flow
assert "BBSignerChoices(selection: $signer)" in flow
assert "if !isPreview { BBSigner.choose(signer) }" in flow
assert "go(.network)" in flow and "onNext: { go(.account) }" in flow
assert "BBWizardAccountView(signer: signer" in flow
assert "go(.highlights)" in flow and "onNext: { go(.ram) }" in flow
assert "go(progress.step == .ram ? .jit : .theme)" in flow
assert "BBWizardProgress.restore" in flow and "standard.removeObject(forKey: BBWizardProgress.key)" in flow
account = read("BloomBoxAppleAccountView")
assert 'BBPanelLink("Abrir cuenta de BariStore", "person.badge.key", "account")' in account
assert 'SideStoreLink("Iniciar sesión en SideStore", "person.badge.key", .signin)' in account
assert "usesInterfaceType(.wifi)" in account and "monitor?.cancel()" in account
assert account.count(".disabled(isPreview)") == 2
for call in ["BloomBoxAppleAccount.state(", "recoverIfMissing(", "runApp(", "URLSession", "SecItem"]:
    assert call not in flow + account
assert "BBWizardPreferences(progress: $progress" in flow
assert "bloombox.wizard.preference.next" in read("BBWizardPreferences")
assert "case .wifi, .alerts, .experimental:" in flow and "go(.alerts)" not in flow
assert "go(.experimental)" not in flow and "go(.stores)" in flow
assert "BloomBoxWizardAmbientSymbols(isDark: wizardScheme" in flow
assert "prepareBari = signer == .bari && !isPreview" in flow
assert 'BBSigningPanel(route: "setup")' in flow
print("PASS first launch, welcome, profile, provider, network, manual account, RAM and JIT entry")
