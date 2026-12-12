import SwiftUI
import UIKit

// Minimal: visual-only theme. All cards, apps, and menu entries are sample data.
struct BloomBoxMinimalView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Section = .inicio
    @State private var drawer = false
    @State private var plusMenu = false
    @State private var minimized = false
    @State private var search = ""
    @State private var drag: CGFloat = 0

    private var isDark: Bool { colorScheme == .dark }
    private var tint: Palette { Palette(dark: isDark) }
    private var movement: Animation? { reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86) }

    var body: some View {
        GeometryReader { geo in
            let layout = Metrics(height: geo.size.height,
                                 top: geo.safeAreaInsets.top,
                                 bottom: geo.safeAreaInsets.bottom)
            ZStack(alignment: .top) {
                tint.background.ignoresSafeArea()
                if selected == .inicio {
                    news(layout: layout)
                    if drawer {
                        Color.black.opacity(0.28).ignoresSafeArea()
                            .onTapGesture { setDrawer(false) }
                            .zIndex(1)
                    }
                    headerPanel(layout: layout).zIndex(2)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: selected.symbol)
                            .font(.system(size: 36, weight: .ultraLight))
                            .frame(width: 84, height: 84)
                            .background(tint.surface, in: RoundedRectangle(cornerRadius: 28))
                        Text(selected.title).font(.system(size: 30, weight: .bold))
                        Text("Vista de ejemplo").font(.system(size: 15)).foregroundColor(tint.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundColor(tint.ink)
                }
                if plusMenu {
                    Color.black.opacity(0.13).ignoresSafeArea()
                        .onTapGesture { setMenu(false) }.zIndex(3)
                }
                dock(layout: layout).zIndex(4)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(movement, value: drawer)
            .animation(movement, value: minimized)
            .animation(movement, value: plusMenu)
        }
        .ignoresSafeArea()
        .navigationBarHidden(true)
        .accessibilityIdentifier("bloombox.minimal")
    }

    private func headerPanel(layout: Metrics) -> some View {
        let small = minimized && !drawer
        let closed = small ? layout.small : layout.closed
        let start = drawer ? layout.expanded : closed
        let height = min(layout.expanded, max(closed, start + drag))
        return VStack(spacing: small ? 8 : 14) {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color(white: 0.91), Color(white: 0.35))
                    .font(.system(size: small ? 32 : 44))
                    .frame(width: small ? 32 : 44, height: small ? 32 : 44)
                VStack(alignment: .leading, spacing: 2) {
                    if !small { Text("Bienvenido").font(.system(size: 12)).foregroundColor(tint.secondary) }
                    Text("Mateo Silva").font(.system(size: small ? 14 : 17, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                topButton("slider.horizontal.3", label: "Ajustes", small: small)
                topButton("arrow.down.to.line", label: "Actualizaciones", small: small)
            }
            .frame(height: small ? 36 : 48)
            .contentShape(Rectangle())
            .simultaneousGesture(dragDrawer(layout: layout))

            VStack(alignment: .leading, spacing: 10) {
                if !small {
                    Text("Tus aplicaciones").font(.system(size: 15, weight: .semibold))
                        .padding(.leading, 4).transition(.opacity)
                }
                if drawer {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundColor(tint.secondary)
                        TextField("Buscar aplicaciones", text: $search)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .font(.system(size: 16))
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(tint.chip, in: RoundedRectangle(cornerRadius: 14))
                }
                if drawer {
                    ScrollView(.vertical, showsIndicators: false) {
                        appsGrid(all: true).padding(.bottom, 26)
                    }
                } else {
                    appsGrid(all: false)
                }
            }
            .padding(.horizontal, small ? 10 : 14)
            .padding(.top, small ? 9 : 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(tint.card, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(tint.line, lineWidth: 1))
        }
        .foregroundColor(tint.ink)
        .padding(.horizontal, 16)
        .padding(.top, layout.top + (small ? 8 : 12))
        .padding(.bottom, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(height: height)
        .background(tint.panel, in: RoundedEdge(radius: 38, corners: [.bottomLeft, .bottomRight]))
        .overlay(alignment: .bottom) {
            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(tint.secondary)
                .rotationEffect(.degrees(drawer ? 180 : 0))
                .frame(width: 68, height: 30)
                .background(tint.panel, in: RoundedEdge(radius: 16, corners: [.bottomLeft, .bottomRight]))
                .contentShape(Rectangle())
                .onTapGesture { setDrawer(!drawer) }
                .simultaneousGesture(dragDrawer(layout: layout))
                .offset(y: 22)
                .accessibilityLabel(drawer ? "Cerrar cajón" : "Abrir cajón")
        }
        .shadow(color: .black.opacity(0.06), radius: 16, y: 8)
    }

    private func topButton(_ symbol: String, label: String, small: Bool) -> some View {
        Button {} label: {
            Image(systemName: symbol).font(.system(size: small ? 16 : 21, weight: .light))
                .foregroundColor(tint.buttonInk)
                .frame(width: small ? 32 : 42, height: small ? 32 : 42)
                .background(tint.button, in: RoundedRectangle(cornerRadius: small ? 11 : 14))
        }
        .buttonStyle(Press())
        .accessibilityLabel(label + ", demostración")
    }

    private func appsGrid(all: Bool) -> some View {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let apps = all ? (q.isEmpty ? Sample.apps : Sample.apps.filter { $0.name.localizedCaseInsensitiveContains(q) })
                       : Array(Sample.apps.prefix(4))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 14) {
            ForEach(apps) { app in
                Button {} label: {
                    VStack(spacing: 6) {
                        Image(systemName: app.symbol)
                            .font(.system(size: 24, weight: .light))
                            .foregroundColor(tint.ink)
                            .frame(width: 54, height: 54)
                            .background(tint.surface, in: RoundedRectangle(cornerRadius: 17))
                            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                        Text(app.name).font(.system(size: 11))
                            .foregroundColor(tint.ink).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(Press())
                .accessibilityLabel(app.name + ", ejemplo")
            }
        }
        .overlay {
            if apps.isEmpty {
                Text("Sin resultados").font(.system(size: 14)).foregroundColor(tint.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func dragDrawer(layout: Metrics) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let base = drawer ? layout.expanded : (minimized ? layout.small : layout.closed)
                let proposed = min(layout.expanded, max(base > layout.closed ? layout.closed : base,
                                                          base + value.translation.height))
                drag = proposed - base
            }
            .onEnded { value in
                let base = drawer ? layout.expanded : (minimized ? layout.small : layout.closed)
                let low = minimized && !drawer ? layout.small : layout.closed
                let now = min(layout.expanded, max(low, base + value.translation.height))
                let fraction = (now - low) / max(1, layout.expanded - low)
                setDrawer(value.translation.height >= 0 ? fraction > 0.25 : fraction > 0.75)
                drag = 0
            }
    }

    private func setDrawer(_ open: Bool) {
        withAnimation(movement) { drawer = open; drag = 0 }
        if !open { search = "" }
    }
    private func setMenu(_ open: Bool) {
        withAnimation(movement) { plusMenu = open }
        if open { setDrawer(false) }
    }

    // Fixed news padding avoids jumping when the panel shrinks after scrolling.
    private func news(layout: Metrics) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                hero
                sectionHeading("Actualizaciones de apps", "Hoy")
                VStack(spacing: 12) {
                    update("Actualización", "Notas 3.2 añade carpetas anidadas", "Organiza tus ideas con una jerarquía más limpia y rápida.", "doc.text")
                    update("Mejora", "Mapas estrena rutas sin conexión", "Descarga una zona y navega aunque no tengas señal.", "mappin.and.ellipse")
                    update("Novedad", "Música incorpora letras en vivo", "Sigue cada canción con un nuevo modo de lectura.", "music.note")
                }
                sectionHeading("Videojuegos", "Lanzamientos")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        game("Lanzamiento", "Orbit Drift", "Carreras gravitacionales", "gamecontroller", 0)
                        game("Próximamente", "Nocturne", "Aventura en blanco y negro", "sparkles", 1)
                        game("Indie", "Paper Kingdoms", "Estrategia por turnos", "book", 2)
                        game("Actualización", "Pixel Harbor 2.0", "Nuevo modo cooperativo", "cloud", 3)
                    }.padding(.vertical, 2)
                }
                sectionHeading("Más noticias", "Esta semana")
                VStack(spacing: 12) {
                    update("Industria", "Los juegos móviles apuestan por sesiones cortas", "Partidas rápidas y nuevos títulos.", "gamecontroller")
                    update("Apps", "Diseño sin distracciones", "Nuevas ideas para interfaces sencillas.", "square.grid.2x2")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, layout.closed + 34)
            .padding(.bottom, layout.dock + 42)
            .background(GeometryReader { reader in
                Color.clear.preference(key: FeedPosition.self,
                                       value: reader.frame(in: .named("minimal.news")).minY)
            })
        }
        .coordinateSpace(name: "minimal.news")
        .onPreferenceChange(FeedPosition.self) { y in
            guard !drawer else { return }
            if !minimized && y < -48 { withAnimation(movement) { minimized = true } }
            if minimized && y > -12 { withAnimation(movement) { minimized = false } }
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 30)
                .fill(LinearGradient(colors: [Color(white: 0.22), .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().stroke(.white.opacity(0.2), lineWidth: 1)
                .frame(width: 190, height: 190).offset(x: 210, y: -42)
            Circle().stroke(.white.opacity(0.22), lineWidth: 1)
                .frame(width: 125, height: 125).offset(x: 240, y: -74)
            Circle().fill(.white.opacity(0.1))
                .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 1))
                .frame(width: 64, height: 64).offset(x: 269, y: -102)
            VStack(alignment: .leading, spacing: 7) {
                tag("ANUNCIO DESTACADO", white: true)
                Text("Minimal 1.0: todo en un solo lugar")
                    .font(.system(size: 25, weight: .bold)).tracking(-0.5).lineLimit(2)
                Text("Una interfaz limpia para tus apps, módulos y archivos.")
                    .font(.system(size: 13)).foregroundColor(.white.opacity(0.7)).lineLimit(2)
            }
            .foregroundColor(.white).padding(20)
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 30))
    }

    private func sectionHeading(_ title: String, _ meta: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(tint.ink)
            Spacer(minLength: 0)
            Text(meta).font(.system(size: 13)).foregroundColor(tint.secondary)
        }
        .padding(.horizontal, 4).padding(.top, 26).padding(.bottom, 12)
    }

    private func tag(_ title: String, white: Bool = false) -> some View {
        Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold))
            .tracking(0.5).padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundColor(white ? .white : tint.ink)
            .background(white ? .white.opacity(0.18) : tint.chip, in: Capsule())
    }

    private func update(_ label: String, _ title: String, _ body: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 29, weight: .ultraLight))
                .foregroundColor(.white).frame(width: 76, height: 76)
                .background(LinearGradient(colors: [Color(white: 0.39), Color(white: 0.13)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 18))
            VStack(alignment: .leading, spacing: 4) {
                tag(label)
                Text(title).font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(tint.ink).lineLimit(2)
                Text(body).font(.system(size: 12.5)).foregroundColor(tint.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.surface, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(tint.line, lineWidth: 1))
    }

    private func game(_ label: String, _ title: String, _ body: String, _ icon: String, _ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                Image(systemName: icon).font(.system(size: 50, weight: .ultraLight)).opacity(0.4)
            }
            Spacer()
            tag(label, white: true)
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(body).font(.system(size: 12)).foregroundColor(.white.opacity(0.7)).lineLimit(2)
        }
        .foregroundColor(.white).padding(16).frame(width: 200, height: 230)
        .background(LinearGradient(colors: [Color(white: index.isMultiple(of: 2) ? 0.33 : 0.18), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 26))
    }

    private func dock(layout: Metrics) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    navigation(.inicio)
                    navigation(.tiendas)
                    Color.clear.frame(width: 100, height: 1)
                    navigation(.modulos)
                    navigation(.archivos)
                }
                .padding(.horizontal, 6)
                .frame(height: 66)
                .padding(.bottom, layout.bottom)
                .background(tint.surface, in: RoundedEdge(radius: 28, corners: [.topLeft, .topRight]))
                .overlay(alignment: .top) {
                    Circle().fill(plusMenu ? Color.white : tint.surface)
                        .frame(width: 96, height: 96).offset(y: -15).allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.09), radius: 14, y: -5)
            }
            if plusMenu {
                VStack(spacing: 0) {
                    ForEach(Array(["Email", "Play store", "Internet"].enumerated()), id: \.offset) { i, label in
                        Button { setMenu(false) } label: {
                            Text(label).font(.system(size: 17, weight: .medium))
                                .foregroundColor(.black).frame(maxWidth: .infinity).frame(height: 52)
                        }
                        .buttonStyle(Press())
                        .transition(.opacity.combined(with: .offset(y: 8)))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(Double(i) * 0.05), value: plusMenu)
                        if i != 2 {
                            Rectangle().fill(LinearGradient(colors: [.clear, .black.opacity(0.18), .clear],
                                                            startPoint: .leading, endPoint: .trailing))
                                .frame(height: 1).padding(.horizontal, 26)
                        }
                    }
                }
                .padding(.top, 10).padding(.bottom, 34)
                .frame(maxWidth: 300)
                .background(LinearGradient(colors: [Color(red: 0.965, green: 0.965, blue: 0.974), .white],
                                           startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 36))
                .shadow(color: .black.opacity(0.16), radius: 24, y: 10)
                .padding(.horizontal, 36)
                .padding(.bottom, layout.dock - 4)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
            }
            Button { setMenu(!plusMenu) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .medium))
                    .rotationEffect(.degrees(plusMenu ? 45 : 0))
                    .foregroundColor(plusMenu ? .white : tint.buttonInk)
                    .frame(width: 68, height: 68)
                    .background(plusMenu ? Color.black : tint.button, in: Circle())
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 7)
            }
            .buttonStyle(Press())
            .padding(.bottom, layout.dock - 69)
            .accessibilityIdentifier("minimal.plus")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private func navigation(_ section: Section) -> some View {
        Button {
            withAnimation(movement) {
                selected = section
                drawer = false
                plusMenu = false
                drag = 0
            }
            search = ""
        } label: {
            VStack(spacing: 3) {
                Image(systemName: section.symbol).font(.system(size: 22, weight: .light))
                Text(section.title)
                    .font(.system(size: 10.5, weight: selected == section ? .semibold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(selected == section ? tint.ink : tint.secondary)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(Press())
        .accessibilityIdentifier("minimal.tab." + section.rawValue)
    }
}

private enum Section: String {
    case inicio, tiendas, modulos, archivos
    var title: String {
        switch self {
        case .inicio: return "Inicio"
        case .tiendas: return "Tiendas"
        case .modulos: return "Módulos"
        case .archivos: return "Archivos"
        }
    }
    var symbol: String {
        switch self {
        case .inicio: return "house"
        case .tiendas: return "storefront"
        case .modulos: return "cube"
        case .archivos: return "folder"
        }
    }
}

private struct Metrics {
    let height: CGFloat
    let top: CGFloat
    let bottom: CGFloat
    var dock: CGFloat { 66 + bottom }
    var closed: CGFloat { min(top + 250, max(top + 185, height - dock - 88)) }
    var small: CGFloat { min(top + 150, max(top + 126, closed - 74)) }
    var expanded: CGFloat { max(closed + 48, height - dock - 24) }
}

private struct Palette {
    let dark: Bool
    var background: Color { dark ? Color(red: 11/255, green: 11/255, blue: 13/255) : Color(red: 242/255, green: 242/255, blue: 244/255) }
    var panel: Color { dark ? Color(red: 29/255, green: 29/255, blue: 32/255) : Color(red: 227/255, green: 227/255, blue: 231/255) }
    var surface: Color { dark ? Color(red: 28/255, green: 28/255, blue: 31/255) : .white }
    var card: Color { dark ? Color(white: 0.20).opacity(0.88) : .white.opacity(0.72) }
    var ink: Color { dark ? Color(white: 0.96) : Color(white: 0.067) }
    var secondary: Color { dark ? Color(white: 0.59) : Color(red: 118/255, green: 118/255, blue: 124/255) }
    var chip: Color { dark ? .white.opacity(0.1) : .black.opacity(0.06) }
    var line: Color { dark ? .white.opacity(0.08) : .black.opacity(0.07) }
    var button: Color { dark ? Color(white: 0.96) : .black }
    var buttonInk: Color { dark ? .black : .white }
}

private struct SampleApp: Identifiable {
    let name: String
    let symbol: String
    var id: String { name }
}
private enum Sample {
    static let apps: [SampleApp] = [
        .init(name: "Cámara", symbol: "camera"), .init(name: "Música", symbol: "music.note"),
        .init(name: "Mensajes", symbol: "message"), .init(name: "Mapas", symbol: "mappin.circle"),
        .init(name: "Notas", symbol: "note.text"), .init(name: "Calendario", symbol: "calendar"),
        .init(name: "Cartera", symbol: "wallet.pass"), .init(name: "Juegos", symbol: "gamecontroller"),
        .init(name: "Libros", symbol: "book"), .init(name: "Reloj", symbol: "clock"),
        .init(name: "Nube", symbol: "cloud"), .init(name: "Correo", symbol: "envelope"),
        .init(name: "Ajustes", symbol: "slider.horizontal.3"), .init(name: "Archivos", symbol: "folder"),
        .init(name: "Tiendas", symbol: "storefront"), .init(name: "Módulos", symbol: "cube")
    ]
}

private struct FeedPosition: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct RoundedEdge: Shape {
    let radius: CGFloat
    let corners: UIRectCorner
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                          cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

private struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}