import Foundation

/// All markup, styles and routes are local constants. No JavaScript bridge.
enum BRPage {
    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func html(_ catalog: BRCatalog, route: BRRoute) -> String {
        func tile(_ item: BRCard) -> String {
            let symbol: String
            switch item.id {
            case .public1: symbol = "M"
            case .public2: symbol = "L"
            case .public3: symbol = "S"
            case .garden: symbol = "✿"
            case .orbit: symbol = "◌"
            case .tempo: symbol = "◷"
            }
            return """
            <span class="icon \(item.id.rawValue)" aria-hidden="true">\(symbol)</span>
            <span class="meta"><strong>\(escape(item.title))</strong>
            <small>\(escape(item.category)) · v\(escape(item.version))</small></span>
            """
        }
        let body: String
        switch route {
        case .catalog:
            func rows(publicData: Bool) -> String {
                catalog.items.filter { $0.id.rawValue.hasPrefix("public") == publicData }.map { item in
                    """
                    <a class="row" href="\(BRRoute.detail(item.id).address)">\(tile(item))
                    <span aria-hidden="true">›</span></a>
                    """
                }.joined()
            }
            let source = catalog.runtime == nil ? "" :
                "<h1>BariStore</h1><p>Muestra pública · Copia local 27cceacd</p>" + rows(publicData: true)
            body = source + "<h1>Laboratorio</h1><p>Fichas ficticias para comparar.</p>" + rows(publicData: false)
        case .detail(let id):
            guard let item = catalog.items.first(where: { $0.id == id }) else { return "" }
            body = """
            <a class="back" href="\(BRRoute.catalog.address)">‹ Volver al catálogo</a>
            <article><div class="row">\(tile(item))</div>
            <h1>Descripción</h1><p>\(escape(item.summary))</p></article>
            """
        }

        return """
        <!doctype html><html lang="es"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-src 'none'; connect-src 'none'">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>BloomRuntime · Catálogo local</title>
        <style>
        :root{color-scheme:light dark;--panel:#f4f1fc;--ink:#28213b;--soft:#625779;--accent:#6340aa}
        @media(prefers-color-scheme:dark){:root{--panel:#211d2e;--ink:#faf7ff;--soft:#c6bdda;--accent:#cfb1ff}}
        body{font:-apple-system-body;font-family:system-ui,sans-serif;margin:0 auto;padding:16px;max-width:630px;color:var(--ink);overflow-wrap:anywhere}
        h1{font-size:1.55em;letter-spacing:-.025em;margin:10px 0 4px}
        p,small{color:var(--soft);line-height:1.5}
        p{margin:4px 0 20px}
        a{color:inherit;text-decoration:none;min-height:48px}
        a:focus-visible{outline:3px solid var(--accent)}
        .row,.back{display:flex;align-items:center;gap:13px}
        .row{background:var(--panel);border-radius:20px;margin:10px 0;padding:15px}
        .row:active{opacity:.72}
        .icon{width:48px;height:48px;flex:none;display:grid;place-items:center;border-radius:15px;font-size:32px;color:#271940}
        .public1,.public2,.public3{background:#ffe0bc;font-weight:700;font-size:22px}
        .garden{background:#bef5cb}.orbit{background:#cbbaff}.tempo{background:#ffdbac}
        .meta{flex:1;min-width:0}small{display:block;margin-top:4px}
        .back{color:var(--accent);font-weight:600}article h1{margin-top:24px;font-size:1.2em}
        @media(max-width:330px){.row{padding:11px;gap:9px}.icon{width:38px;height:38px}}
        </style></head><body><main>\(body)</main></body></html>
        """
    }
}
