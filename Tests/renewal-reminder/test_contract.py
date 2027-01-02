"""Source wiring checks; runtime contracts live in integration-contracts/main.swift."""
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI"
bb = root / "Views/BloomBox"
central = (bb / "BloomBoxHostRenewalReminder.swift").read_text()
policy = (bb / "BloomBoxIntegrationContracts.swift").read_text().split("enum BloomBoxHostRenewalReminderPolicy", 1)[1]
delegate = (root / "App/AppDelegate.swift").read_text()
launcher = (bb / "BloomBoxLauncherRoot.swift").read_text()
updater = (bb / "BloomBoxUpdater.swift").read_text()
experiments = (bb / "BloomBoxModulesAndJIT.swift").read_text()
account = (bb / "BloomBoxAppleAccountView.swift").read_text()
demo = central.split("func demo()", 1)[1]
real = central.split("private func reconcile()", 1)[1].split("func demo()", 1)[0]
assert 'realID = "BloomBoxHostRenewal72h"' in policy
assert 'demoID = "BloomBoxHostRenewal72h.demo"' in policy
assert "3 * day" in policy and "-4 * day" in policy
assert "scheduledExpiry != expiry" in policy
assert "profile?.expiry ??" in real and "BloomBoxHostRenewalReminderPolicy.host" in real
assert "BloomBoxAutomaticPolicy.alertsKey" in real
assert "notificationSettings()" in real and "requestAuthorization" not in real
assert "defaults.set(expiry, forKey: scheduledKey)" in real
assert "trigger: UNTimeIntervalNotificationTrigger" in real and "repeats: false" in real
assert "removeAllPendingNotificationRequests" not in central
assert "demoID" in demo and "realID" not in demo and "scheduledKey" not in demo
assert "timeInterval: 5" in demo and "requestAuthorization" in demo
assert "bloomBox.experiments.renewalReminder.demo".lower() in experiments.lower()
assert "UNUserNotificationCenter.current().delegate = self" in delegate
assert "connectionOptions.notificationResponse" in delegate and "UNNotificationDefaultActionIdentifier" in delegate
assert "willPresent notification" in delegate and "[.banner, .list, .sound]" in delegate
assert "hostRenewalOnly: true" in launcher and "openRequested && canPresentHostRenewal" in launcher
assert "await hostRenewalReminder.synchronize()\n        await autoRenewal.check()" in launcher
assert "await BloomBoxHostRenewalReminder.shared.synchronize()" in updater
host_header = account.split("private var hostRenewalHeader:",1)[1].split("private var appSections:",1)[0]
assert "confirmAction = true" in host_header and "executeAction()" not in host_header
assert "hostRenewalOnly" in account and "host.expiration == app.expiration" in account
assert "BloomSignVPNRecovery.renewApp(" in account
print("Host renewal reminder: local scheduling, isolated demo, host-only confirmed renewal and cold/warm tap wiring OK")
