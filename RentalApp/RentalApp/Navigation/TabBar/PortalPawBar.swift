//
//  PortalPawBar.swift
//  RentalApp (Purrperty)
//
//  Navigation — The paw bar over a portal's TabView: the bar, the manga
//  cut between tabs, and getting out of the keyboard's way. Shared by the
//  tenant and vendor portals.
//

import Combine
import SwiftUI
import UIKit

private struct PortalPawBar: ViewModifier {
    let items: [PawBarItem]
    @Binding var selection: Int
    /// Off on iPad and at the largest text sizes, where the system's bar
    /// stays.
    let isUsed: Bool
    let isShown: Bool
    @Binding var isKeyboardUp: Bool
    let model: TabBarModel
    @Environment(\.feedback) private var feedback

    func body(content: Content) -> some View {
        content
            .overlay { if isUsed { PanelCut(trigger: selection) } }
            .overlay(alignment: .bottom) {
                if isShown {
                    PawBar(items: items, selection: $selection, model: model)
                        .ignoresSafeArea(.keyboard)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(DS.Motion.smooth, value: isShown)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardUp = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardUp = false }
            .onAppear { model.feedback = feedback }
            .onChange(of: selection) { _, _ in model.reset() }
    }
}

extension View {
    func pawBar(_ items: [PawBarItem], selection: Binding<Int>, isUsed: Bool, isShown: Bool,
                isKeyboardUp: Binding<Bool>, model: TabBarModel) -> some View {
        modifier(PortalPawBar(items: items, selection: selection, isUsed: isUsed, isShown: isShown,
                              isKeyboardUp: isKeyboardUp, model: model))
    }
}
