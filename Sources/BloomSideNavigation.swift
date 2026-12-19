import UIKit

/// Attach to a normal host containing the gameplay view. No system-edge APIs.
/// All actions are callbacks; this file never owns or launches a game.
@MainActor
final class BloomSideNavigation: NSObject, UIGestureRecognizerDelegate {
    enum Action: String, CaseIterable {
        case home = "Inicio", recent = "Recientes", quick = "Acciones rápidas"
        var symbol: String {
            switch self {
            case .home: return "house"
            case .recent: return "square.on.square"
            case .quick: return "slider.horizontal.3"
            }
        }
    }
    private enum Edge { case left, right }
    private weak var host: UIView?
    private let onAction: (Action) -> Void
    private let onState: (String) -> Void
    private var edge: Edge = .left
    private var swipeEdge: Edge?
    private var previousSafeFrame = CGRect.null
    private var gate = SideSwipeGate()
    private var expiry: DispatchWorkItem?
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private let backdrop = UIControl()
    private let surface = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let marker = UIView()
    private let stack = UIStackView()
    private(set) var isOpen = false
    var hapticsEnabled = true

    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panChanged(_:)))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = self
        return pan
    }()

    init(host: UIView, onAction: @escaping (Action) -> Void, onState: @escaping (String) -> Void) {
        self.host = host
        self.onAction = onAction
        self.onState = onState
        super.init()
        host.addGestureRecognizer(pan)
        marker.backgroundColor = .systemPurple
        marker.layer.cornerRadius = 2
        marker.isUserInteractionEnabled = false
        marker.isAccessibilityElement = false
        marker.isHidden = true
        host.addSubview(marker)
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(0.16)
        backdrop.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        backdrop.isHidden = true
        host.addSubview(backdrop)
        surface.layer.cornerRadius = 23
        surface.clipsToBounds = true
        surface.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        surface.isHidden = true
        surface.accessibilityViewIsModal = true
        host.addSubview(surface)
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.contentView.leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: surface.contentView.trailingAnchor, constant: -5),
            stack.topAnchor.constraint(equalTo: surface.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: surface.contentView.bottomAnchor, constant: -6)
        ])
        for (index, action) in Action.allCases.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: action.symbol, withConfiguration:
                UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)), for: .normal)
            button.tintColor = .white
            button.accessibilityLabel = action.rawValue
            button.tag = index
            button.addTarget(self, action: #selector(actionTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
    }

    /// Call from the host controller's viewDidLayoutSubviews.
    func layout() {
        guard let host else { return }
        let safe = host.safeAreaLayoutGuide.layoutFrame
        let next: Edge = host.bounds.width > host.bounds.height &&
            host.safeAreaInsets.left > host.safeAreaInsets.right + 5 ? .right : .left
        if previousSafeFrame != safe || edge != next {
            previousSafeFrame = safe
            edge = next
            reset()
        }
        backdrop.frame = host.bounds
        let width: CGFloat = 60
        let height: CGFloat = 156
        surface.frame = CGRect(x: edge == .left ? safe.minX + 10 : safe.maxX - width - 10,
                               y: safe.midY - height / 2, width: width, height: height)
        marker.frame = CGRect(x: edge == .left ? safe.minX + 12 : safe.maxX - 16,
                              y: safe.midY - 24, width: 4, height: 48)
    }

    /// Call when the host stops being the foreground game or changes orientation.
    func reset() {
        expiry?.cancel()
        expiry = nil
        swipeEdge = nil
        gate.reset()
        marker.isHidden = true
        backdrop.isHidden = true
        surface.isHidden = true
        surface.alpha = 1
        surface.transform = .identity
        isOpen = false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === pan, !isOpen, let host else { return false }
        let safe = host.safeAreaLayoutGuide.layoutFrame
        let p = touch.location(in: host)
        // Only a small side band inside the safe area, never the screen edge.
        let offset = edge == .left ? p.x - safe.minX : safe.maxX - p.x
        guard safe.width >= 160, safe.height >= 188,
              (12...40).contains(offset), abs(p.y - safe.midY) <= min(88, safe.height / 4) else { return false }
        swipeEdge = edge
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, let host, let swipeEdge, !isOpen else { return false }
        let delta = pan.translation(in: host)
        let signed = swipeEdge == .left ? delta.x : -delta.x
        return signed > 0 && signed >= abs(delta.y) * 1.15
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan
    }

    @objc private func panChanged(_ sender: UIPanGestureRecognizer) {
        guard !isOpen, let host, let swipeEdge else { return }
        if sender.state == .cancelled || sender.state == .failed {
            self.swipeEdge = nil
            return
        }
        guard sender.state == .ended else { return }
        self.swipeEdge = nil
        let delta = sender.translation(in: host)
        let now = ProcessInfo.processInfo.systemUptime
        switch gate.finish(inward: Double(swipeEdge == .left ? delta.x : -delta.x),
                           cross: Double(delta.y), now: now) {
        case .ignored: break
        case .armed:
            if hapticsEnabled { feedback.impactOccurred() }
            marker.isHidden = false
            onState("Preparado · vuelve a deslizar")
            expiry?.cancel()
            let deadline = gate.deadline
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.gate.deadline == deadline, !self.isOpen else { return }
                self.gate.reset()
                self.marker.isHidden = true
                self.onState("Sin activar")
            }
            expiry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + gate.interval, execute: work)
        case .opened: open()
        }
    }

    /// Also usable from a host-owned accessibility action.
    func open() {
        guard !isOpen, !previousSafeFrame.isNull, previousSafeFrame.width >= 160, previousSafeFrame.height >= 188 else { return }
        expiry?.cancel()
        gate.reset()
        marker.isHidden = true
        isOpen = true
        backdrop.isHidden = false
        surface.isHidden = false
        if !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled {
            surface.alpha = 0.6
            surface.transform = CGAffineTransform(translationX: edge == .left ? -16 : 16, y: 0)
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.87,
                           initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.surface.alpha = 1
                self.surface.transform = .identity
            }
        }
        onState("Panel abierto")
        UIAccessibility.post(notification: .layoutChanged, argument: stack.arrangedSubviews.first)
    }

    @objc private func closeTapped() {
        reset()
        onState("Sin activar")
    }

    @objc private func actionTapped(_ sender: UIButton) {
        guard isOpen, Action.allCases.indices.contains(sender.tag) else { return }
        let action = Action.allCases[sender.tag]
        reset()
        onAction(action)
    }

    func detach() {
        reset()
        host?.removeGestureRecognizer(pan)
        marker.removeFromSuperview()
        backdrop.removeFromSuperview()
        surface.removeFromSuperview()
        host = nil
    }
}
