import SwiftUI
import UIKit
import Security

enum TesterIdentity {
    #if TESTER_A
    static let name = "A"
    #elseif TESTER_B
    static let name = "B"
    #else
    static let name = "?"
    #endif

    static let service = "dev.bloomguard.synthetic.keychain.v1"
    static let account = "shared-probe-account"
    static let key = "BloomGuard.synthetic.shared-key.v1"
    static let suite = "group.dev.bloomguard.synthetic.preferences"
    static let appGroup = "group.dev.bloomguard.synthetic.shared"
    static let prefix = "BGT-SYNTHETIC-v1|"
}

enum ResultState: String, Codable {
    case idle = "Sin probar"
    case pass = "Correcto"
    case warning = "Por verificar"
    case fail = "Fallo"

    var color: Color {
        switch self {
        case .idle: return .secondary
        case .pass: return .green
        case .warning: return .orange
        case .fail: return .red
        }
    }
    var symbol: String {
        switch self {
        case .idle: return "circle.dotted"
        case .pass: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.circle.fill"
        case .fail: return "xmark.circle.fill"
        }
    }
}

enum ProbeArea: String, CaseIterable, Codable {
    case keychain = "Keychain"
    case clipboard = "Portapapeles"
    case defaults = "Preferencias"
    case files = "Archivos"
    case groups = "App Groups"
}

struct ProbeEvent: Codable, Identifiable {
    var id = UUID()
    let time: Date
    let area: String
    let operation: String
    let state: String
    let osStatus: Int32?
    let message: String
}

struct Report: Codable {
    let schema: String
    let createdAt: Date
    let tester: String
    let bundleIdentifier: String
    let iosVersion: String
    let results: [String: String]
    let events: [ProbeEvent]
    let notes: [String]
}

@MainActor
final class ProbeStore: ObservableObject {
    @Published var states = Dictionary(uniqueKeysWithValues: ProbeArea.allCases.map { ($0, ResultState.idle) })
    @Published var details = Dictionary(uniqueKeysWithValues: ProbeArea.allCases.map { ($0, "Sin ejecutar") })
    @Published var events: [ProbeEvent] = []
    @Published var keychainValue = "—"
    @Published var clipboardValue = "—"
    @Published var defaultsValue = "—"
    @Published var filesValue = "—"
    @Published var groupsValue = "—"
    @Published var lastOSStatus: Int32?

    private let fileName = "bloomguard-synthetic-probe.json"
    private let ownGroupName = "bloomguard-" + TesterIdentity.name + ".txt"
    private let otherGroupName = "bloomguard-" + (TesterIdentity.name == "A" ? "B" : "A") + ".txt"
    private let clipboardPrefix = TesterIdentity.prefix + "CLIP|"
    private let tokenPrefix = TesterIdentity.prefix

    private var documentURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    func record(_ area: ProbeArea, _ operation: String, _ state: ResultState, _ message: String, osStatus: OSStatus? = nil) {
        states[area] = state
        details[area] = message
        lastOSStatus = osStatus
        events.insert(ProbeEvent(time: Date(), area: area.rawValue, operation: operation,
                                 state: state.rawValue, osStatus: osStatus, message: message), at: 0)
    }

