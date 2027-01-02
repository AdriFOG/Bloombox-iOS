import SwiftUI

struct LCStorageManagementView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model: LCStorageManagementModel
    @State private var refreshed = false
    private let reuseSnapshot: Bool

    @State private var showApps = false
    @State private var showFiles = false
    @State private var showOther = false
    @State private var ringProgress: CGFloat = 0
    @State private var cardsVisible = false
    @State private var cleanGlow = false

    @State private var pendingClean: CleanKind?
    @State private var working = false
    @State private var resultMessage: String?
    @State private var errorMessage: String?

    @State private var secretTaps = 0
    @State private var lastSecretTap = Date.distantPast
    @State private var secretUnlocked = false
    @State private var confirmFactoryWipe = false
    @State private var factoryReport: String?

    private enum CleanKind {
        case temporary, cache, all
    }

    init(model: LCStorageManagementModel? = nil) {
        _model = StateObject(wrappedValue: model ?? LCStorageManagementModel())
        reuseSnapshot = model != nil
    }

    var body: some View {
        ZStack {
            BloomStorageBackdrop()
            ScrollView {
                VStack(spacing: 14) {
                    header
                    ring
                    categoryCard
                    if let error = model.errorInfo ?? errorMessage {
                        Text(error)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.58))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("bloombox.storage.error")
                    }
                    if model.isCalculating && model.breakdown == nil {
                        ProgressView(text("Midiendo el espacio…", "Measuring storage…"))
                            .tint(.white)
                            .foregroundStyle(.white)
                    }
                    actionButtons
                    cleanButton
                    cleanCaption
                    if secretUnlocked {
                        factoryButton
                    }
                    if let resultMessage {
                        Text(resultMessage)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                // Keep the last controls above the current bottom menu.
                // The current bottom menu can be as tall as the classic dock
                // plus the home indicator. Keep the footer scrollable above it.
                .padding(.bottom, 200)
            }
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .background(
            Group {
                NavigationLink(destination: BloomStorageAppsView(model: model, refresh: refresh), isActive: $showApps) { EmptyView() }
                NavigationLink(destination: BloomStorageOtherFilesView(model: model, refresh: refresh), isActive: $showOther) { EmptyView() }
            }
            .hidden()
        )
        .sheet(isPresented: $showFiles) {
            BloomBoxFilesHubView()
        }
        .alert(confirmTitle, isPresented: Binding(
            get: { pendingClean != nil },
            set: { if !$0 { pendingClean = nil } }
        )) {
            Button(text("Borrar", "Delete"), role: .destructive) {
                let kind = pendingClean
                pendingClean = nil
                Task { await runClean(kind) }
            }
            Button(text("Cancelar", "Cancel"), role: .cancel) { pendingClean = nil }
        } message: {
            Text(confirmMessage)
        }
        .alert(text("¿Borrar todos los datos de BloomBox?", "Delete all BloomBox data?"), isPresented: $confirmFactoryWipe) {
            Button(text("Borrar todo", "Delete everything"), role: .destructive) {
                Task { await runFactoryWipe() }
            }
            Button(text("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(text(
                "Se borrarán todas las apps, sus datos, configuraciones, cuentas, cookies, emparejamiento y credenciales de BloomBox, incluido SideStore integrado. No se puede deshacer. La app instalada se conserva para poder abrirla. Después hay que cerrar BloomBox y volver a abrirlo.",
                "This deletes every BloomBox app, its data, settings, accounts, cookies, pairing and credentials, including embedded SideStore. This cannot be undone. The installed app stays so it can still open. Then close BloomBox and open it again."
            ))
        }
        .alert(text("Borrado preparado", "Wipe prepared"), isPresented: Binding(
            get: { factoryReport != nil },
            set: { if !$0 { factoryReport = nil } }
        )) {
            Button(text("Aceptar", "OK"), role: .cancel) { factoryReport = nil }
        } message: {
            Text(factoryReport ?? "")
        }
        .task {
            if !refreshed {
                if !reuseSnapshot || model.breakdown == nil { await refresh() }
                refreshed = true
            }
            if let status = BloomBoxStorageFactoryWipe.consumeStatus() {
                if status == "ok" {
                    resultMessage = text(
                        "El borrado de prueba terminó. BloomBox quedó como en una instalación nueva.",
                        "The test wipe finished. BloomBox is ready as a fresh install."
                    )
                } else if status.hasPrefix("error:") {
                    errorMessage = String(status.dropFirst(6))
                }
            }
            playEntrance()
        }
        .accessibilityIdentifier("bloombox.storage.screen")
    }

    private var header: some View {
        HStack {
            circleButton(system: "chevron.left", label: text("Atrás", "Back")) { dismiss() }
            Spacer()
            Text("BloomStorage")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Spacer()
            circleButton(system: "arrow.clockwise", label: text("Analizar de nuevo", "Scan again")) {
                Task { await refresh() }
            }
            .disabled(model.isCalculating || working)
            .accessibilityIdentifier("bloombox.storage.refresh")
        }
    }

    private var ring: some View {
        let breakdown = model.breakdown
        let total = breakdown?.displayedTotalSize
        return ZStack {
            BloomStorageRing(
                bloomBox: breakdown?.bloomBoxSize ?? 0,
                apps: breakdown?.yourAppsSize ?? 0,
                other: breakdown?.otherFilesSize ?? 0,
                progress: ringProgress
            )
            VStack(spacing: 2) {
                Text(total.map(ringNumber) ?? "—")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(total.map(ringUnit) ?? text("Sin medición", "Not measured"))
                    .font(.system(size: 15, design: .rounded))
                    .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
            }
            .padding(.horizontal, 36)
        }
        .frame(width: 240, height: 240)
        .rotationEffect(.degrees(reduceMotion ? 0 : (1 - Double(ringProgress)) * -200))
        .scaleEffect(reduceMotion ? 1 : (0.7 + 0.3 * ringProgress))
        .opacity(reduceMotion ? 1 : Double(ringProgress))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(ringAccessibility)
    }

    private var categoryCard: some View {
        VStack(spacing: 0) {
            categoryRow(
                title: "BloomBox",
                subtitle: text("La app", "The app"),
                size: model.breakdown?.bloomBoxSize,
                color: Color(red: 0.56, green: 0.86, blue: 1),
                symbol: "shippingbox"
            )
            divider
            categoryRow(
                title: text("Tus apps", "Your apps"),
                subtitle: appsSubtitle,
                size: model.breakdown?.yourAppsSize,
                color: Color(red: 0.55, green: 0.94, blue: 0.69),
                symbol: "square.grid.2x2"
            )
            divider
            Button { showOther = true } label: {
                categoryRow(
                    title: text("Otros archivos", "Other files"),
                    subtitle: text("Ver qué hay dentro", "See what is inside"),
                    size: model.breakdown?.otherFilesSize,
                    color: Color(red: 1, green: 0.62, blue: 0.80),
                    symbol: "questionmark"
                )
            }
            .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
            .disabled(model.breakdown == nil)
            .accessibilityIdentifier("bloombox.storage.other.open")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(cardBackground)
        .offset(y: cardsVisible || reduceMotion ? 0 : 18)
        .opacity(cardsVisible || reduceMotion ? 1 : 0)
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                pillButton(text("Mis apps", "My apps")) { showApps = true }
                pillButton(text("Archivos", "Files")) { showFiles = true }
            }
            HStack(spacing: 10) {
                sizeButton(
                    title: text("Temporales", "Temporary"),
                    size: model.breakdown?.temporaryFilesSize
                ) { pendingClean = .temporary }
                sizeButton(
                    title: text("Caché", "Cache"),
                    size: model.breakdown?.cacheSize
                ) { pendingClean = .cache }
            }
        }
        .offset(y: cardsVisible || reduceMotion ? 0 : 18)
        .opacity(cardsVisible || reduceMotion ? 1 : 0)
    }

    private var cleanButton: some View {
        Button {
            pendingClean = .all
        } label: {
            Text(working ? text("Limpiando…", "Cleaning…") : text("Limpiar todo", "Clean all"))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.08, green: 0.06, blue: 0.16))
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(Color.white, in: Capsule())
                .shadow(color: Color(red: 0.75, green: 0.67, blue: 1).opacity(cleanGlow && !reduceMotion ? 0.7 : 0.15),
                        radius: cleanGlow && !reduceMotion ? 18 : 4)
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
        .disabled(working || model.isCalculating || model.breakdown == nil)
        .accessibilityIdentifier("bloombox.storage.cleanAll")
    }

    private var cleanCaption: some View {
        Text(text(
            "Limpiar todo borra caché y temporales. Tus apps y cuentas siguen igual.",
            "Clean all deletes cache and temporary files. Your apps and accounts stay the same."
        ))
        .font(.system(size: 13, design: .rounded))
        .foregroundStyle(Color.white)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: registerSecretTap)
        .accessibilityIdentifier("bloombox.storage.cleanCaption")
        .accessibilityAddTraits(.isStaticText)
    }

    private var factoryButton: some View {
        Button {
            confirmFactoryWipe = true
        } label: {
            Text(text("Borrar todos los datos de BloomBox", "Delete all BloomBox data"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.red.opacity(0.82), in: Capsule())
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
        .accessibilityIdentifier("bloombox.storage.factoryWipe")
    }

    private var appsSubtitle: String {
        guard let items = model.breakdown?.appItems else { return text("Midiendo…", "Measuring…") }
        if items.isEmpty { return text("Sin apps instaladas", "No apps installed") }
        if items.count == 1 { return items[0].appModel.displayName }
        return text("\(items.count) apps", "\(items.count) apps")
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.white.opacity(0.07))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
    }

    private var confirmTitle: String {
        switch pendingClean {
        case .temporary: return text("¿Borrar archivos temporales?", "Delete temporary files?")
        case .cache: return text("¿Borrar la caché?", "Delete the cache?")
        case .all: return text("¿Limpiar temporales y caché?", "Clean temporary files and cache?")
        case nil: return ""
        }
    }

    private var confirmMessage: String {
        switch pendingClean {
        case .temporary:
            return text(
                "Se borrarán archivos temporales. Puedes perder descargas a medias o datos que una app aún no ha guardado. Tus apps, cuentas y documentos se quedan.",
                "Temporary files will be deleted. You may lose unfinished downloads or data an app has not saved yet. Your apps, accounts and documents stay."
            )
        case .cache:
            return text(
                "Se borrará la caché de BloomBox y de tus apps. Las apps pueden ir más lentas la próxima vez y algunas imágenes se volverán a descargar. No se borran cuentas ni documentos.",
                "BloomBox and app caches will be deleted. Apps may be slower next time and some images will download again. Accounts and documents are not deleted."
            )
        case .all:
            return text(
                "Se borrarán solo los archivos temporales y la caché. Puedes perder descargas a medias y las apps pueden ir más lentas al abrirlas. Tus apps, datos y cuentas siguen igual.",
                "Only temporary files and cache will be deleted. You may lose unfinished downloads and apps may open more slowly. Your apps, data and accounts stay the same."
            )
        case nil:
            return ""
        }
    }

    private var ringAccessibility: String {
        guard let breakdown = model.breakdown else { return text("Sin medición", "Not measured") }
        return "BloomBox \(formatStorageSize(breakdown.bloomBoxSize)), \(text("tus apps", "your apps")) \(formatStorageSize(breakdown.yourAppsSize)), \(text("otros archivos", "other files")) \(formatStorageSize(breakdown.otherFilesSize))"
    }

    private func categoryRow(title: String, subtitle: String, size: Int64?, color: Color, symbol: String) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color)
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color(red: 0.08, green: 0.06, blue: 0.16))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
            }
            Spacer(minLength: 8)
            Text(size.map(formatStorageSize) ?? "—")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(minHeight: 68)
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
    }

    private func sizeButton(title: String, size: Int64?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text(size.map(formatStorageSize) ?? "—")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
        .disabled(working || model.breakdown == nil)
    }

    private func circleButton(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.08), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(label)
    }

    private func playEntrance() {
        if reduceMotion {
            ringProgress = 1
            cardsVisible = true
            cleanGlow = false
            return
        }
        ringProgress = 0
        cardsVisible = false
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.1)) {
            ringProgress = 1
        }
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(0.15)) {
            cardsVisible = true
        }
        withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
            cleanGlow = true
        }
    }

    private func registerSecretTap() {
        let now = Date()
        if now.timeIntervalSince(lastSecretTap) > 2 {
            secretTaps = 0
        }
        lastSecretTap = now
        secretTaps += 1
        if secretTaps >= 6 {
            secretUnlocked = true
            secretTaps = 0
        }
    }

    private func refresh() async {
        await model.refresh(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
    }

    @MainActor
    private func runClean(_ kind: CleanKind?) async {
        guard let kind, !working else { return }
        working = true
        resultMessage = nil
        errorMessage = nil
        defer { working = false }
        do {
            switch kind {
            case .temporary:
                _ = try LCStorageMaintenance.clearTemporaryFiles()
            case .cache:
                _ = try LCStorageMaintenance.clearCacheFiles(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
            case .all:
                _ = try LCStorageMaintenance.clearTemporaryFiles()
                _ = try LCStorageMaintenance.clearCacheFiles(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
            }
            await refresh()
            if let error = model.errorInfo {
                errorMessage = error
                resultMessage = nil
            } else if let breakdown = model.breakdown {
                resultMessage = text(
                    "Medición actualizada. Temporales: \(formatStorageSize(breakdown.temporaryFilesSize)). Caché: \(formatStorageSize(breakdown.cacheSize)).",
                    "Measurement updated. Temporary: \(formatStorageSize(breakdown.temporaryFilesSize)). Cache: \(formatStorageSize(breakdown.cacheSize))."
                )
            }
        } catch {
            errorMessage = error.localizedDescription
            resultMessage = nil
            await refresh()
        }
    }

    @MainActor
    private func runFactoryWipe() async {
        do {
            let report = try BloomBoxStorageFactoryWipe.perform(
                apps: sharedModel.apps,
                hiddenApps: sharedModel.hiddenApps
            )
            factoryReport = report.notes.joined(separator: "\n\n")
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
            factoryReport = nil
        }
    }

    private func text(_ spanish: String, _ english: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
    }
}

private struct BloomStorageAppsView: View {
    @ObservedObject var model: LCStorageManagementModel
    let refresh: () async -> Void

    var body: some View {
        Form {
            LCInstalledAppsSection(breakdown: model.breakdown, onResetCompleted: {
                Task { await refresh() }
            })
        }
        .navigationTitle(BloomBoxL10n.pick("Mis apps", "My apps", useEnglish: BloomBoxL10n.isEnglish))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
    }
}

private struct BloomStorageOtherFilesView: View {
    @ObservedObject var model: LCStorageManagementModel
    let refresh: () async -> Void
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardsVisible = false
    @State private var pending: Pending?
    @State private var moveChoices = false
    @State private var errorMessage: String?
    @State private var resultMessage: String?
    @State private var leftoverCount = 0

    private enum Pending {
        case leftovers, keychain
        case movePrivateToShared, moveSharedToPrivate, moveDangling
    }

    var body: some View {
        ZStack {
            BloomStorageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(text("Otros archivos", "Other files"))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    locationCard
                    breakdownCard
                    Text(text("Opciones avanzadas", "Advanced options"))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.top, 6)
                    advancedCard
                    Text(text("Siempre te preguntaremos antes de borrar.", "We will always ask before deleting."))
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
                        .frame(maxWidth: .infinity)
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.58))
                    }
                    if let resultMessage {
                        Text(resultMessage)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.78))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                // The current bottom menu can be as tall as the classic dock
                // plus the home indicator. Keep the footer scrollable above it.
                .padding(.bottom, 200)
                .offset(y: cardsVisible || reduceMotion ? 0 : 18)
                .opacity(cardsVisible || reduceMotion ? 1 : 0)
            }
        }
        .navigationTitle(text("Otros archivos", "Other files"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
        .preferredColorScheme(.dark)
        .confirmationDialog(text("Mover archivos", "Move files"), isPresented: $moveChoices, titleVisibility: .visible) {
            if sharedModel.multiLCStatus != 2 {
                Button(text("Pasar grupo privado a compartido", "Move private group to shared")) {
                    pending = .movePrivateToShared
                }
                Button(text("Pasar grupo compartido a privado", "Move shared group to private")) {
                    pending = .moveSharedToPrivate
                }
                Button(text("Sacar carpetas sueltas del grupo", "Move loose folders out of the group")) {
                    pending = .moveDangling
                }
            }
            Button(text("Cancelar", "Cancel"), role: .cancel) {}
        }
        .alert(pendingTitle, isPresented: Binding(
            get: { pending != nil },
            set: { if !$0 { pending = nil } }
        )) {
            if pending != .leftovers || leftoverCount > 0 {
                Button(pendingIsDelete ? text("Borrar", "Delete") : text("Mover", "Move"),
                       role: pendingIsDelete ? .destructive : nil) {
                    let action = pending
                    pending = nil
                    Task { await run(action) }
                }
            }
            Button(text("Cancelar", "Cancel"), role: .cancel) { pending = nil }
        } message: {
            Text(pendingMessage)
        }
        .task {
            if reduceMotion { cardsVisible = true }
            else {
                withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6)) { cardsVisible = true }
            }
        }
    }

    private var locationCard: some View {
        VStack(spacing: 0) {
            detailRow(
                title: text("Privados", "Private"),
                subtitle: text("Solo de BloomBox", "BloomBox only"),
                size: model.breakdown?.privateContainerSize,
                color: Color(red: 0.79, green: 0.72, blue: 1),
                symbol: "lock.fill"
            )
            divider
            detailRow(
                title: text("Compartidos", "Shared"),
                subtitle: model.breakdown?.sharedContainerSeparate == true
                    ? text("Entre tus apps", "Between your apps")
                    : text("No hay un grupo aparte", "No separate group"),
                size: model.breakdown?.sharedContainerSize,
                color: Color(red: 0.56, green: 0.86, blue: 1),
                symbol: "folder.fill"
            )
            divider
            detailRow(
                title: text("Archivos de la app", "App files"),
                subtitle: text("Necesarios para funcionar", "Needed to run"),
                size: model.breakdown?.hostBundleSize,
                color: Color(red: 0.55, green: 0.94, blue: 0.69),
                symbol: "shippingbox"
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(cardBackground)
    }

    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text("Lo que antes salía como Otro", "What used to appear as Other"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text(text(
                "Estos tamaños explican el resto. No se suman otra vez al total de arriba.",
                "These sizes explain the rest. They are not added again to the total above."
            ))
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
            breakdownLine(text("Biblioteca", "Library"), model.breakdown?.librarySize)
            breakdownLine(text("Tweaks", "Tweaks"), model.breakdown?.tweaksSize)
            breakdownLine(text("Temporales", "Temporary"), model.breakdown?.temporaryFilesSize)
            breakdownLine(text("Datos del grupo de apps", "App Group data"), model.breakdown?.appGroupSize)
            breakdownLine(text("Sin identificar", "Unidentified"), model.breakdown?.unidentifiedSize)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .accessibilityIdentifier("bloombox.storage.other.breakdown")
    }

    private var advancedCard: some View {
        VStack(spacing: 0) {
            advancedRow(
                title: text("Restos de apps borradas", "Leftovers from deleted apps"),
                subtitle: text("Elimina lo que ya no se usa", "Removes what is no longer used"),
                color: Color(red: 1, green: 0.82, blue: 0.48),
                symbol: "trash"
            ) { prepareLeftovers() }
            divider
            advancedRow(
                title: text("Contraseñas guardadas", "Saved passwords"),
                subtitle: text("Borrarlas cierra tus sesiones", "Deleting them signs you out"),
                color: Color(red: 1, green: 0.56, blue: 0.53),
                symbol: "lock.fill"
            ) { pending = .keychain }
            divider
            advancedRow(
                title: text("Mover archivos", "Move files"),
                subtitle: text("Privados o compartidos", "Private or shared"),
                color: Color(red: 0.79, green: 0.72, blue: 1),
                symbol: "folder.fill"
            ) { moveChoices = true }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(cardBackground)
    }

    private var pendingIsDelete: Bool {
        pending == .leftovers || pending == .keychain
    }

    private var pendingTitle: String {
        switch pending {
        case .leftovers: return text("¿Borrar restos de apps?", "Delete app leftovers?")
        case .keychain: return text("¿Borrar contraseñas guardadas?", "Delete saved passwords?")
        case .movePrivateToShared, .moveSharedToPrivate, .moveDangling:
            return text("¿Mover estos archivos?", "Move these files?")
        case nil: return ""
        }
    }

    private var pendingMessage: String {
        switch pending {
        case .leftovers:
            if leftoverCount == 0 {
                return text("No hay restos de apps borradas.", "There are no leftovers from deleted apps.")
            }
            return text(
                "Se borrarán \(leftoverCount) carpetas de apps que ya no están instaladas, junto con sus contraseñas guardadas. No se puede deshacer.",
                "\(leftoverCount) folders from apps that are no longer installed will be deleted, along with their saved passwords. This cannot be undone."
            )
        case .keychain:
            return text(
                "Se borrarán las contraseñas y sesiones guardadas en el llavero de BloomBox. Tendrás que volver a iniciar sesión. La firma de BloomBox también puede verse afectada si está en ese llavero.",
                "Saved passwords and sessions in the BloomBox keychain will be deleted. You will need to sign in again. BloomBox signing may also be affected if it is stored in that keychain."
            )
        case .movePrivateToShared:
            return text(
                "Los archivos del grupo privado pasarán al grupo compartido. Las apps que los usan pueden dejar de verlos hasta que termines.",
                "Private group files will move to the shared group. Apps that use them may not see them until the move finishes."
            )
        case .moveSharedToPrivate:
            return text(
                "Los archivos del grupo compartido pasarán al grupo privado. Otras apps que los compartían pueden dejar de verlos.",
                "Shared group files will move to the private group. Other apps that shared them may stop seeing them."
            )
        case .moveDangling:
            return text(
                "Las carpetas compartidas que ninguna app usa volverán al espacio privado. No se borra nada.",
                "Shared folders that no app uses will move back to private storage. Nothing is deleted."
            )
        case nil:
            return ""
        }
    }

    private func prepareLeftovers() {
        let folders = LCStorageMaintenance.unusedDataFolders(
            apps: sharedModel.apps,
            hiddenApps: sharedModel.hiddenApps,
            folderNames: sharedModel.appDataFolderNames
        )
        leftoverCount = folders.count
        pending = .leftovers
    }

    @MainActor
    private func run(_ action: Pending?) async {
        guard let action else { return }
        errorMessage = nil
        resultMessage = nil
        do {
            switch action {
            case .leftovers:
                let folders = LCStorageMaintenance.unusedDataFolders(
                    apps: sharedModel.apps,
                    hiddenApps: sharedModel.hiddenApps,
                    folderNames: sharedModel.appDataFolderNames
                )
                guard !folders.isEmpty else {
                    resultMessage = text("No hay restos de apps borradas.", "There are no leftovers from deleted apps.")
                    return
                }
                try LCStorageMaintenance.deleteUnusedFolders(folders)
                for folder in folders {
                    sharedModel.appDataFolderNames.removeAll { $0 == folder }
                }
            case .keychain:
                if let failure = LCStorageMaintenance.removeAccessibleKeychain() {
                    throw LCStorageMaintenance.MaintenanceError(failure)
                }
            case .movePrivateToShared:
                try LCStorageMaintenance.moveAppGroupFolderFromPrivateToAppGroup()
            case .moveSharedToPrivate:
                try LCStorageMaintenance.moveAppGroupFolderFromAppGroupToPrivate()
            case .moveDangling:
                _ = try LCStorageMaintenance.moveDanglingFolders(apps: sharedModel.apps, hiddenApps: sharedModel.hiddenApps)
            }
            await refresh()
            if let error = model.errorInfo {
                errorMessage = error
            } else {
                resultMessage = text("Listo. Los tamaños se volvieron a medir.", "Done. Sizes were measured again.")
            }
        } catch {
            errorMessage = error.localizedDescription
            await refresh()
        }
    }

    private func detailRow(title: String, subtitle: String, size: Int64?, color: Color, symbol: String) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color)
                .frame(width: 44, height: 44)
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 0.08, green: 0.06, blue: 0.16))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 13, design: .rounded)).foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
            }
            Spacer()
            Text(size.map(formatStorageSize) ?? "—")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(minHeight: 68)
    }

    private func advancedRow(title: String, subtitle: String, color: Color, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(color)
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color(red: 0.08, green: 0.06, blue: 0.16))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Text(subtitle).font(.system(size: 13, design: .rounded)).foregroundStyle(Color(red: 0.73, green: 0.71, blue: 0.80))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7))
            }
            .frame(minHeight: 68)
        }
        .buttonStyle(BloomStoragePressStyle(reduceMotion: reduceMotion))
    }

    private func breakdownLine(_ title: String, _ size: Int64?) -> some View {
        HStack {
            Text(title).foregroundStyle(.white)
            Spacer()
            Text(size.map(formatStorageSize) ?? "—").foregroundStyle(Color.white.opacity(0.8))
        }
        .font(.system(size: 14, design: .rounded))
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.white.opacity(0.07))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
    }

    private func text(_ spanish: String, _ english: String) -> String {
        BloomBoxL10n.pick(spanish, english, useEnglish: BloomBoxL10n.isEnglish)
    }
}

