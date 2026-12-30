//
//  InkBackButton.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — Back, drawn in ink instead of the system's glass
//  bubble. Put `inkBackButton()` on what a navigation destination shows.
//

import SwiftUI
import UIKit

extension View {
    /// The ink Back button on a pushed page.
    func inkBackButton() -> some View { modifier(InkBackButtonModifier()) }
}

private struct InkBackButtonModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden()
            .background(SwipeBackKeeper().accessibilityHidden(true))
            .toolbar {
                InkToolbarItem(placement: .topBarLeading) {
                    InkIconButton(symbol: "chevron.backward", label: "Back", size: 38) { dismiss() }
                }
            }
    }
}

// MARK: - Swipe back

/// UIKit turns off the swipe from the left edge when the system's Back
/// button is hidden. This lets it begin again on pushed pages.
private struct SwipeBackKeeper: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            let swipe = navigationController?.interactivePopGestureRecognizer
            swipe?.delegate = SwipeBackGate.shared
            swipe?.isEnabled = true
        }
    }
}

/// Lets the swipe begin only when there's a page to go back to: at a
/// stack's root, or mid-transition, it would freeze the stack. Shared,
/// since a recognizer doesn't keep its delegate alive.
@MainActor
private final class SwipeBackGate: NSObject, UIGestureRecognizerDelegate {
    static let shared = SwipeBackGate()

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let stack = gesture.view?.next as? UINavigationController else { return false }
        return stack.viewControllers.count > 1 && stack.transitionCoordinator == nil
    }
}
