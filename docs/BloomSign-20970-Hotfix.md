# BloomSign -20970
Base: BloomBox v5.2.0. The original SideSign engine is preserved. This overlay identifies the actual BloomBox app in the SRP init and complete requests, using its runtime bundle identifier when available. No alternate device or application identity, credentials, provisioning, 2FA, server rotation, or retry policy changes are made. A persistent -20970 is reported separately and does not trigger an automatic retry or reset.

Research credit: [SideInstaller v2.7.1](https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.1) and [its sign-in fix](https://github.com/FrizzleM/SideInstaller/commit/02dea1619ef7af29f21cc408481f1380960c6fc5). Independently implemented for the Swift SideSign engine.

Validation: offline header construction and failure-policy tests only; Apple sign-in and iOS build are pending. Test a previously affected sign-in using a known correct account, do not reset existing profiles/certificates, and do not repeatedly retry if rejected.