private struct BloomStorageRing: View {
    let bloomBox: Int64
    let apps: Int64
    let other: Int64
    let progress: CGFloat

    var body: some View {
        let total = max(bloomBox + apps + other, 1)
        let gap: CGFloat = 0.018
        let bloom = CGFloat(bloomBox) / CGFloat(total)
        let app = CGFloat(apps) / CGFloat(total)
        let rest = CGFloat(other) / CGFloat(total)
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 22)
            ringSegment(color: Color(red: 0.56, green: 0.86, blue: 1), from: 0, amount: bloom, gap: gap)
            ringSegment(color: Color(red: 0.55, green: 0.94, blue: 0.69), from: bloom, amount: app, gap: gap)
            ringSegment(color: Color(red: 1, green: 0.62, blue: 0.80), from: bloom + app, amount: rest, gap: gap)
        }
        .padding(11)
        .rotationEffect(.degrees(-90))
    }

    private func ringSegment(color: Color, from: CGFloat, amount: CGFloat, gap: CGFloat) -> some View {
        let start = min(1, from + gap / 2)
        let end = min(1, from + max(amount - gap / 2, 0))
        return Circle()
            .trim(from: start, to: start + (end - start) * progress)
            .stroke(color, style: StrokeStyle(lineWidth: 22, lineCap: .round))
    }
}

private struct BloomStorageBackdrop: View {
    var body: some View {
        RadialGradient(
            colors: [
                Color(red: 0.17, green: 0.11, blue: 0.32),
                Color(red: 0.05, green: 0.04, blue: 0.09),
                Color.black
            ],
            center: UnitPoint(x: 0.5, y: 0.22),
            startRadius: 20,
            endRadius: 520
        )
        .ignoresSafeArea()
    }
}

private struct BloomStoragePressStyle: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private func formatStorageSize(_ size: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
}

private func ringNumber(_ size: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.includesUnit = false
    formatter.allowedUnits = size >= 1_000_000_000 ? [.useGB] : (size >= 1_000_000 ? [.useMB] : [.useKB])
    return formatter.string(fromByteCount: size)
}

private func ringUnit(_ size: Int64) -> String {
    let unit: String
    if size >= 1_000_000_000 { unit = "GB" }
    else if size >= 1_000_000 { unit = "MB" }
    else { unit = "KB" }
    return BloomBoxL10n.pick("\(unit) en uso", "\(unit) used", useEnglish: BloomBoxL10n.isEnglish)
}
