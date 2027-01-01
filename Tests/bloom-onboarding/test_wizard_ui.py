from pathlib import Path
views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views/BloomBox"
read = lambda name: (views / (name + ".swift")).read_text()
root = read("BloomBoxLauncherRoot")
assert "if !wizardCompleted {" in root and "showFirstRunWizard = true" in root
assert ".fullScreenCover(isPresented: $showFirstRunWizard" in root
assert "BloomBoxWizardFlowView(isPreview: false)" in root
assert "Button(action: onFinish)" in read("BloomBoxWizardWelcome")
flow = read("BloomBoxProfileScreens")
assert "onFinish: { go(.provider) }" in flow
assert "BBSignerChoices(selection: $signer, compact: true)" in flow
assert "if !isPreview { BBSigner.choose(signer) }" in flow
assert "selectProvider(later: false)" in flow and "selectProvider(later: true)" in flow
assert "go(later ? .performance : .account)" in flow and "if !later { prepareBari" in flow
assert "BBWizardNetworkView(signer: signer)" in flow and "BBWizardAccountView(signer: signer" in flow
assert "onNext: { go(.performance) }" in flow
assert "page: .performance" in flow and "onFinish: { go(.launcher) }" in flow
assert "onFinish: { go(.ready) }" in flow and "page: .summary(" in flow
assert "finish(guide: false)" in flow and "finish(guide: true)" in flow
assert "tourVisible = startGuide" in root and "BBWizardProgress.guideKey" in root
assert "progress.step = progress.step.page" in flow
for page in ("profile", "theme", "stores", "wifi", "highlights"):
    assert "extra(." + page + "," in flow
assert "onContinue: { completeProfile() }" in flow and "go($0)" in flow
checks = read("BloomBoxWizardHighlights")
assert "openJIT: { if !isPreview { showJIT = true } }" in checks and "BloomBoxJITSetup()" in checks
assert "openRAM: { if !isPreview { showRAM = true } }" in checks and "BloomBoxRAMPlusView {" in checks
assert "ram.validation.confirmed" in checks and "ram.refresh()" in checks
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
assert "go(.experimental)" not in flow and "BBWizardStoreChoice(" in flow
assert "BloomBoxWizardAmbientSymbols(isDark: wizardScheme" in flow
assert "prepareBari = signer == .bari && !isPreview" in flow
assert 'BBSigningPanel(route: "setup")' in flow
for name in ("BloomBoxWizardWelcome", "BloomBoxProfileScreens", "BloomBoxWizardHighlights",
             "BloomBoxWizardThemeChoice", "BBWizardPreferences", "BloomBoxStorefront", "BBWizardPlayPage"):
    assert " / 09" not in read(name), name
print("PASS welcome, prepare or defer, performance, experience, optional settings, summary and guide")
