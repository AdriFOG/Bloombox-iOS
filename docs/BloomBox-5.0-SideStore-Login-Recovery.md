# SideStore login recovery for BloomBox 5.0

Based on the stable 5.0.0 tag. The original SideStore sign-in screen handles both known errors without asking users to reinstall:

- Verified transport failures: `NSURLErrorDomain` offline/lost connection or timeout (−1001) show a network-specific action. No auth retry is submitted implicitly.
- HTTP 503 / Service Unavailable: explain that sign-in did not complete; ask the user to wait and retry once. No automatic credential submission.
- −45061 / reprovision required: automatically open the original **User Customizations** route when available. The user must confirm **Reset adi.pb (keep headers)** there and sign in again. If no settings presenter is available, the installer guide remains available. This is not **Reset Catalog**.

Other sign-in errors retain their original UI. This hotfix does not change certificates, server preferences, pairing, credentials, or authentication. Both sign-in screens automatically present the matching recovery. The native BloomBox view receives only an allowlisted status code from the signing engine and automatically opens SideStore Settings at User Customizations when the app is active. The original screen opens the customization screen directly when available.

For a test IPA, use the existing **Build** workflow manually on the hotfix branch with both release flags off. It checks out the unchanged pinned SideStore source, applies the UI patch, and verifies the source-built artifact. The **Reliable IPA** workflow uses a pinned prebuilt signer and must not package this hotfix.

Before any release, verify a successful normal login, both known error paths, reopening sign-in after canceling without resetting anything, an incorrect password showing the original error, and the automatic Settings route with local Anisette on and off. No clean installation is required to check the recovery flow.

Upstream reports: https://github.com/SideStore/SideStore/issues/1558 (503), https://github.com/SideStore/SideStore/issues/1591 (−45061). The reports don't establish a universal fix. The transport cases use Apple's Foundation URL errors, not Anisette hints.

Official reference: https://docs.sidestore.io/docs/troubleshooting/common-issues.html#login-errors-503--22441--45063
