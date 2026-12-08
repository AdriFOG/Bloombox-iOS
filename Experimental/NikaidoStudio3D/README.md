# Nikaido Studio 3D — experimental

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

## Navigation

- **Inicio**: complete white low-poly model, slow float.
- **Luces**: continuous camera zoom near the lightbar. Twelve demo RGB styles and brightness/speed previews.
- **Gatillos**: model tilts and moves down while the settings panel rises; L2/R2 effects are preview settings only.
- **Perfiles**: return to full-frame view; profile controls stored in the demo app's own UserDefaults.

Landscape shows categories on the left, model center, options on the right. Portrait stacks these regions at readable sizes. Reduced Motion disables idle movement and camera transitions.

The demo matches the production raw-value names for \`lightStyle\` and trigger modes, but **physical effects and game launch stay in BloomBox** until we explicitly integrate the shared module. Do not claim that the standalone app maintains effects during guest launch.