    private func keychainQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: TesterIdentity.service,
         kSecAttrAccount as String: TesterIdentity.account]
    }

    func keychainAdd() {
        let value = tokenPrefix + "KC|" + TesterIdentity.name + "|initial|" + UUID().uuidString
        var query = keychainQuery()
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueData as String] = Data(value.utf8)
        let status = SecItemAdd(query as CFDictionary, nil)
        keychainValue = status == errSecSuccess ? value : "—"
        keychainResult("Guardar", status)
    }

    func keychainRead() {
        var query = keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var output: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &output)
        if status == errSecSuccess, let data = output as? Data,
           let value = String(data: data, encoding: .utf8), value.hasPrefix(tokenPrefix) {
            keychainValue = value
            let owner = value.components(separatedBy: "|").dropFirst(2).first ?? "?"
            if owner != TesterIdentity.name {
                record(.keychain, "Consultar", .fail, "Se encontró un registro sintético de Tester \(owner). Posible acceso cruzado.", osStatus: status)
            } else {
                record(.keychain, "Consultar", .pass, "Registro de esta instancia leído correctamente.", osStatus: status)
            }
        } else {
            keychainValue = "—"
            keychainResult("Consultar", status == errSecSuccess ? errSecDecode : status)
        }
    }

    func keychainUpdate() {
        let value = tokenPrefix + "KC|" + TesterIdentity.name + "|updated|" + UUID().uuidString
        let attributes = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(keychainQuery() as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { keychainValue = value }
        keychainResult("Modificar", status)
    }

    func keychainDelete() {
        let status = SecItemDelete(keychainQuery() as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { keychainValue = "—" }
        keychainResult("Eliminar", status)
    }

    private func keychainResult(_ action: String, _ status: OSStatus) {
        if status == errSecSuccess {
            record(.keychain, action, .pass, "\(action) completado. OSStatus \(status).", osStatus: status)
        } else if status == errSecItemNotFound || status == errSecDuplicateItem {
            record(.keychain, action, .warning, "\(action): \(status == errSecItemNotFound ? "registro ausente" : "registro ya existente"). OSStatus \(status).", osStatus: status)
        } else if status == errSecMissingEntitlement {
            record(.keychain, action, .warning, "Keychain no autorizado por la firma o el contenedor. OSStatus \(status).", osStatus: status)
        } else {
            record(.keychain, action, .fail, "\(action) devolvió OSStatus \(status).", osStatus: status)
        }
    }

    func clipboardWrite() {
        let value = clipboardPrefix + TesterIdentity.name + "|" + UUID().uuidString
        UIPasteboard.general.string = value
        clipboardValue = value
        record(.clipboard, "Copiar", .pass, "Texto ficticio de Tester \(TesterIdentity.name) copiado al portapapeles de la instancia.")
    }

    func clipboardCheck() {
        // Never retain or display arbitrary clipboard data. Only recognize our own synthetic prefix.
        guard let value = UIPasteboard.general.string, value.hasPrefix(clipboardPrefix) else {
            clipboardValue = "Sin registro sintético visible"
            record(.clipboard, "Comprobar", .warning, "No se observó una marca BloomGuard. Comparar después de copiar en la otra instancia.")
            return
        }
        clipboardValue = value
        let owner = value.components(separatedBy: "|").dropFirst(2).first ?? "?"
        if owner == TesterIdentity.name {
            record(.clipboard, "Comprobar", .pass, "Se encontró el texto de esta instancia.")
        } else {
            record(.clipboard, "Comprobar", .fail, "Se detectó texto sintético de Tester \(owner). Posible portapapeles compartido.")
        }
    }

    private func valueForDefaults() -> String {
        tokenPrefix + "UD|" + TesterIdentity.name + "|" + UUID().uuidString
    }

    func defaultsWrite() {
        let value = valueForDefaults()
        UserDefaults.standard.set(value, forKey: TesterIdentity.key)
        guard let suite = UserDefaults(suiteName: TesterIdentity.suite) else {
            record(.defaults, "Guardar", .warning, "NSUserDefaults(suiteName:) no está disponible.")
            return
        }
        suite.set(value, forKey: TesterIdentity.key)
        defaultsValue = value
        record(.defaults, "Guardar", .pass, "Valor ficticio guardado en standard y en la misma suite nominal de prueba.")
    }

    func defaultsCheck() {
        let standard = UserDefaults.standard.string(forKey: TesterIdentity.key)
        let suite = UserDefaults(suiteName: TesterIdentity.suite)?.string(forKey: TesterIdentity.key)
        let values = [standard, suite]
        let own = values.compactMap { $0 }.filter { $0.hasPrefix(tokenPrefix + "UD|" + TesterIdentity.name + "|") }
        let other = values.compactMap { $0 }.filter {
            $0.hasPrefix(tokenPrefix + "UD|") && !$0.hasPrefix(tokenPrefix + "UD|" + TesterIdentity.name + "|")
        }
        defaultsValue = "standard: " + (standard?.hasPrefix(tokenPrefix) == true ? "sintético" : "ausente") +
                        " · suite: " + (suite?.hasPrefix(tokenPrefix) == true ? "sintético" : "ausente")
        if !other.isEmpty {
            record(.defaults, "Comprobar", .fail, "Se encontró un valor ficticio creado por la otra variante.")
        } else if own.count == 2 && standard == suite {
            record(.defaults, "Comprobar", .pass, "Standard y suite conservaron el valor propio. Repetir tras cerrar y abrir.")
        } else {
            record(.defaults, "Comprobar", .warning, "Falta valor propio en standard o en la suite; ejecutar Guardar primero.")
        }
    }

    func filesWrite() {
        guard let root = documentURL else {
            record(.files, "Crear", .fail, "No se localizó Documents.")
            return
        }
        let value = tokenPrefix + "FILE|" + TesterIdentity.name + "|" + UUID().uuidString
        do {
            try value.write(to: root.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
            filesValue = value
            record(.files, "Crear", .pass, "Archivo sintético propio creado dentro de Documents.")
        } catch {
            record(.files, "Crear", .fail, "No se pudo crear el archivo propio: \(error.localizedDescription)")
        }
    }

    func filesCheck() {
        guard let root = documentURL else {
            record(.files, "Comprobar", .fail, "No se localizó Documents.")
            return
        }
        do {
            let value = try String(contentsOf: root.appendingPathComponent(fileName), encoding: .utf8)
            filesValue = value.hasPrefix(tokenPrefix) ? value : "Contenido no reconocido (no mostrado)"
            if value.hasPrefix(tokenPrefix + "FILE|" + TesterIdentity.name + "|") {
                record(.files, "Comprobar", .pass, "Archivo propio persistente y legible. Repetir tras reiniciar la invitada.")
            } else if value.hasPrefix(tokenPrefix + "FILE|") {
                record(.files, "Comprobar", .fail, "El archivo sintético pertenece a la otra variante.")
            } else {
                record(.files, "Comprobar", .warning, "El archivo no coincide con el formato de prueba.")
            }
        } catch {
            filesValue = "—"
            record(.files, "Comprobar", .warning, "Aún no existe el archivo propio de prueba.")
        }
    }

    func groupsWrite() {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TesterIdentity.appGroup) else {
            groupsValue = "No autorizado"
            record(.groups, "Crear", .warning, "App Group no disponible con los permisos de esta IPA. Resultado no concluyente.")
            return
        }
        let value = tokenPrefix + "GROUP|" + TesterIdentity.name + "|" + UUID().uuidString
        do {
            try value.write(to: root.appendingPathComponent(ownGroupName), atomically: true, encoding: .utf8)
            groupsValue = value
            record(.groups, "Crear", .pass, "Archivo sintético escrito en el grupo declarado.")
        } catch {
            record(.groups, "Crear", .fail, "Error escribiendo el archivo del grupo: \(error.localizedDescription)")
        }
    }

    func groupsCheck() {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TesterIdentity.appGroup) else {
            groupsValue = "No autorizado"
            record(.groups, "Comprobar", .warning, "App Group no disponible: se requiere firma con entitlement válido.")
            return
        }
        let ownURL = root.appendingPathComponent(ownGroupName)
        let otherURL = root.appendingPathComponent(otherGroupName)
        let own = try? String(contentsOf: ownURL, encoding: .utf8)
        let other = try? String(contentsOf: otherURL, encoding: .utf8)
        groupsValue = own?.hasPrefix(tokenPrefix) == true ? "Archivo propio visible" : "Archivo propio ausente"
        if other?.hasPrefix(tokenPrefix + "GROUP|") == true {
            record(.groups, "Comprobar", .fail, "Se detectó el archivo sintético de la otra variante en el mismo grupo.")
        } else if own?.hasPrefix(tokenPrefix + "GROUP|" + TesterIdentity.name + "|") == true {
            record(.groups, "Comprobar", .pass, "Archivo propio persistente; no se encontró el archivo sintético de la otra variante.")
        } else {
            record(.groups, "Comprobar", .warning, "Escribe el archivo del grupo en esta instancia y vuelve a comprobar.")
        }
    }

    func cleanup() {
        let status = SecItemDelete(keychainQuery() as CFDictionary)
        UserDefaults.standard.removeObject(forKey: TesterIdentity.key)
        UserDefaults(suiteName: TesterIdentity.suite)?.removeObject(forKey: TesterIdentity.key)
        if let root = documentURL {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(fileName))
        }
        if let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: TesterIdentity.appGroup) {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(ownGroupName))
        }
        // Never clear another app's clipboard, or even our own after another value replaces it.
        if let value = UIPasteboard.general.string,
           value.hasPrefix(clipboardPrefix + TesterIdentity.name + "|") {
            UIPasteboard.general.string = ""
        }
        keychainValue = "—"; clipboardValue = "—"; defaultsValue = "—"; filesValue = "—"; groupsValue = "—"
        for area in ProbeArea.allCases { states[area] = .idle; details[area] = "Sin ejecutar" }
        events = [ProbeEvent(time: Date(), area: "Sistema", operation: "Limpiar", state: "Completado",
                             osStatus: status, message: "Se eliminaron exclusivamente las claves y rutas sintéticas de esta variante. Keychain OSStatus \(status).")]
        lastOSStatus = status
    }

    func jsonReport() -> String {
        let report = Report(schema: "bloomguard-tester/1", createdAt: Date(), tester: TesterIdentity.name,
                            bundleIdentifier: Bundle.main.bundleIdentifier ?? "unknown",
                            iosVersion: UIDevice.current.systemVersion,
                            results: Dictionary(uniqueKeysWithValues: ProbeArea.allCases.map {
                                ($0.rawValue, (states[$0] ?? .idle).rawValue + ": " + (details[$0] ?? ""))
                            }),
                            events: events,
                            notes: [
                                "Todos los marcadores son sintéticos.",
                                "Una operación exitosa demuestra funcionamiento local, no prueba por sí sola aislamiento entre perfiles.",
                                "Comparar reportes de ambas variantes y de contenedores diferentes.",
                                "App Groups sin entitlement válido = no concluyente.",
                                "Copiar JSON modifica el portapapeles; repetir su prueba después."
                            ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? String(data: encoder.encode(report), encoding: .utf8)) ?? "{}"
    }

    func reportFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BloomGuard-Tester-" + TesterIdentity.name + "-Report.json")
        try jsonReport().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct GuardCard<Content: View>: View {
    let title: String
    let symbol: String
    let state: ResultState
    let detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: symbol).font(.title3).frame(width: 28).foregroundStyle(.tint)
                Text(title).font(.headline)
                Spacer()
                Label(state.rawValue, systemImage: state.symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(state.color)
            }
            content
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
    }
}

