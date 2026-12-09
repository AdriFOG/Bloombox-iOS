# Nikaido Studio 3D — experimental (demo 0.3)

Independent **lightweight iOS app** and reusable Swift module within the existing BloomBox repository.

- \`NikaidoKit\`: Swift package for the UI, PS1-style procedural white DualSense, camera states and XMB-inspired background. No external assets, downloads or GameController writes.
- \`NikaidoStudioDemo\`: XcodeGen iOS app for fast visual iteration, separate from the full BloomBox project.
- \`../../LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift\`: Existing production Nikaido host **untouched**.
- \`../../LiveProcess/\`: Guest process and working adaptive triggers **untouched**.

## Compile locally (Mac with Xcode and XcodeGen)

\`\`\`sh
cd Experimental/NikaidoStudio3D
xcodegen generate
xcodebuild -project NikaidoStudioDemo.xcodeproj -scheme NikaidoStudioDemo \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
\`\`\`

For signing and on-device install, sign the demo build with your compatible iOS signer. CI packs a separate unsigned demo IPA. It **does not install** or modify BloomBox, or launch guests.

## PS1 retro rendering (always on)

The 3D SCNView is deliberately rendered at **1x logical pixel density**
instead of the iPhone Retina display scale (2x/3x). Its backing layer
uses **nearest-neighbor scaling** and SceneKit **disables multisample
antialiasing**. Materials use nearest-neighbor min/mag filtering and
disable mipmapping, ready for optional future textures. This makes the
3D controller jaggier and more pixelated, while the SwiftUI controls and
text retain their normal sharpness.

No switch and no changes to BloomBox's production renderer. This demo
uses a procedural controller today; texture filtering will be more
visible when we import a textured model. Verify the final effect on a
real iPhone, since layer scale behavior varies across GPU backends.

## Navigation

- **Inicio**: complete white low-poly model, slow float.
- **Luces**: continuous camera zoom near the lightbar. Twelve demo RGB styles and brightness/speed previews.
- **Gatillos**: model tilts and moves down while the settings panel rises; L2/R2 effects are preview settings only.
- **Perfiles**: return to full-frame view; profile controls stored in the demo app's own UserDefaults.

Landscape shows categories on the left, model center, options on the right. Portrait stacks these regions at readable sizes. Reduced Motion disables idle movement and camera transitions.

The demo matches the production raw-value names for \`lightStyle\` and trigger modes, but **physical effects and game launch stay in BloomBox** until we explicitly integrate the shared module. Do not claim that the standalone app maintains effects during guest launch.


## Real DualSense hardware bridge (experimental)

- Uses the **same supported GameController adaptive trigger modes** as the
  existing BloomBox Nikaido host. This demo does not have to be running during a
  guest session: **the production BloomBox + LiveProcess bridge stays unchanged**.
- Paired DualSense is detected in foreground, with battery and light capability.
  The app begins in **safe visual mode**; tap **Activar** to drive the hardware.
- Both triggers, all 12 light styles, color pickers, brightness and speed are now
  connected to the actual controller (where supported by iOS).
- Profiles can be saved, reloaded and deleted locally in the demo.
- Bluetooth disconnect keeps the desired active state and reasserts the profile
  upon reconnection while the demo is foreground; moving to background suspends
  its timers **without disabling the controller**, so another app can own effects.
- Explicit **Desactivar** stops this demo's effects; no automatic reset on guest
  or app scene transitions. Verify behavior on real DualSense hardware.
- **No promise of system-wide control**: the standalone demo is foreground-only.
  It cannot maintain continuous effects while a separate game takes over.
- When integrating this UI into BloomBox, it must use an injected adapter to
  the existing NikaidoGameControllerHost. Do **not** start the standalone
  NikaidoControllerDriver in BloomBox or run competing LED timers.

## UI/engine split — NikaidoKit bridge

Nikaido Studio no longer constructs a hardware driver inside its SwiftUI view.
All UI updates go through **NikaidoStudioBridge** (in
`Sources/NikaidoKit/NikaidoStudioBridge.swift`).

- `NikaidoKit` is UI-only: no GameController imports, Bluetooth listeners or
  physical trigger writers in the package. The 3D renderer is also UI-only.
- Standalone app: `App/NikaidoDemoProvider.swift` creates the real-device
  testing driver from `App/NikaidoControllerDriver.swift` and injects its
  `NikaidoStudioBridge` into `NikaidoStudioView(bridge: provider.bridge)`.
- BloomBox: pass the **existing** host adapter into the same initializer;
  the test app's driver is never linked into the NikaidoKit package.
- BloomBox: construct `NikaidoStudioBridge(initialProfile: ..., onStart: ...,
  onStop: ..., onApply: ..., loadProfiles: ..., saveProfiles: ...)` using the
  **existing** NikaidoGameControllerHost and pass it to
  `NikaidoStudioView(bridge: bridge)`.
- Host adapter must use `hasActivationButton: false`, so no second hardware
  owner is started and BloomBox retains controller/guest ownership.
- Host adapter should call `bridge.updateDeviceState(...)` whenever its
  existing published connection/battery/lighting status changes. The
  connection badge is driven entirely by this state.
- On change, `onApply` should map the new `NikaidoStudioProfile` fields
  into the **current game's existing NikaidoGameProfile** via
  `NikaidoGameControllerHost.change`, preserving stick and remap fields.
- Do not install the demo driver in LiveProcess and do not run a second LED
  timer. The existing guest snapshot and persistence remain in BloomBox.

**No edits to the production Nikaido controller or LiveProcess in this
experimental step.** Integrating the new view into BloomBox is a separate
build/test once this shared UI is approved.

This is the functionality-first build. The GLB imported earlier is **not yet
packaged in the demo**; the current white procedural controller remains until
its model conversion is validated.


## Concept-style XMB layout (0.3)
The previous 3-column gray cards have been replaced with the requested
PlayStation-inspired screen built from native SwiftUI controls:

- Landscape: gradient Nikaido Studio title + live controller/battery status,
  five glowing category buttons at left, a larger 3D center controller, RGB
  effects at right and an interactive bottom configuration bar.
- Lights: twelve real RGB styles, intensity and animation speed, primary
  and secondary color swatches. The white 3D controller zooms in smoothly.
- Triggers: horizontal effect picker, upper-facing L2/R2 camera, orange
  labels, force and start-point sliders, L2/R2 selection and an actual
  Apply-to-both binding that writes BOTH trigger settings.
- Profile save/load/delete is unchanged and uses the injected bridge.
- Vibration: **explicitly labelled pending**, not represented as a working
  feature. Advanced shows actual bridge state, not fake connection data.
- Portrait uses a vertically scrollable stack with a horizontal menu.
- Accessible identifiers for navigation, effect selectors, both-side switch
  and hardware activation; Reduced Motion freezes the moving background.
- Original GameController guest and host remain untouched. The package
  still requires the production adapter before integrating into BloomBox.

Note: this version still uses the procedural DualSense. The separately
downloaded GLB has **not** been packaged into NikaidoKit. The model upgrade is
a subsequent asset step; do not mistake the concept renders for app assets.
