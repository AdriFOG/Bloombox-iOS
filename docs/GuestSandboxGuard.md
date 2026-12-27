# GuestSandboxGuard

GuestSandboxGuard is the guest-process mitigation for two iOS sandbox escapes that a BloomBox guest can otherwise run **inside the host process**:

- [`worse_query`](https://github.com/forcequitOS/worse_query) and its predecessor [`bad_query`](https://github.com/forcequitOS/bad_query)
- [`hotd0g`](https://github.com/lostfnm/hotd0g)

It is installed for every guest app and guest extension. It does **not** follow the ContainerGuard toggle. ContainerGuard still isolates guest files from each other; these exploits widen the **kernel sandbox of BloomBox itself**, so a guest could otherwise read or write other installed apps, `/var/mobile/Media`, and `/var/mobile/Library`.

This is in-process hardening. It is not a second kernel sandbox. See [Threat model](#threat-model).

## How guests are loaded

BloomBox inherits LiveContainer’s loader:

1. `LiveContainer/LCBootstrap.m` rewrites `HOME` to the guest container and installs dyld / Foundation hooks.
2. The guest executable is `dlopen`’d into the same process (`LiveContainerShared`).
3. Optional ContainerGuard (`LiveContainer/Tweaks/ContainerGuard/`) fishhooks libc path APIs in **non-system** images and swizzles `NSFileManager`.
4. Guest extensions run in `LiveProcess` and repeat the same bootstrap in `LCRunGuestExtension`.

Guests therefore share BloomBox’s entitlements, including the host App Group. `-[NSFileManager containerURLForSecurityApplicationGroupIdentifier:]` is already redirected to a fake group directory, but `containermanagerd` queries never go through that swizzle.

## Why the existing guard was not enough

| Existing control | Gap versus these exploits |
| --- | --- |
| App Group path redirect | `container_query_*` talks to `containermanagerd` with the real group identifier. |
| `symlink()` hook in ContainerGuard | Only checked that the **link path** was writable. `worse_query` replaces `<AppGroup>/Library/Caches` with a symlink to an arbitrary target. Foundation’s `createSymbolicLinkAtPath:` lives in the shared cache, which ContainerGuard fishhook deliberately skips. |
| ContainerGuard path filters | They hide other guest folders from hooked libc calls. After `sandbox_extension_consume`, the kernel allows the escaped path; a guest that avoids the hooks, or uses an unhooked API, is no longer stopped by the kernel. |
| ContainerGuard toggle | A user can turn ContainerGuard off. Sandbox escape is independent of that choice. |

## Defense layers

Install order for a guest launch:

1. Dyld hooks (`dlsym` is always rebound).
2. ContainerGuard, if enabled.
3. **GuestSandboxGuard**, always, before `dlopen` of the guest image.
4. Guest `dlopen` / `main`.

If GuestSandboxGuard cannot start, launch stops. SideStore is excluded so signing and install keep the host behaviour.

### Layer 1 — portable policy (`GSGPolicy.c`)

Configured once from bootstrap paths: guest `HOME`, bundle, `HOME/LCAppGroup`, optional parent `LCAppGroup`, shared App Group root, `TMPDIR`, 32-bit translator.

The policy answers:

- whether a path is inside those roots
- whether a symlink target stays inside those roots when the link itself is guest-writable
- whether a security-scoped file URL is an escaped `hotd0g` tree
- whether a dylib, symbol, Mach service, bookmark, or FileProvider identifier is part of the known chains

`/var/...` is treated as `/private/var/...`.

### Layer 2 — block `worse_query` / `bad_query` setup

| Step in the exploit | Mitigation |
| --- | --- |
| `dlopen("/usr/lib/system/libsystem_containermanager.dylib")` | Guest-image `dlopen` hook and `GSGShouldDenyDlopen`. Foundation may still load the library. |
| `dlsym` of `container_query_*`, `container_copy_sandbox_token`, `sandbox_extension_consume` | `hook_dlsym` in `Dyld.m` returns `NULL` for guest callers. |
| Directly linked `container_query_*` | litehook rebinds those symbols in **guest images only**, to stubs that fail. System images are left alone so `NSFileManager` App Group lookup still works. `bad_query`’s `container_query_operation_set_part_domain` is included. |
| Replace `Library/Caches` with an external symlink | Global `symlink` / `symlinkat` hooks plus `NSFileManager` `createSymbolicLink*` swizzles. A link created inside guest roots must resolve inside those roots. ContainerGuard’s `cg_symlink` now applies the same target rule when that module is on. |
| `sandbox_extension_consume(token)` | Guest-image consume is denied. Guest `dlsym` of that symbol is hidden. Foundation may still consume tokens for document pickers. |

Host-owned link paths outside the guest roots stay allowed so LiveContainer can keep its WebKit cookie and inbox redirects.

### Layer 3 — block `hotd0g`

| Step in the exploit | Mitigation |
| --- | --- |
| XPC to `com.apple.siri.VoiceShortcuts.xpc` | Denied for `NSXPCConnection` `initWithMachServiceName:` / `options:`, `xpc_connection_create_mach_service`, and `bootstrap_look_up`. `com.apple.siriactionsd` is treated the same way. |
| Forged bookmark `fp:/…/../../../../Data/Application` | `+[NSURL URLByResolvingBookmarkData:…]` rejects bookmarks whose FileProvider identifier contains `..` or `LocalStorage` + `fid=`. |
| `fsgetpath` inode → `/var/mobile/Library` | Global `fsgetpath` hook drops results outside the allow list and outside iCloud Drive. |
| `FPSandboxingURLWrapper` + `startAccessingSecurityScopedResource` | File URLs under `/var/mobile/Containers` (except the guest’s own allowed roots), `/var/mobile/Media`, `/var/mobile/Library` (except `Library/Mobile Documents`), and `/var/containers` cannot start security-scoped access. |

Siri Shortcuts donation from a guest may fail. Guests inside BloomBox are already not registered with SpringBoard the way a normally installed app is.

### Layer 4 — static scan (advisory)

`GSGScanGuestExecutable` reads up to 8 MiB of the guest Mach-O and looks for the indicator strings in `GSGScanIndicators`. A hit writes `native.guest.sandbox.guard.indicators` to the BloomBox inspector. Launch is **not** blocked: encrypted slices hide strings, and a benign app can mention a symbol name. Runtime hooks remain the enforcement.

## Files

| Path | Role |
| --- | --- |
| `LiveContainer/Tweaks/GuestSandboxGuard/GSGPolicy.h` / `.c` | Portable policy and scanner. |
| `LiveContainer/Tweaks/GuestSandboxGuard/GuestSandboxGuard.h` / `.m` | Runtime hooks. |
| `LiveContainer/LCBootstrap.m` | Installs the guard for guest apps and extensions; inspector marks `native.guest.sandbox.guard.*`. |
| `LiveContainer/Tweaks/Dyld.m` | Guest `dlsym` hide; JIT-less `dlopen` deny for containermanager. |
| `LiveContainer/Tweaks/Tweaks.h` | Declares `GSGInstall` / `GSGScanGuestExecutable`. |
| `LiveContainer/Tweaks/ContainerGuard/CGPaths.c` | `symlink` / `symlinkat` now also require an in-container target. |
| `Tests/guest-sandbox-guard/` | Portable policy tests. `bash Tests/guest-sandbox-guard/run.sh`. |
| `.github/workflows/guest-sandbox-guard.yml` | Linux policy job for this branch. |

Xcode already syncs `LiveContainer/Tweaks` into LiveContainerShared, so the new sources do not need a manual pbxproj edit.

## Compatibility notes

- Document picker / iCloud Drive URLs under `Library/Mobile Documents` remain allowed.
- Guest `HOME`, bundle, redirected App Groups, tmp, and translator roots remain allowed.
- Host UI and SideStore do not install the guard.
- Apps that resolve ordinary file bookmarks continue to work unless the resolved path is one of the escaped trees above.
- A guest that used Voice Shortcuts XPC directly will see connection failure.

## Threat model

GuestSandboxGuard raises the cost of the published `dlopen` / `dlsym` / ObjC / XPC chains. It does **not** claim complete isolation:

- A guest that issues raw ARM `svc` syscalls can bypass every userland hook in this process.
- A guest that patches its own GOT after launch, or calls a function through a manually resolved pointer that never went through `dlsym`/`fishhook`/`litehook`, can bypass a given hook.
- `sandbox_extension_consume` inside Foundation is intentionally still allowed so document pickers work. A guest that obtains a token by a **new** daemon bug and then asks Foundation to consume it is only stopped if the resulting path fails `GSGSecurityScopedPathAllowed`.
- TOCTOU remains: a path can change between check and use.
- ContainerGuard off still lets one guest read another guest’s files through ordinary BloomBox-container access. That is the older LiveContainer limitation; GuestSandboxGuard’s job is to stop the guest from leaving BloomBox’s sandbox.
- On-device confirmation on iOS 26/27 is still required. The portable tests prove the policy, not the litehook/ObjC install on a physical phone.

Do not describe this module as a kernel sandbox or as a guarantee against an arbitrary in-process attacker.
