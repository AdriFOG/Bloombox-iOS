import SwiftUI
import Combine

struct BloomMetalModule: View {
    var body: some View {
        Form {
            Section {
                NavigationLink {
                    BloomMetalLab()
                } label: {
                    Label("BloomMetal Lab", systemImage: "viewfinder")
                }
                .accessibilityIdentifier("bloombox.metal.lab")
                NavigationLink {
                    BloomMetalFPSView()
                } label: {
                    Label(bloomMetalText("FPS del laboratorio", "Lab FPS"), systemImage: "speedometer")
                }
                .accessibilityIdentifier("bloombox.metal.fps")
                NavigationLink {
                    BloomMetalRetroGuide(preset: .original)
                } label: {
                    Label("RetroArch · Metal & Slang", systemImage: "gamecontroller")
                }
            } footer: {
                Text(bloomMetalText("El laboratorio solo procesa su propia escena. En los ajustes de una app puedes guardar preferencias locales para su contenedor.",
                                    "The lab only processes its own scene. Open an app’s settings to save local preferences for its container."))
            }
        }
        .navigationTitle("BloomMetal")
    }
}

private struct BloomMetalRetroGuide: View {
    let preset: BloomMetal.RetroPreset

    var body: some View {
        Form {
            Section("Metal") {
                Text(bloomMetalText("FPS de RetroArch: no disponible. El controlador Metal no entrega a BloomBox confirmaciones de presentación ni datos de interpolación.",
                                    "RetroArch FPS unavailable. The Metal driver does not provide BloomBox with presentation confirmations or interpolation data."))
                Text(bloomMetalText("En RetroArch, anota el controlador actual. En Ajustes → Controladores → Vídeo, elige metal solo si aparece. Guarda la configuración y reinicia RetroArch.",
                                    "In RetroArch, note the current driver. In Settings → Drivers → Video, select metal only if listed. Save the configuration and restart RetroArch."))
                Text(bloomMetalText("Prueba mGBA o Gambatte. Comprueba el controlador tras cargar el núcleo. Permite el cambio de controlador si un núcleo necesita OpenGL o Vulkan.",
                                    "Try mGBA or Gambatte. Check the driver after loading the core. Allow driver switching if a core needs OpenGL or Vulkan."))
                Text(bloomMetalText("El controlador del frontend puede afectar a todos los juegos del contenedor. BloomBox no puede confirmar qué controlador está activo.",
                                    "The frontend driver can affect all games in the container. BloomBox cannot confirm the active driver."))
            }
            Section(bloomMetalText("Ajuste manual", "Manual setup")) {
                if preset == .original || preset == .integer {
                    Text(bloomMetalText("Píxel exacto · Activa la escala entera y desactiva el suavizado bilineal. Conserva la proporción original.",
                                        "Pixel art · Enable integer scaling and disable bilinear smoothing. Keep the original aspect ratio."))
                }
                if preset == .original || preset == .smooth {
                    Text(bloomMetalText("Suave · Activa el filtrado bilineal. Comprueba que el texto siga siendo legible.",
                                        "Smooth · Enable bilinear filtering. Check that text remains legible."))
                }
                if preset == .original || preset == .slang {
                    Text(bloomMetalText("Menú rápido → Shaders → Cargar preset. Elige un .slangp local de confianza y guárdalo por juego o núcleo. Empieza con un solo paso.",
                                        "Quick Menu → Shaders → Load Preset. Choose a trusted local .slangp and save it per game or core. Start with one pass."))
                }
                Text(bloomMetalText("Para volver atrás, elimina el preset automático del juego y restaura el controlador anterior. Mantén el reloj y el audio del núcleo. Los subframes repetidos no son imágenes interpoladas.",
                                    "To revert, remove the game’s automatic preset and restore the previous driver. Keep core timing and audio intact. Repeated subframes are not interpolated frames."))
                Link(bloomMetalText("Guía oficial de shaders", "Official shader guide"),
                     destination: URL(string: "https://docs.libretro.com/guides/shaders/")!)
            }
        }
        .navigationTitle("RetroArch")
    }
}

@MainActor
struct BloomMetalAppSettings: View {
    @ObservedObject var model: LCAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var profileID = BloomBoxProfileStore.active.id

    // Read only. containerForLaunch can create a container, which must never happen here.
    private func scope(_ folder: String) -> BloomMetal.Scope? {
        guard !model.uiIsHidden, !model.uiIsLocked, !model.appInfo.isHidden, !model.appInfo.isLocked,
              !(model.appInfo is BuiltInSideStoreAppInfo),
              let path = model.appInfo.relativeBundlePath, !path.isEmpty,
              let bundleID = model.appInfo.bundleIdentifier(), !bundleID.isEmpty,
              BloomBoxProfileStore.active.id == profileID,
              let owned = model.uiContainers.first(where: { $0.folderName == folder }),
              owned.appIdentifier == bundleID else { return nil }
        let key = (model.uiIsShared ? "shared/" : "private/") + path + "/" + bundleID
        if profileID == BloomBoxUserProfile.primaryID {
            guard !owned.name.hasPrefix("[BloomBox:"),
                  !BloomBoxProfileStore.profiles.contains(where: {
                      $0.id != profileID && BloomBoxProfileStore.mapping(for: $0.id, appKey: key) == folder
                  }) else { return nil }
        } else if BloomBoxProfileStore.mapping(for: profileID, appKey: key) != folder {
            return nil
        }
        let result = BloomMetal.Scope(profile: profileID, installation: key, bundle: bundleID,
                                     version: model.appInfo.version() ?? "unknown", container: folder,
                                     installed: model.appInfo.installationDate)
        return result.key == nil ? nil : result
    }

