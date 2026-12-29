import Foundation

enum BREngine: Equatable, Sendable {
    case fixture, python313
    static var linked: Self { BRPythonIncluded() == 1 ? .python313 : .fixture }
    var label: String {
        switch self {
        case .fixture: return "Simulación local · Python no incluido"
        case .python313: return "CPython 3.13 · Adaptador incluido"
        }
    }
}

struct BRCard: Equatable, Sendable {
    enum ID: String, CaseIterable, Sendable { case public1, public2, public3, garden, orbit, tempo }
    let id: ID
    let title, category, version, summary: String
}

struct BRCatalog: Equatable, Sendable {
    enum Failure: Error { case runtime, invalid, web }
    let items: [BRCard]
    let runtime: String?
    let reading: Int?
    static let limit = 8192

    // A separate, explicit stub for targets without the optional Python dependency.
    static let fixture = Data(#"""
    {"schema":"1","items":[
      {"id":"garden","title":"Jardín de bolsillo","category":"Creatividad","version":"1.2","summary":"Organiza flores de papel y compón una postal con cada estación."},
      {"id":"orbit","title":"Órbita de tinta","category":"Ciencia","version":"2.0","summary":"Explora una colección imaginaria de lunas dibujadas a mano."},
      {"id":"tempo","title":"Reloj de arena","category":"Bienestar","version":"1.0","summary":"Una pequeña pausa para mirar cómo cambia el color del cielo."}
    ]}
    """#.utf8)

    static func decode(_ data: Data) throws -> Self {
        guard (1...limit).contains(data.count),
              String(data: data, encoding: .utf8) != nil,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["schema"] as? String == "1",
              let rows = root["items"] as? [[String: String]],
              (1...BRCard.ID.allCases.count).contains(rows.count) else { throw Failure.invalid }
        let runtime = root["python"] as? String
        let reading = (root["reading"] as? String).flatMap(Int.init)
        if let runtime {
            guard root.count == 4, let reading, reading > 0,
                  runtime.range(of: #"^3\.13\.[0-9]{1,3}\z"#, options: .regularExpression) != nil,
                  rows.compactMap({ $0["id"] }) == BRCard.ID.allCases.map(\.rawValue)
            else { throw Failure.invalid }
        } else {
            guard root.count == 2, rows.allSatisfy({ $0["id"]?.hasPrefix("public") == false })
            else { throw Failure.invalid }
        }
        var seen = Set<BRCard.ID>()
        func field(_ raw: String?, _ limit: Int) throws -> String {
            guard let text = raw, text.utf8.count <= limit,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.invalid }
            return text
        }
        let items: [BRCard] = try rows.map { row in
            guard row.count == 5, let raw = row["id"], let id = BRCard.ID(rawValue: raw),
                  seen.insert(id).inserted, let version = row["version"],
                  version.range(of: #"^[0-9]{1,3}(\.[0-9]{1,3}){1,2}\z"#, options: .regularExpression) != nil
            else { throw Failure.invalid }
            return try BRCard(id: id, title: field(row["title"], 96), category: field(row["category"], 48),
                              version: version, summary: field(row["summary"], 384))
        }
        return Self(items: items, runtime: runtime, reading: reading)
    }

    static func read() throws -> Data {
        guard BREngine.linked == .python313 else {
#if BR_EXPERIMENT
            throw Failure.runtime
#else
            return fixture
#endif
        }
        var bytes = [UInt8](repeating: 0, count: limit)
        let size = bytes.withUnsafeMutableBufferPointer { buffer in
            Int(BRPythonCatalog(buffer.baseAddress, buffer.count))
        }
        guard (1...limit).contains(size) else { throw Failure.runtime }
        return Data(bytes.prefix(size))
    }

    static func load() async throws -> Self {
        try Task.checkCancellation()
        let work = Task.detached(priority: .userInitiated) { () throws -> Self in
            try Task.checkCancellation()
            let data = try read()
            try Task.checkCancellation()
            let decoded = try decode(data)
            guard (decoded.runtime != nil) == (BREngine.linked == .python313) else { throw Failure.invalid }
#if BR_EXPERIMENT
            guard decoded.runtime == "3.13.18" else { throw Failure.runtime }
#endif
            return decoded
        }
        return try await withTaskCancellationHandler(operation: {
            let result = try await work.value
            try Task.checkCancellation()
            return result
        }, onCancel: { work.cancel() })
    }
}

enum BRRoute: Equatable, Sendable {
    case catalog
    case detail(BRCard.ID)

    var address: String {
        switch self {
        case .catalog: return "bloomruntime://catalog"
        case .detail(let id): return "bloomruntime://card/" + id.rawValue
        }
    }
}

// One value per presentation. A cancelled generation cannot update a later one.
struct BRSession: Sendable {
    enum Phase: Equatable, Sendable {
        case idle, loading, paused, visible(BRCatalog, BRRoute), failed(BRCatalog.Failure)
    }
    private(set) var phase = Phase.idle
    private(set) var generation = 0

    mutating func start() {
        generation &+= 1
        phase = .loading
    }

    mutating func stop() {
        generation &+= 1
        phase = .paused
    }

    mutating func receive(_ result: Result<BRCatalog, BRCatalog.Failure>, generation ticket: Int) {
        guard ticket == generation, phase == .loading else { return }
        switch result {
        case .success(let catalog): phase = .visible(catalog, .catalog)
        case .failure(let reason): phase = .failed(reason)
        }
    }

    mutating func webFailed(generation ticket: Int, route: BRRoute) {
        guard ticket == generation, case .visible(_, let shown) = phase, shown == route else { return }
        phase = .failed(.web)
    }

    mutating func follow(_ address: String, generation ticket: Int, from origin: BRRoute) {
        guard ticket == generation, case .visible(let catalog, let current) = phase,
              current == origin else { return }
        if current == .catalog {
            guard let item = catalog.items.first(where: { BRRoute.detail($0.id).address == address }) else { return }
            phase = .visible(catalog, .detail(item.id))
        } else if address == BRRoute.catalog.address {
            phase = .visible(catalog, .catalog)
        }
    }
}

// A navigation is either the single local document or an explicit main-frame tap.
// Only the document loads in WebKit. All links are cancelled before dispatch.
struct BRNavigation {
    enum Decision: Equatable { case document, tap(String), deny }
    private var initial = true
    mutating func decide(address: String?, main: Bool, fromMain: Bool,
                         other: Bool, tapped: Bool) -> Decision {
        guard main, let address else { return .deny }
        if initial && other && address == "about:blank" {
            initial = false
            return .document
        }
        guard !initial, fromMain, tapped, address.utf8.count <= 64,
              address == BRRoute.catalog.address ||
              BRCard.ID.allCases.contains(where: { BRRoute.detail($0).address == address })
        else { return .deny }
        return .tap(address)
    }
}