struct MainView: View {
    @StateObject private var store = ProbeStore()
    @State private var exportItem: ExportItem?
    @State private var confirmCleanup = false
    @State private var exportError: String?

    private func state(_ area: ProbeArea) -> ResultState { store.states[area] ?? .idle }
    private func detail(_ area: ProbeArea) -> String { store.details[area] ?? "" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("BLOOMGUARD").font(.caption.weight(.black)).tracking(2)
                            Text("Laboratorio de aislamiento").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("TESTER " + TesterIdentity.name)
                            .font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.tint.opacity(0.13), in: Capsule())
                    }
                    .padding(.vertical, 10)

                    GuardCard(title: "Keychain", symbol: "key.horizontal.fill",
                              state: state(.keychain), detail: detail(.keychain)) {
                        Text(store.keychainValue).font(.caption.monospaced()).lineLimit(3).textSelection(.enabled)
                        if let status = store.lastOSStatus {
                            Text("Último OSStatus: \(status)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                        }
                        HStack {
                            action("Guardar") { store.keychainAdd() }
                            action("Leer") { store.keychainRead() }
                            action("Modificar") { store.keychainUpdate() }
                            action("Borrar") { store.keychainDelete() }
                        }
                    }
                    GuardCard(title: "Portapapeles", symbol: "doc.on.clipboard",
                              state: state(.clipboard), detail: detail(.clipboard)) {
                        Text(store.clipboardValue).font(.caption.monospaced()).lineLimit(3).textSelection(.enabled)
                        HStack {
                            action("Copiar prueba") { store.clipboardWrite() }
                            action("Comprobar") { store.clipboardCheck() }
                        }
                    }
                    GuardCard(title: "NSUserDefaults", symbol: "slider.horizontal.3",
                              state: state(.defaults), detail: detail(.defaults)) {
                        Text(store.defaultsValue).font(.caption.monospaced()).lineLimit(3)
                        HStack {
                            action("Guardar") { store.defaultsWrite() }
                            action("Comprobar") { store.defaultsCheck() }
                        }
                    }
                    GuardCard(title: "Archivos privados", symbol: "folder.fill",
                              state: state(.files), detail: detail(.files)) {
                        Text(store.filesValue).font(.caption.monospaced()).lineLimit(3).textSelection(.enabled)
                        HStack {
                            action("Crear") { store.filesWrite() }
                            action("Comprobar") { store.filesCheck() }
                        }
                    }
                    GuardCard(title: "App Groups", symbol: "square.stack.3d.up.fill",
                              state: state(.groups), detail: detail(.groups)) {
                        Text(store.groupsValue).font(.caption.monospaced()).lineLimit(3)
                        HStack {
                            action("Crear") { store.groupsWrite() }
                            action("Comprobar") { store.groupsCheck() }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Reporte de pruebas").font(.headline)
                        Text("\(store.events.count) eventos · Solo datos ficticios")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            action("Copiar JSON") {
                                UIPasteboard.general.string = store.jsonReport()
                            }
                            action("Exportar JSON") {
                                do { exportItem = ExportItem(url: try store.reportFile()) }
                                catch { exportError = error.localizedDescription }
                            }
                        }
                        Button(role: .destructive) { confirmCleanup = true } label: {
                            Label("Limpiar mis datos de prueba", systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                        }.padding(.top, 6)
                        Text("Comparar A y B en contenedores distintos. Verde = prueba local correcta; rojo = resultado inesperado o cruce detectado; amarillo = falta comprobar o permiso no disponible.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
                }
                .padding(17)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("BloomGuard Tester")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $exportItem) { ShareSheet(url: $0.url) }
            .confirmationDialog("Eliminar únicamente los datos sintéticos de Tester \(TesterIdentity.name)?",
                                isPresented: $confirmCleanup) {
                Button("Limpiar datos de prueba", role: .destructive) { store.cleanup() }
            }
            .alert("No se pudo exportar", isPresented: Binding(
                get: { exportError != nil }, set: { if !$0 { exportError = nil } }
            )) { Button("OK") { exportError = nil } } message: { Text(exportError ?? "") }
        }
        .tint(.indigo)
    }

    private func action(_ title: String, _ operation: @escaping () -> Void) -> some View {
        Button(action: operation) {
            Text(title).font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

@main
struct BloomGuardTesterApp: App {
    var body: some Scene {
        WindowGroup { MainView() }
    }
}
