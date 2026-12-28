import SwiftUI
import UIKit

/// Surveille la fenetre entiere, feuilles comprises : signale chaque toucher (verrouillage
/// automatique) et la couvre d'un flou des qu'elle n'est plus active, pour que les montants
/// n'apparaissent pas dans le selecteur d'applications.
struct WindowGuard: UIViewRepresentable {
    let onTouch: () -> Void

    func makeUIView(context: Context) -> GuardView { GuardView(onTouch: onTouch) }
    func updateUIView(_ view: GuardView, context: Context) {}

    final class GuardView: UIView {
        private let onTouch: () -> Void
        private var cover: UIWindow?

        init(onTouch: @escaping () -> Void) {
            self.onTouch = onTouch
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(hide), name: UIScene.willDeactivateNotification, object: nil)
            center.addObserver(self, selector: #selector(show), name: UIScene.didActivateNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            #if DEBUG
            if ProcessInfo.processInfo.environment["SANS_GARDE"] != nil { return } // DIAGNOSTIC
            #endif
            window?.addGestureRecognizer(TouchObserver(onTouch))
        }

        @objc private func hide() {
            guard cover == nil, let scene = window?.windowScene else { return }
            let controller = UIViewController()
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            blur.frame = controller.view.bounds
            blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            controller.view.addSubview(blur)
            let cover = UIWindow(windowScene: scene)
            cover.windowLevel = .alert + 1
            cover.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
            cover.rootViewController = controller
            cover.isHidden = false
            self.cover = cover
        }

        @objc private func show() {
            cover?.isHidden = true
            cover = nil
        }
    }

    /// Ne reconnait jamais rien : regarde passer les touchers sans les retenir.
    private final class TouchObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
        private let onTouch: () -> Void

        init(_ onTouch: @escaping () -> Void) {
            self.onTouch = onTouch
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delegate = self
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onTouch()
            state = .failed
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    }
}
