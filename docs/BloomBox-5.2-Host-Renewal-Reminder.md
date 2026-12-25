# BloomBox 5.2 — Host renewal reminder

A local, non-repeating notification for BloomBox itself. It uses the installed
host's provisioning-profile dates when readable and matching its bundle ID;
otherwise it uses the unique host record from the bounded published inventory.
For the usual seven-day profile the milestone is after 72 hours (four days
remaining). A longer-duration profile is not nagged after three days; it is
reminded near expiration. A short profile is warned before expiry. Opening the
launcher or attempting a failed renewal does not reset the milestone.

The existing Important Notifications switch and system authorization apply.
Existing 24-hour, one-hour and expiry Live Activity behavior remains separate.
iOS schedules the alert independently of the host process. A successful renewal
extends the observed expiration and the next host synchronization replaces the
previous pending alert. A renewal performed outside BloomBox without a subsequent
host launch cannot be observed until the next launch.

Tap the notification to open the focused BloomBox renewal screen. The user
confirms the renewal through the existing signer path; there is no new signing,
pairing, credential, certificate, network or permission bypass.

## Device acceptance

- Modules → Experimental / Settings → Experimental tools → Test renewal reminder.
  Allow notifications if desired; wait five seconds with BloomBox open, then
  repeat with it closed. The TEST notification has a separate identifier and
  must not modify or cancel the actual schedule.
- Tap the alert with a warm and cold start. The focused host renewal screen
  must appear once, after existing onboarding/modal screens are dismissed.
- Use the existing manual renewal button and verify a later expiration;
  cancel or fail a renewal and verify no false success or moved deadline.
- Test Important Notifications off (real alert removed) and system authorization
  denied, EN/ES/PT-BR, no/ambiguous published inventory, and signed profile
  unavailable. Confirm an earlier companion expiry is not used for the host.
- Test normal installer, other notification types, and the original 24h/1h
  reminders. No IPA or native runtime validation was performed in this change.
