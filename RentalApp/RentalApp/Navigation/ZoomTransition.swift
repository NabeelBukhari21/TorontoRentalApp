//
//  ZoomTransition.swift
//  RentalApp (Purrperty)
//
//  Navigation — Zoom into detail. A card marks itself as the source for
//  the route it opens; the pushed page zooms out of it, and shrinks back
//  into it on the way back (the system's zoom transition, which falls
//  back to a fade under Reduce Motion). One namespace per tab stack.
//

import SwiftUI

private struct ZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// The tab stack's namespace for zoom transitions.
    var zoomNamespace: Namespace.ID? {
        get { self[ZoomNamespaceKey.self] }
        set { self[ZoomNamespaceKey.self] = newValue }
    }
}

extension AppRoute {
    /// Pages that zoom out of the card that opened them.
    var zooms: Bool {
        switch self {
        case .propertyDetail, .maintenanceDetail: true
        default: false
        }
    }
}

private struct ZoomSource: ViewModifier {
    let route: AppRoute
    let isEnabled: Bool
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace, route.zooms, isEnabled {
            content.matchedTransitionSource(id: route, in: namespace)
        } else {
            content
        }
    }
}

private struct ZoomDestination: ViewModifier {
    let route: AppRoute
    @Environment(\.zoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace, route.zooms {
            content.navigationTransition(.zoom(sourceID: route, in: namespace))
        } else {
            content
        }
    }
}

extension View {
    /// This card opens `route`; its page zooms out of it. Pass `false`
    /// where the same item also shows elsewhere on screen, so each route
    /// has one source.
    func zoomSource(for route: AppRoute, isEnabled: Bool = true) -> some View {
        modifier(ZoomSource(route: route, isEnabled: isEnabled))
    }

    /// A pushed page that zooms out of its card, when it has one.
    func zoomDestination(for route: AppRoute) -> some View {
        modifier(ZoomDestination(route: route))
    }
}

/// Gives a tab's navigation stack its own zoom namespace.
struct ZoomScope<Content: View>: View {
    @Namespace private var namespace
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().environment(\.zoomNamespace, namespace)
    }
}