    var body: some View {
        let eligible = model.uiContainers.filter { scope($0.folderName) != nil }
        return List {
            Section(bloomMetalText("Contenedores del perfil", "Profile containers")) {
                if eligible.isEmpty {
                    Text(bloomMetalText("No hay un contenedor accesible para este perfil.",
                                        "No accessible container for this profile."))
                }
                ForEach(eligible, id: \.folderName) { container in
                    if let identity = scope(container.folderName) {
                        NavigationLink {
                            BloomMetalPreferences(model: model, scope: identity,
                                valid: { scope(identity.container) == identity })
                                .id(identity.key)
                        } label: {
                            Label(container.name, systemImage: "shippingbox")
                        }
                    }
                }
            }
        }
        .navigationTitle("BloomMetal")
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxProfileStore.didActivate)) { _ in dismiss() }
    }
}

@MainActor
private struct BloomMetalPreferences: View {
    @ObservedObject var model: LCAppModel
    let scope: BloomMetal.Scope
    let valid: () -> Bool
    @State private var profile = BloomMetal.Profile()
    @State private var ready = false
    @Environment(\.dismiss) private var dismiss

    private var adapter: BloomMetal.Adapter {
        guard valid() else { return .none }
        return .guest(bundleID: model.bundleIdentifier,
                      schemes: (model.appInfo.urlSchemes() as? [String]) ?? [], visible: true)
    }

    private var guide: BloomMetal.RetroPreset {
        // Guidance is independent of host GPU support. Never infer the guest's renderer.
        let plan = BloomMetal.Plan.resolve(adapter: adapter, profile: profile, device: .init(),
                                           budget: .current, recovering: false)
        if case .guide(let preset) = plan { return preset }
        return .original
    }

    private func setting<Value>(_ key: WritableKeyPath<BloomMetal.Profile, Value>) -> Binding<Value> {
        Binding(get: { profile[keyPath: key] }, set: { value in
            guard ready, valid() else { return }
            var updated = profile
            updated[keyPath: key] = value
            updated.save(scope, in: .standard)
            profile = updated
        })
    }

    var body: some View {
        Form {
            if valid() && ready {
                Section {
                    Text(bloomMetalText("Salida de la app sin cambios. Este perfil solo recuerda una prueba del laboratorio y, si procede, una guía manual.",
                                        "App output stays unchanged. This profile only remembers a lab test and, when applicable, a manual guide."))
                    Text(bloomMetalText("FPS de la app: no disponible. No hay un adaptador de presentación conectado.",
                                        "App FPS unavailable. No presentation adapter is connected."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Picker(bloomMetalText("Vista previa", "Preview"), selection: setting(\.preview)) {
                        ForEach(BloomMetal.Effect.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    NavigationLink {
                        BloomMetalLab(preview: profile.preview).id(profile.preview)
                    } label: {
                        Label("BloomMetal Lab", systemImage: "viewfinder")
                    }
                }
                if adapter == .retroArchGuide {
                    Section("RetroArch") {
                        Picker(bloomMetalText("Guía", "Guide"), selection: setting(\.preset)) {
                            Text(bloomMetalText("Todas las opciones", "All options")).tag(BloomMetal.RetroPreset.original)
                            Text(bloomMetalText("Píxel exacto", "Pixel art")).tag(BloomMetal.RetroPreset.integer)
                            Text(bloomMetalText("Suave", "Smooth")).tag(BloomMetal.RetroPreset.smooth)
                            Text("Slang").tag(BloomMetal.RetroPreset.slang)
                        }
                        NavigationLink {
                            BloomMetalRetroGuide(preset: guide)
                        } label: {
                            Text(bloomMetalText("Ver instrucciones", "View instructions"))
                        }
                    }
                }
                Button(bloomMetalText("Restablecer este perfil", "Reset this profile"), role: .destructive) {
                    guard valid() else { return }
                    profile = .init()
                    profile.save(scope, in: .standard)
                }
            } else {
                Text(bloomMetalText("Perfil no disponible", "Profile unavailable"))
            }
        }
        .navigationTitle("BloomMetal")
        .onAppear {
            guard valid() else { dismiss(); return }
            profile = .read(scope, in: .standard)
            ready = true
        }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxProfileStore.didActivate)) { _ in dismiss() }
    }
}
