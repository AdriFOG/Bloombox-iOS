//
//  LCAppSettingsView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/9/16.
//

import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LCAppSettingsView: View {
    @State private var keychainReviewMessage: String?
    @State private var documentPickerCoordinator = DocumentPickerCoordinator()

    private class DocumentPickerCoordinator: NSObject, UIDocumentPickerDelegate {
        var onDocumentPicked: ((URL) -> Void)?

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onDocumentPicked?(url)
        }
    }
    
    private var appInfo : LCAppInfo
    private let containersOnly: Bool
    
    @ObservedObject private var model : LCAppModel
    

    @StateObject private var renameFolderInput = InputHelper()
    @StateObject private var moveToAppGroupAlert = YesNoHelper()
    @StateObject private var moveToPrivateDocAlert = YesNoHelper()
    @StateObject private var signUnsignedAlert = YesNoHelper()
    @StateObject private var addExternalNonLocalContainerWarningAlert = YesNoHelper()
    @State var choosingStorage = false
    
    @State private var errorShow = false
    @State private var errorInfo = ""
    @State private var networkNoticeVisible = false
    @State private var networkNoticeText = ""
    @State private var selectUnusedContainerSheetShow = false
    @State private var resetDataConfirmation = false
    @State private var resetInProgress = false
    @State private var resetResult: String?
    
    @EnvironmentObject private var sharedModel : SharedModel
    
    init(model: LCAppModel, containersOnly: Bool = false) {
        self.appInfo = model.appInfo
        self.containersOnly = containersOnly
        self._model = ObservedObject(wrappedValue: model)
    }
    
    var body: some View {
        if containersOnly {
            containerShortcut
                .alert("lc.common.error".loc, isPresented: $errorShow) {
                    Button("lc.common.ok".loc, role: .cancel) {}
                } message: {
                    Text(errorInfo)
                }
        } else {
            appSettingsForm
        }
    }

    @ViewBuilder
    private var containerShortcut: some View {
        if model.uiIsLocked {
            Text(BloomBoxL10n.isEnglish ? "Unlock this app first." : "Desbloquea esta app primero.")
                .foregroundStyle(.secondary)
                .navigationTitle(appInfo.displayName())
        } else if model.uiContainers.count == 1, let container = model.uiContainers.first {
            containerDetails(container)
        } else {
            List {
                if model.uiContainers.isEmpty {
                    Section {
                        Text(BloomBoxL10n.isEnglish ? "This app does not have a container yet." : "Esta app todavía no tiene un contenedor.")
                            .foregroundStyle(.secondary)
                        NavigationLink {
                            LCAppSettingsView(model: model)
                        } label: {
                            Text(BloomBoxL10n.isEnglish ? "Open app settings" : "Abrir ajustes de la app")
                        }
                    }
                } else {
                    Section(BloomBoxL10n.isEnglish ? "Choose a container" : "Elige un contenedor") {
                        ForEach(model.uiContainers, id: \.folderName) { container in
                            NavigationLink {
                                containerDetails(container)
                            } label: {
                                Label(container.name, systemImage: "shippingbox")
                            }
                        }
                    }
                }
            }
            .navigationTitle(appInfo.displayName())
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func containerDetails(_ container: LCContainer) -> some View {
        LCContainerView(container: container, uiDefaultDataFolder: $model.uiDefaultDataFolder, delegate: self)
    }

    private var appSettingsForm: some View {
        Form {
            Section("Revisión del llavero") {
                Button("Registrar revisión pendiente") {
                    do {
                        let saved = try BloomBoxKeychainReviewAdapter.record(app: appInfo, containers: model.uiContainers)
                        keychainReviewMessage = saved == nil ? "SideStore queda fuera de esta revisión." : "Pendiente: comprobar propiedad de grupos y claves no exportables. No se modificaron credenciales."
                    } catch {
                        keychainReviewMessage = "No se pudo guardar la revisión: \(error.localizedDescription)"
                    }
                }
                .accessibilityIdentifier("bloombox.security.keychainReview")
                if let keychainReviewMessage { Text(keychainReviewMessage).font(.footnote) }
            }
            Section {
                HStack {
                    Text("lc.appSettings.bundleId".loc)
                    Spacer()
                    Text(appInfo.relativeBundlePath)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
                HStack {
                    Text("lc.appSettings.remark".loc)
                    Spacer()
                    TextField("lc.appSettings.remarkPlaceholder".loc, text: $model.uiRemark)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.trailing)
                }
                if !model.uiIsShared {
                    Menu {
                        Picker(selection: $model.uiTweakFolder , label: Text("")) {
                            Label("lc.common.none".loc, systemImage: "nosign").tag(Optional<String>(nil))
                            ForEach(sharedModel.tweakFolderNames, id:\.self) { folderName in
                                Text(folderName).tag(Optional(folderName))
                            }
                        }
                    } label: {
                        HStack {
                            Text("lc.appSettings.tweakFolder".loc)
                                .foregroundColor(.primary)
                            Spacer()
                            Text(model.uiTweakFolder == nil ? "None" : model.uiTweakFolder!)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    
                    
                } else {
                    HStack {
                        Text("lc.appSettings.tweakFolder".loc)
                            .foregroundColor(.primary)
                        Spacer()
                        Text(model.uiTweakFolder == nil ? "lc.common.none".loc : model.uiTweakFolder!)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.trailing)
                    }
                }
                
                if !model.uiIsShared {
                    if LCUtils.isAppGroupAltStoreLike() || LCUtils.store() == .ADP {
                        Button("lc.appSettings.toSharedApp".loc) {
                            Task { await moveToAppGroup()}
                        }
                    }
                } else if sharedModel.multiLCStatus != 2 {
                    Button("lc.appSettings.toPrivateApp".loc) {
                        Task { await movePrivateDoc() }
                    }
                }
            } header: {
                Text("lc.common.data".loc)
            }
            
            if !(appInfo is BuiltInSideStoreAppInfo), let path = appInfo.relativeBundlePath {
                BloomBoxShareControls(guest: "\(model.bundleIdentifier):\(path)")
            }

            Section {
                BloomBoxMediaLabelPicker(bundleID: model.bundleIdentifier, isShared: model.uiIsShared)
            } header: {
                Text(BloomBoxL10n.isEnglish ? "Labels" : "Etiquetas")
            } footer: {
                Text(BloomBoxL10n.isEnglish
                    ? "Mark Music or Video to list this shared app in MediaBloom, even if it is not in the catalog. Private apps must be converted to Shared App before appearing."
                    : "Marca Música o Video para que una app compartida aparezca en MediaBloom, aunque no esté en el catálogo. Las apps privadas deben convertirse en compartidas primero.")
            }

            Section {
                BloomBoxSimultaneousAudioToggle(bundleID: model.bundleIdentifier)
            } header: {
                Text(BloomBoxL10n.isEnglish ? "Audio" : "Audio")
            } footer: {
                Text(BloomBoxL10n.isEnglish
                     ? "Allow the game's sound to mix with music playing in MediaBloom or another app. Restart this game to apply. Experimental: some audio engines or voice chats may not support it."
                     : "Permite que el sonido del juego se mezcle con música de MediaBloom u otra app. Vuelve a abrir el juego para aplicarlo. Experimental: algunos motores o chats de voz podrían no ser compatibles.")
            }

            Section {
                if !model.uiIsLocked && !model.uiIsHidden && !(appInfo is BuiltInSideStoreAppInfo) {
                    NavigationLink {
                        BloomMetalAppSettings(model: model)
                    } label: {
                        Label("BloomMetal", systemImage: "viewfinder")
                    }
                    .accessibilityIdentifier("bloombox.app.bloomMetal")
                }
                NavigationLink {
                    BloomBoxBackupView(model: model)
                } label: {
                    Label("Exportar / importar datos", systemImage: "externaldrive")
                }
            }

            Section {
                List{
                    ForEach(model.uiContainers.indices, id:\.self) { i in
                        NavigationLink {
                            containerDetails(model.uiContainers[i])
                        } label: {
                            Text(model.uiContainers[i].name)
                        }
                    }
                }
                if(model.uiContainers.count < SharedModel.keychainAccessGroupCount) {
                    Button {
                        Task{ await createFolder() }
                    } label: {
                        Text("lc.appSettings.newDataFolder".loc)
                    }
                    Button {
                        choosingStorage = true
                    } label: {
                        Text("lc.appSettings.selectExternalStorage".loc)
                    }
                    if(!model.uiIsShared) {
                        Button {
                            selectUnusedContainerSheetShow = true
                        } label: {
                            Text("lc.container.selectUnused".loc)
                        }
                    }
                }
                
            } header: {
                Text("lc.common.container".loc)
            }
            
            
            Section {
                Toggle(isOn: $model.uiHelperProcessesSupport) {
                    Text(BloomBoxL10n.isSpanish
                         ? "Permitir procesos auxiliares" : "Helper Process Support")
                }
                .disabled(model.uiIs32bit)
                Toggle(isOn: $model.uiIsJITNeeded) {
                    Text("lc.appSettings.launchWithJit".loc)
                }
                .disabled(model.uiIs32bit)
                if #available(iOS 26.0, *), model.uiIsJITNeeded, !model.uiIs32bit {
                    HStack {
                        Text("lc.appSettings.jit26.script".loc)
                        Spacer()
                        if let base64String = model.jitLaunchScriptJs, !base64String.isEmpty {
                            // Show a generic name since we're not storing the filename
                            Text("lc.appSettings.jit26.scriptLoaded".loc)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundColor(.primary)

                            Button(action: {
                                model.jitLaunchScriptJs = nil
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.gray)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        } else {
                            Text("No file selected")
                                .foregroundColor(.gray)
                        }
                        Button(action: {
                            // This will trigger the file picker
                            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.javaScript], asCopy: true)
                            picker.allowsMultipleSelection = false
                            documentPickerCoordinator.onDocumentPicked = { url in
                                do {
                                    let data = try Data(contentsOf: url)
                                    // Store the Base64-encoded string of the file content
                                    model.jitLaunchScriptJs = data.base64EncodedString()
                                } catch {
                                    errorInfo = "Failed to read file: \(error.localizedDescription)"
                                    errorShow = true
                                }
                            }
                            picker.delegate = documentPickerCoordinator

                            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                               let rootViewController = windowScene.windows.first?.rootViewController {
                                rootViewController.present(picker, animated: true)
                            }
                        }) {
                            Text("lc.common.select".loc)
                        }
                    }
                }
                if model.uiIs32bit {
                    Picker(selection: $model.uiSelected32BitEmulator) {
                        ForEach(sharedModel.arm32EmuApps, id: \.self) { app in
                            Text("lc.common.default".loc).tag("")
                            Text(app.appInfo.displayName()).tag(app.appInfo.relativeBundlePath!)
                        }
                    } label: {
                        Text("lc.appSettings.selected32BitEmulator".loc)
                    }
                }
            } footer: {

                    if #available(iOS 26.0, *), model.uiIsJITNeeded {
                        Text("lc.appSettings.launchWithJitDesc".loc + "\n" + "lc.appSettings.jit26.scriptDesc".loc)

                    } else {
                        Text("lc.appSettings.launchWithJitDesc".loc)
                    }
                
            }

            Section {
                Toggle(isOn: $model.uiIsLocked) {
                    Text("lc.appSettings.lockApp".loc)
                }
                .onChange(of: model.uiIsLocked, perform: { newValue in
                    Task { await model.setLocked(newLockState: newValue) }
                })

                if model.uiIsLocked {
                    Toggle(isOn: $model.uiIsHidden) {
                        Text("lc.appSettings.hideApp".loc)
                    }
                    .onChange(of: model.uiIsHidden, perform: { _ in
                        Task { await toggleHidden() }
                    })
                    .transition(.opacity.combined(with: .slide)) 
                }
            } footer: {
                if model.uiIsLocked {
                    Text("lc.appSettings.hideAppDesc".loc)
                        .transition(.opacity.combined(with: .slide))
                }
            }
            
            if #available(iOS 16.0, *) {
                Section {
                    Picker(selection: $model.uiIsMultitaskModeSpecificed) {
                        Text("lc.common.default".loc).tag(MultitaskSpecified.default)
                        Text("lc.common.no".loc).tag(MultitaskSpecified.no)
                        Text("lc.common.yes".loc).tag(MultitaskSpecified.yes)
                    } label: {
                        Text("lc.appBanner.multitask".loc)
                    }
                }
            }
            
            Section {
                NavigationLink {
                    if let detectedLanguages = model.supportedLanguages {
                        let manualLanguages = BloomBoxGuestLanguageCatalog.manualChoices
                            .filter { !detectedLanguages.contains($0) }
                        Form {
                            Picker(selection: $model.uiSelectedLanguage) {
                                Text("lc.common.auto".loc).tag("")

                                if !detectedLanguages.isEmpty {
                                    Section {
                                        ForEach(detectedLanguages, id: \.self) { language in
                                            VStack(alignment: .leading) {
                                                Text(Locale(identifier: language).localizedString(forIdentifier: language) ?? language)
                                                Text("\(Locale.current.localizedString(forIdentifier: language) ?? language) · \(language)")
                                                    .font(.footnote)
                                                    .foregroundStyle(.gray)
                                            }.tag(language)
                                        }
                                    } header: {
                                        Text(BloomBoxL10n.isEnglish ? "Detected in app" : "Detectados en la app")
                                    }
                                }

                                Section {
                                    ForEach(manualLanguages, id: \.self) { language in
                                        VStack(alignment: .leading) {
                                            Text(Locale(identifier: language).localizedString(forIdentifier: language) ?? language)
                                            Text("\(Locale.current.localizedString(forIdentifier: language) ?? language) · \(language)")
                                                .font(.footnote)
                                                .foregroundStyle(.gray)
                                        }.tag(language)
                                    }
                                    if !model.uiSelectedLanguage.isEmpty &&
                                        !detectedLanguages.contains(model.uiSelectedLanguage) &&
                                        !manualLanguages.contains(model.uiSelectedLanguage) {
                                        Text(model.uiSelectedLanguage).tag(model.uiSelectedLanguage)
                                    }
                                } header: {
                                    Text(BloomBoxL10n.isEnglish ? "Choose manually" : "Elegir manualmente")
                                }
                            } label: {
                                Text("lc.common.language".loc)
                            }
                            .pickerStyle(.inline)

                            Section {
                                Text(BloomBoxL10n.isEnglish
                                     ? "Close and reopen the app to apply the language. Manual selection requests a language; games using their own translation system may ignore it."
                                     : "Cierra y vuelve a abrir la app para aplicar el idioma. La selección manual solicita ese idioma; los juegos con un sistema de traducción propio pueden ignorarlo.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text("lc.common.loading".loc)
                            .onAppear() {
                                Task{ loadSupportedLanguages() }
                            }
                    }
                } label: {
                    HStack {
                        Text("lc.common.language".loc)
                        Spacer()
                        if model.uiSelectedLanguage == "" {
                            Text("lc.common.auto".loc)
                                .foregroundStyle(.gray)
                        } else {
                            Text(Locale.current.localizedString(forIdentifier: model.uiSelectedLanguage) ?? model.uiSelectedLanguage)
                                .foregroundStyle(.gray)
                        }
                    }
                    
                }
            }
            
            Section {
                Toggle(isOn: $model.uiFixFilePickerNew) {
                    Text("lc.appSettings.fixFilePickerNew".loc)
                }
                Toggle(isOn: $model.uiFixLocalNotification) {
                    Text("lc.appSettings.fixLocalNotification".loc)
                }
                if #available(iOS 26.0, *) {
                    Toggle(isOn: $model.uiFixBackgroundTaskIdentifiers) {
                        Text(BloomBoxL10n.isSpanish
                             ? "Corregir tareas en segundo plano"
                             : "Fix Background Processing Tasks")
                    }
                }
                Toggle(isOn: $model.uiUseLCBundleId) {
                    Text("lc.appSettings.useLCBundleId".loc)
                }
            } header: {
                Text("lc.appSettings.fixes".loc)
            } footer: {
                Text("lc.appSettings.useLCBundleIdDesc".loc)
            }
            
            if SharedModel.isPhone {
                Section {
                    Picker(selection: $model.uiOrientationLock) {
                        Text("lc.common.disabled".loc).tag(LCOrientationLock.Disabled)
                        Text("lc.apppSettings.orientationLock.landscape".loc).tag(LCOrientationLock.Landscape)
                        Text("lc.apppSettings.orientationLock.portrait".loc).tag(LCOrientationLock.Portrait)
                    } label: {
                        Text("lc.apppSettings.orientationLock".loc)
                    }
                }
            }
            
            Section {
                Toggle(isOn: $model.uiHideLiveContainer) {
                    Text("lc.appSettings.hideLiveContainer".loc)
                }

                Toggle(isOn: $model.uiDontInjectTweakLoader) {
                    Text("lc.appSettings.dontInjectTweakLoader".loc)
                }.disabled(model.uiTweakLoaderInjectFailed)
                
                if model.uiDontInjectTweakLoader {
                    Toggle(isOn: $model.uiDontLoadTweakLoader) {
                        Text("lc.appSettings.dontLoadTweakLoader".loc)
                    }
                }
                
            } footer: {
                Text("lc.appSettings.hideLiveContainerDesc".loc)
            }
            
            Section {
                Toggle(isOn: $model.uiNetworkBlocked) {
                    Label("Bloquear Internet (experimental)", systemImage: "wifi.slash")
                }
                .disabled(model.appInfo is BuiltInSideStoreAppInfo)
                .disabled(model.isAppRunning)
                .onChange(of: model.uiNetworkBlocked) { blocked in
                    networkNoticeText = blocked
                        ? "Esta app ya no contará con acceso a Internet cuando reinicies BloomBox."
                        : "Esta app volverá a tener acceso a Internet cuando reinicies BloomBox."
                    networkNoticeVisible = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } footer: {
                Text("Los cambios necesitan reiniciar BloomBox completamente: ciérralo desde el selector de apps y vuelve a abrirlo. iOS no permite un reinicio automático del proceso. El filtro es experimental y algunas conexiones, incluidas las de iCloud, pueden continuar.")
            }

            if #available(iOS 16.0, *) {
                Section {
                    Toggle(isOn: $model.uiClassicMode) {
                        Text("lc.appSettings.classicMode".loc)
                    }
                } footer: {
                    Text("lc.appSettings.classicModeDesc".loc)
                }
            }
            
            Section {
                Toggle(isOn: $model.uiSpoofSDKVersion) {
                    Text("lc.appSettings.spoofSDKVersion".loc)
                }
            } footer: {
                Text("lc.appSettings.fspoofSDKVersionDesc".loc)
            }

            
            Section {
                Toggle(isOn: $model.uiDoSymlinkInbox) {
                    Text("lc.appSettings.fixFilePicker".loc)
                }
            } footer: {
                Text("lc.appSettings.fixFilePickerDesc".loc)
            }
            
            Section {
                Button("lc.appSettings.forceSign".loc) {
                    Task { await forceResign() }
                }
                .disabled(model.isAppRunning)
            } footer: {
                Text("lc.appSettings.forceSignDesc".loc)
            }
            
            if !(appInfo is BuiltInSideStoreAppInfo) {
                Section {
                    Button(role: .destructive) {
                        resetDataConfirmation = true
                    } label: {
                        Label(BloomBoxL10n.isEnglish ? "Erase app data and cache" : "Borrar datos y caché",
                              systemImage: "trash")
                    }
                    .disabled(resetInProgress || model.isAppRunning ||
                              model.isSigningInProgress || model.isDataBackupInProgress ||
                              model.uiContainers.isEmpty)
                    .accessibilityIdentifier("bloombox.app-settings.reset-data")
                    if resetInProgress {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(BloomBoxL10n.isEnglish ? "Resetting app data…" : "Restableciendo datos…")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(BloomBoxL10n.isEnglish ? "App data" : "Datos de la app")
                } footer: {
                    Text(BloomBoxL10n.isEnglish
                         ? "Erases files, caches, saved games and accessible credentials in all this app's LiveContainer profiles. The IPA, BloomBox settings, shared App Groups, external files and cloud data are not erased."
                         : "Borra archivos, caché, partidas y credenciales accesibles de todos los perfiles de esta app. Conserva la IPA y los ajustes de BloomBox. No borra grupos compartidos, archivos externos ni datos de la nube.")
                }
            }

            Section {
                HStack {
                    Text("lc.appList.sort.lastLaunched".loc)
                    Spacer()
                    Text(formatDate(date: appInfo.lastLaunched))
                        .foregroundStyle(.gray)
                }
                HStack {
                    Text("lc.appList.sort.installationDate".loc)
                    Spacer()
                    Text(formatDate(date: appInfo.installationDate))
                        .foregroundStyle(.gray)
                }
            } header: {
                Text("lc.common.statistics".loc)
            }

        }
        .navigationTitle(appInfo.displayName())
        .navigationBarTitleDisplayMode(.inline)
        .alert(BloomBoxL10n.isEnglish ? "Erase data for this app?" : "¿Borrar todos los datos de esta app?",
               isPresented: $resetDataConfirmation) {
            Button(BloomBoxL10n.isEnglish ? "Erase everything" : "Borrar datos", role: .destructive) {
                Task { await resetAppData() }
            }
            Button(BloomBoxL10n.isEnglish ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(BloomBoxL10n.isEnglish
                 ? "All LiveContainer profiles for \(model.displayName) will lose their files, caches, local saved games and accessible keychain sessions. This cannot be undone. Back up anything important first. Shared App Groups and cloud data are not included."
                 : "Todos los perfiles de \(model.displayName) perderán sus archivos, caché, partidas locales y sesiones accesibles de Keychain. No se puede deshacer. Haz una copia antes. Los App Groups compartidos y la nube no están incluidos.")
        }
        .alert(BloomBoxL10n.isEnglish ? "App data" : "Datos de la app",
               isPresented: Binding(get: { resetResult != nil }, set: { if !$0 { resetResult = nil } })) {
            Button(BloomBoxL10n.isEnglish ? "OK" : "Aceptar", role: .cancel) { resetResult = nil }
        } message: {
            Text(resetResult ?? "")
        }
        .alert("Acceso a Internet actualizado", isPresented: $networkNoticeVisible) {
            Button("Entendido", role: .cancel) { }
        } message: {
            Text(networkNoticeText + "\n\nCierra y vuelve a abrir BloomBox para aplicar el cambio.")
        }
        .alert("lc.common.error".loc, isPresented: $errorShow) {
            Button("lc.common.ok".loc, action: {
            })
        } message: {
            Text(errorInfo)
        }
        
        .textFieldAlert(
            isPresented: $renameFolderInput.show,
            title: "lc.common.enterNewFolderName".loc,
            text: $renameFolderInput.initVal,
            placeholder: "",
            action: { newText in
                renameFolderInput.close(result: newText!)
            },
            actionCancel: {_ in
                renameFolderInput.close(result: "")
            }
        )
        .alert("lc.appSettings.toSharedApp".loc, isPresented: $moveToAppGroupAlert.show) {
            Button {
                self.moveToAppGroupAlert.close(result: true)
            } label: {
                Text("lc.common.move".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                self.moveToAppGroupAlert.close(result: false)
            }
        } message: {
            Text("lc.appSettings.toSharedAppDesc".loc)
        }
        .alert("lc.appSettings.toPrivateApp".loc, isPresented: $moveToPrivateDocAlert.show) {
            Button {
                self.moveToPrivateDocAlert.close(result: true)
            } label: {
                Text("lc.common.move".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                self.moveToPrivateDocAlert.close(result: false)
            }
        } message: {
            Text("lc.appSettings.toPrivateAppDesc".loc)
        }
        .alert("lc.appSettings.forceSign".loc, isPresented: $signUnsignedAlert.show) {
            Button {
                self.signUnsignedAlert.close(result: true)
            } label: {
                Text("lc.common.ok".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                self.signUnsignedAlert.close(result: false)
            }
        } message: {
            Text("lc.appSettings.signUnsignedDesc".loc)
        }
        .alert("lc.appSettings.addExternalNonLocalContainer".loc, isPresented: $addExternalNonLocalContainerWarningAlert.show) {
            Button {
                self.addExternalNonLocalContainerWarningAlert.close(result: true)
            } label: {
                Text("lc.common.continue".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                self.addExternalNonLocalContainerWarningAlert.close(result: false)
            }
        } message: {
            Text("lc.appSettings.addExternalNonLocalContainerWarningAlert".loc)
        }
        .sheet(isPresented: $selectUnusedContainerSheetShow) {
            LCSelectContainerView(isPresent: $selectUnusedContainerSheetShow, delegate: self)
        }
        .fileImporter(isPresented: $choosingStorage, allowedContentTypes: [.folder]) { result in
            Task { await importDataStorage(result: result) }
        }
    }

    @MainActor
    private func resetAppData() async {
        guard !resetInProgress else { return }
        do {
            // Validate every linked profile before touching any user data.
            // This includes hidden guest apps, to prevent shared-folder wipes.
            let plan = try BloomBoxAppDataReset.plan(
                for: model, installedApps: sharedModel.apps + sharedModel.hiddenApps
            )
            resetInProgress = true
            model.isDataBackupInProgress = true
            defer {
                model.isDataBackupInProgress = false
                resetInProgress = false
            }
            try await Task.detached(priority: .utility) {
                try BloomBoxAppDataReset.perform(plan)
            }.value
            resetResult = BloomBoxL10n.isEnglish
                ? "Local data and accessible credentials were erased from \(plan.targets.count) profile(s). The app stays installed. Shared App Groups and cloud data may remain."
                : "Se borraron datos locales y credenciales accesibles de \(plan.targets.count) perfil(es). La app sigue instalada. Los App Groups compartidos y datos en la nube pueden permanecer."
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    func createFolder() async {
        let newName = NSUUID().uuidString
        guard let displayName = await renameFolderInput.open(initVal: newName), displayName != "" else {
            return
        }
        let fm = FileManager()
        let dest : URL
        if model.uiIsShared {
            dest = LCPath.lcGroupDataPath.appendingPathComponent(newName)
        } else {
            dest = LCPath.dataPath.appendingPathComponent(newName)
        }
        
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: false)
        } catch {
            errorShow = true
            errorInfo = error.localizedDescription
            return
        }
        
        sharedModel.appDataFolderNames.append(newName)
        let newContainer = LCContainer(folderName: newName, name: displayName, isShared: model.uiIsShared)
        // assign keychain group
        var keychainGroupSet : Set<Int> = Set(minimumCapacity: 3)
        for i in 0..<SharedModel.keychainAccessGroupCount {
            keychainGroupSet.insert(i)
        }
        for container in model.uiContainers {
            keychainGroupSet.remove(container.keychainGroupId)
        }
        guard let freeKeyChainGroup = keychainGroupSet.randomElement() else {
            errorInfo = "lc.container.notEnoughKeychainGroup".loc
            errorShow = true
            return
        }
        
        model.uiContainers.append(newContainer)
        if model.uiSelectedContainer == nil {
            model.uiSelectedContainer = newContainer;
        }
        if model.uiDefaultDataFolder == nil {
            model.uiDefaultDataFolder = newName
            appInfo.dataUUID = newName
        }
        appInfo.containers = model.uiContainers;
        newContainer.makeLCContainerInfoPlist(appIdentifier: appInfo.bundleIdentifier()!, keychainGroupId: freeKeyChainGroup)
    }
    
    func importDataStorage(result: Result<URL, any Error>) async {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else {
                errorInfo = "unable to access directory, startAccessingSecurityScopedResource returns false"
                errorShow = true
                return
            }
            let path = url.path
            let fm = FileManager.default
            let _ = try fm.contentsOfDirectory(atPath: path)

            let v = try url.resourceValues(forKeys: [
                .volumeIsLocalKey,
                .volumeIsInternalKey,
            ])
            if !(v.volumeIsLocal == true && v.volumeIsInternal == true) {
                guard let doAdd = await addExternalNonLocalContainerWarningAlert.open(), doAdd else {
                    return
                }
            }
            
            guard let bookmark = LCUtils.bookmark(for: url) else {
                errorInfo = "Unable to generate a bookmark for the selected URL!"
                errorShow = true
                return
            }
            
            var container: LCContainer? = nil
            if fm.fileExists(atPath: url.appendingPathComponent("LCContainerInfo.plist").path) {
                let plistInfo = try PropertyListSerialization.propertyList(from: Data(contentsOf: url.appendingPathComponent("LCContainerInfo.plist")), format: nil)
                if let plistInfo = plistInfo as? [String : Any] {
                    let name = plistInfo["folderName"] as? String ?? url.lastPathComponent
                    container = LCContainer(infoDict: ["folderName": url.lastPathComponent, "name": name, "bookmarkData":bookmark], isShared: false)
                }
            }
            if container == nil {
                // it's an empty folder, we assign a new keychain group to it.
                container = LCContainer(infoDict: ["folderName": url.lastPathComponent, "name": url.lastPathComponent, "bookmarkData": bookmark], isShared: false)
                // assign keychain group
                var keychainGroupSet : Set<Int> = Set(minimumCapacity: 3)
                for i in 0..<SharedModel.keychainAccessGroupCount {
                    keychainGroupSet.insert(i)
                }
                for container in model.uiContainers {
                    keychainGroupSet.remove(container.keychainGroupId)
                }
                guard let freeKeyChainGroup = keychainGroupSet.randomElement() else {
                    errorInfo = "lc.container.notEnoughKeychainGroup".loc
                    errorShow = true
                    return
                }
                
//                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    if container!.bookmarkResolved {
                        container!.makeLCContainerInfoPlist(appIdentifier: appInfo.bundleIdentifier()!, keychainGroupId: freeKeyChainGroup)
                    }
//                }
            }
            model.uiContainers.append(container!)
            appInfo.containers = model.uiContainers;
            if model.uiSelectedContainer == nil {
                model.uiSelectedContainer = container;
            }
            if model.uiDefaultDataFolder == nil {
                model.uiDefaultDataFolder = url.lastPathComponent
                appInfo.dataUUID = url.lastPathComponent
            }

        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }

    func moveToAppGroup() async {
        for container in appInfo.containers {
            if let runningLC = LCSharedUtils.getContainerUsingLCScheme(withFolderName: container.folderName) {
                errorInfo = "lc.appSettings.appOpenInOtherLc %@ %@".localizeWithFormat(runningLC, runningLC)
                errorShow = true
                return
            }
        }
        
        guard let result = await moveToAppGroupAlert.open(), result else {
            return
        }
        
        do {
            try LCPath.ensureAppGroupPaths()

            var moves: [(URL, URL)] = [];
            moves.append((
                URL(fileURLWithPath: appInfo.bundlePath()),
                LCPath.lcGroupBundlePath.appendingPathComponent(appInfo.relativeBundlePath)
            ))
            for container in model.uiContainers {
                if container.storageBookMark != nil {
                    continue
                }
                
                moves.append((
                    LCPath.dataPath.appendingPathComponent(container.folderName),
                    LCPath.lcGroupDataPath.appendingPathComponent(container.folderName)
                ))
            }
            if let tweakFolder = appInfo.tweakFolder, tweakFolder.count > 0 {
                moves.append((
                    LCPath.tweakPath.appendingPathComponent(tweakFolder),
                    LCPath.lcGroupTweakPath.appendingPathComponent(tweakFolder)
                ))
            }
            
            try LCUtils.moveFilesAtomicallyAfterPreflight(moves)
            
            for container in model.uiContainers {
                if container.storageBookMark != nil {
                    continue
                }
                sharedModel.appDataFolderNames.removeAll(where: { s in
                    return s == container.folderName
                })
                container.isShared = true
            }
            
            if let tweakFolder = appInfo.tweakFolder, tweakFolder.count > 0 {
                sharedModel.tweakFolderNames.removeAll(where: { s in
                    return s == tweakFolder
                })
            }
            
            appInfo.setBundlePath(LCPath.lcGroupBundlePath.appendingPathComponent(appInfo.relativeBundlePath).path)
            appInfo.isShared = true
            model.uiIsShared = true
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func movePrivateDoc() async {
        for container in appInfo.containers {
            if let runningLC = LCSharedUtils.getContainerUsingLCScheme(withFolderName: container.folderName) {                
                errorInfo = "lc.appSettings.appOpenInOtherLc %@ %@".localizeWithFormat(runningLC, runningLC)
                errorShow = true
                return
            }
        }

        guard let result = await moveToPrivateDocAlert.open(), result else {
            return
        }
        
        do {
            var moves: [(URL, URL)] = [];
            moves.append((
                URL(fileURLWithPath: appInfo.bundlePath()),
                LCPath.bundlePath.appendingPathComponent(appInfo.relativeBundlePath)
            ))
            for container in model.uiContainers {
                if container.storageBookMark != nil {
                    continue
                }
                moves.append((
                    LCPath.lcGroupDataPath.appendingPathComponent(container.folderName),
                    LCPath.dataPath.appendingPathComponent(container.folderName)
                ))
            }
            if let tweakFolder = appInfo.tweakFolder, tweakFolder.count > 0 {
                moves.append((
                    LCPath.lcGroupTweakPath.appendingPathComponent(tweakFolder),
                    LCPath.tweakPath.appendingPathComponent(tweakFolder)
                ))
            }
            
            try LCUtils.moveFilesAtomicallyAfterPreflight(moves)
            
            for container in model.uiContainers {
                if container.storageBookMark != nil {
                    continue
                }
                sharedModel.appDataFolderNames.append(container.folderName)
            }
            if let tweakFolder = appInfo.tweakFolder, tweakFolder.count > 0 {
                sharedModel.tweakFolderNames.append(tweakFolder)
                model.uiTweakFolder = tweakFolder
            }
            
            appInfo.setBundlePath(LCPath.bundlePath.appendingPathComponent(appInfo.relativeBundlePath).path)
            appInfo.isShared = false
            model.uiIsShared = false
            for container in model.uiContainers {
                container.isShared = false
            }
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func loadSupportedLanguages() {
        do {
            try model.loadSupportedLanguages()
        } catch {
            errorShow = true
            errorInfo = error.localizedDescription
            return
        }
    }
    
    func toggleHidden() async {
        await model.toggleHidden()
    }
    
    func forceResign() async {
        if model.uiDontSign {
            guard let result = await signUnsignedAlert.open(), result else {
                return
            }
            model.uiDontSign = false
        }
        
        do {
            try await model.forceResign()
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }
    
    func formatDate(date: Date?) -> String {
        guard let date else {
            return "lc.common.unknown".loc
        }
        
        let formatter1 = DateFormatter()
        formatter1.dateStyle = .short
        formatter1.timeStyle = .medium
        return formatter1.string(from: date)
    
    }
}



extension LCAppSettingsView : LCContainerViewDelegate {
    func getBundleId() -> String {
        return model.appInfo.bundleIdentifier()!
    }
    
    func unbindContainer(container: LCContainer) {
        model.uiContainers.removeAll { c in
            c === container
        }
        
        // if the deleted container is the default one, we change to another one
        if container.folderName == model.uiDefaultDataFolder && !model.uiContainers.isEmpty{
            setDefaultContainer(container: model.uiContainers[0])
        }
        // if the deleted container is the selected one, we change to the default one
        if model.uiSelectedContainer === container && !model.uiContainers.isEmpty {
            for container in model.uiContainers {
                if container.folderName == model.uiDefaultDataFolder {
                    model.uiSelectedContainer = container
                    break
                }
            }
        }
        
        if model.uiContainers.isEmpty {
            model.uiSelectedContainer = nil
            model.uiDefaultDataFolder = nil
            appInfo.dataUUID = nil
        }
        appInfo.containers = model.uiContainers
    }
    
    func setDefaultContainer(container newDefaultContainer: LCContainer ) {
        if model.uiSelectedContainer?.folderName == model.uiDefaultDataFolder {
            model.uiSelectedContainer = newDefaultContainer
        }
        
        appInfo.dataUUID = newDefaultContainer.folderName
        model.uiDefaultDataFolder = newDefaultContainer.folderName
    }
    
    func saveContainer(container: LCContainer) {
        container.makeLCContainerInfoPlist(appIdentifier: appInfo.bundleIdentifier()!, keychainGroupId: container.keychainGroupId)
        appInfo.containers = model.uiContainers
        model.objectWillChange.send()
    }
    
    func getSettingsBundle() -> Bundle? {
        return Bundle(url: URL(fileURLWithPath: appInfo.bundlePath()).appendingPathComponent("Settings.bundle"))
    }
    
    func getContainerURL(container: LCContainer) -> URL {
        let preferencesFolderUrl = container.containerURL.appendingPathComponent("Library/Preferences")
        let fm = FileManager.default
        do {
            let doExist = fm.fileExists(atPath: preferencesFolderUrl.path)
            if !doExist {
                try fm.createDirectory(at: preferencesFolderUrl, withIntermediateDirectories: true)
            }

        } catch {
            errorInfo = "Cannot create Library/Preferences folder!".loc
            errorShow = true
        }
        return container.containerURL
    }
    
}

extension LCAppSettingsView : LCSelectContainerViewDelegate {
    func addContainers(containers: Set<String>) {
        if containers.count + model.uiContainers.count > SharedModel.keychainAccessGroupCount {
            errorInfo = "lc.container.tooMuchContainers".loc
            errorShow = true
            return
        }
        
        for folderName in containers {
            let newContainer = LCContainer(folderName: folderName, name: folderName, isShared: false)
            newContainer.loadName()
            if newContainer.keychainGroupId == -1 {
                // assign keychain group for old containers
                var keychainGroupSet : Set<Int> = Set(minimumCapacity: SharedModel.keychainAccessGroupCount)
                for i in 0..<SharedModel.keychainAccessGroupCount {
                    keychainGroupSet.insert(i)
                }
                for container in model.uiContainers {
                    keychainGroupSet.remove(container.keychainGroupId)
                }
                guard let freeKeyChainGroup = keychainGroupSet.randomElement() else {
                    errorInfo = "lc.container.notEnoughKeychainGroup".loc
                    errorShow = true
                    return
                }
                newContainer.makeLCContainerInfoPlist(appIdentifier: appInfo.bundleIdentifier()!, keychainGroupId: freeKeyChainGroup)
            }

            
            model.uiContainers.append(newContainer)
            if model.uiSelectedContainer == nil {
                model.uiSelectedContainer = newContainer;
            }
            if model.uiDefaultDataFolder == nil {
                model.uiDefaultDataFolder = folderName
                appInfo.dataUUID = folderName
            }


        }
        appInfo.containers = model.uiContainers;

    }
}


// A host-side label picker. Writing to LC's shared App Group lets a second,
// separately installed MediaBloom instance read the preference by bundle ID.
private struct BloomBoxMediaLabelPicker: View {
    let isShared: Bool

    @AppStorage private var selection: String

    init(bundleID: String, isShared: Bool) {
        self.isShared = isShared
        _selection = AppStorage(
            wrappedValue: BloomBoxMediaTag.automatic.rawValue,
            BloomBoxMediaTagStore.key(for: bundleID),
            store: LCUtils.appGroupUserDefault
        )
    }

    var body: some View {
        Picker(BloomBoxL10n.isEnglish ? "MediaBloom label" : "Etiqueta de MediaBloom",
               selection: $selection) {
            Text(BloomBoxL10n.isEnglish ? "Automatic" : "Automático")
                .tag(BloomBoxMediaTag.automatic.rawValue)
            Text(BloomBoxL10n.isEnglish ? "Music" : "Música")
                .tag(BloomBoxMediaTag.music.rawValue)
            Text(BloomBoxL10n.isEnglish ? "Video" : "Video")
                .tag(BloomBoxMediaTag.video.rawValue)
            Text(BloomBoxL10n.isEnglish ? "Not media" : "No es multimedia")
                .tag(BloomBoxMediaTag.excluded.rawValue)
        }
        if !isShared {
            Label(BloomBoxL10n.isEnglish
                  ? "This app must be shared before MediaBloom can open it."
                  : "Comparte esta app antes de abrirla desde MediaBloom.",
                  systemImage: "square.on.square")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}


// The flag is applied in BloomBox's native guest bootstrap, not by setting
// AVAudioSession on the host UI. It never modifies game installations.
private struct BloomBoxSimultaneousAudioToggle: View {
    @AppStorage private var enabled: Bool

    init(bundleID: String) {
        _enabled = AppStorage(
            wrappedValue: false,
            BloomBoxAudioMixStore.key(for: bundleID),
            store: LCUtils.appGroupUserDefault
        )
    }

    var body: some View {
        Toggle(isOn: $enabled) {
            Label(BloomBoxL10n.isEnglish
                  ? "Allow simultaneous audio"
                  : "Permitir audio simultáneo", systemImage: "waveform")
        }
        .tint(.purple)
    }
}

private struct BloomBoxShareControls: View {
    @AppStorage private var files: Bool
    @AppStorage private var links: Bool

    init(guest: String) {
        _files = AppStorage(wrappedValue: true, "BloomBox.Share.file.\(guest)", store: LCUtils.appGroupUserDefault)
        _links = AppStorage(wrappedValue: true, "BloomBox.Share.link.\(guest)", store: LCUtils.appGroupUserDefault)
    }

    var body: some View {
        Section {
            Toggle(BloomBoxL10n.isEnglish ? "Receive files" : "Recibir archivos", isOn: $files)
            Toggle(BloomBoxL10n.isEnglish ? "Receive links" : "Recibir enlaces", isOn: $links)
        } header: {
            Text(BloomBoxL10n.isEnglish ? "Share with BloomBox" : "Compartir con BloomBox")
        } footer: {
            Text(BloomBoxL10n.isEnglish
                 ? "Only applies to new deliveries from the BloomBox share extension to this app and its containers. iOS permissions are unchanged."
                 : "Solo afecta a nuevas entregas desde la extensión de BloomBox a esta app y sus contenedores. Los permisos de iOS se mantienen.")
        }
    }
}
