import SwiftUI
import UIKit

@main
struct LabApp: App {
    var body: some Scene {
        WindowGroup { LabScreen().ignoresSafeArea().preferredColorScheme(.dark) }
    }
}

struct LabScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> LabController { LabController() }
    func updateUIViewController(_ controller: LabController, context: Context) {}
}

@MainActor
final class LabController: UIViewController {
    private let playground = Playground()
    private let status = UILabel()
    private let openButton = UIButton(type: .system)
    private var navigation: BloomSideNavigation?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.06, green: 0.04, blue: 0.12, alpha: 1)
        playground.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(playground)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            playground.topAnchor.constraint(equalTo: view.topAnchor),
            playground.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            playground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            playground.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        let title = UILabel()
        title.text = "BloomSide Lab"
        title.font = .preferredFont(forTextStyle: .largeTitle).bold()
        title.textColor = .white
        title.textAlignment = .center
        status.textColor = .white.withAlphaComponent(0.75)
        status.font = .preferredFont(forTextStyle: .footnote)
        status.text = "Arrastra el punto o prueba el lateral"
        status.textAlignment = .center
        status.numberOfLines = 2
        openButton.setTitle("Abrir panel (prueba accesible)", for: .normal)
        openButton.tintColor = UIColor(red: 0.83, green: 0.71, blue: 1, alpha: 1)
        openButton.addTarget(self, action: #selector(openPanel), for: .touchUpInside)
        let labels = UIStackView(arrangedSubviews: [title, status, openButton])
        labels.axis = .vertical
        labels.spacing = 5
        labels.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(labels)
        NSLayoutConstraint.activate([
            labels.topAnchor.constraint(equalTo: safe.topAnchor, constant: 6),
            labels.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 14),
            labels.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -14),
            openButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        navigation = BloomSideNavigation(host: view, onAction: { [weak self] action in
            self?.status.text = "Acción de prueba: " + action.rawValue
        }, onState: { [weak self] message in self?.status.text = message })
        let app = UIApplication.willResignActiveNotification
        NotificationCenter.default.addObserver(self, selector: #selector(resetPanel), name: app, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        navigation?.layout()
    }

    @objc private func openPanel() { navigation?.open() }
    @objc private func resetPanel() {
        navigation?.reset()
        status.text = "Sin activar"
    }
}

@MainActor
private final class Playground: UIView {
    private var point: CGPoint?
    private var strokes = 0
    private var cancelled = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { update(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { update(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        strokes += 1
        update(touches)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelled += 1
        setNeedsDisplay()
    }

    private func update(_ touches: Set<UITouch>) {
        point = touches.first?.location(in: self)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let safe = safeAreaLayoutGuide.layoutFrame
        let p = point ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let grid = UIBezierPath()
        for x in stride(from: 14.0, to: Double(bounds.width), by: 28) {
            grid.move(to: CGPoint(x: CGFloat(x), y: bounds.minY))
            grid.addLine(to: CGPoint(x: CGFloat(x), y: bounds.maxY))
        }
        for y in stride(from: 14.0, to: Double(bounds.height), by: 28) {
            grid.move(to: CGPoint(x: bounds.minX, y: CGFloat(y)))
            grid.addLine(to: CGPoint(x: bounds.maxX, y: CGFloat(y)))
        }
        UIColor.white.withAlphaComponent(0.07).setStroke()
        grid.lineWidth = 1
        grid.stroke()
        UIColor.systemPurple.setFill()
        UIBezierPath(ovalIn: CGRect(x: p.x - 17, y: p.y - 17, width: 34, height: 34)).fill()
        let line = "Toques terminados: \(strokes)   Cancelados: \(cancelled)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: UIColor.white
        ]
        let size = line.size(withAttributes: attrs)
        line.draw(at: CGPoint(x: safe.midX - size.width / 2, y: safe.maxY - 24), withAttributes: attrs)
    }
}

private extension UIFont {
    func bold() -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(.traitBold) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
