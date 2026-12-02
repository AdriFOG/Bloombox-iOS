# 4.1 Beta 12 — Applications and foreground automation
Applications opens directly to the signer snapshot (actual app names, cached widget icons, dates, individual and batch renewals), installation preferences, and LiveContainer guest settings. The guest list honors locked-app visibility. APKs inside Husk are not separate LiveContainer guests and still use the host's settings. No hardcoded paid account slot count. Automatic renewal defaults on and attempts only an unambiguous active host record with <=3 days left, saved signer pairing, local VPN preference and IPv4 tunnel hint; the signer performs its own preflight. No destructive operation is enabled for the host. Attempts are throttled to one hour. Automatic stable installs use existing verified handoff and explicit host replacement confirmation; never automatically install experimental builds. Wizard drafts remain isolated in preview and save six switches only on completion. Cleanup is limited to existing tested BloomBox-owned staging cleanup. Device tests remain required.

Follow-up hardening: automatic renewal resolves the installed record by exact resigned bundle identifier and rechecks the three-day window in the engine. Cleanup is governed by the existing tab-level cleanup, now honoring the switch. Important signing notifications are scheduled separately from Dynamic Island opt-in. APK enumeration reuses the GameBox scanner, with APK rows linking to the Husk host's existing LiveContainer settings. Per-app progress and expiration verification are shown.
The legacy duplicate application menu was removed. The iOS list shows the free-tier capacity only if the original engine confirms the team type; paid/unknown teams display actual registered count. The eight onboarding pages have consistent progress indicators. Regression checks follow the shared APK inventory implementation instead of the removed duplicate scanner.

Compilation fix: guard the iOS 16 list-background API in a shared modifier for both Applications and installation preferences. Older iOS versions retain their native list background; no changes to the minimum OS, signing engine, or automation behavior.


### Glass pass (Beta 12.1 design revision; internal version beta.13)

Use the News-style ultra-thin system material on signed applications, renewal controls, installation preferences and installed guest app/APK rows. A subtle profile tint is applied to native list row backgrounds. Native grouping, separators, buttons, navigation, signing logic and iOS 15 compatibility remain unchanged. Reduce Transparency retains an opaque system grouped background. The internal version is beta.13 to preserve the existing updater's single-integer beta tag grammar. Device visual verification remains required.


### Beta 14 — Final visual pass

Settings → Updates renders the existing updater directly. Its alerts card retains the notification-clearing command. Expiry Live Activity settings move to Applications → Installation preferences (iOS 16.2+). Normal applications and preferences use full ultra-thin material cards in scroll views; Lab retains native lists/forms. The direct updater route avoids animating its backdrop twice. Signing behavior unchanged. Device visual validation required.
