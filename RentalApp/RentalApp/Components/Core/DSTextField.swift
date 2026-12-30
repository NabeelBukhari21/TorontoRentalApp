//
//  DSTextField.swift
//  RentalApp
//
//  Design System — Text input with animated focus ring, icon,
//  secure entry toggle, and inline error state.
//

import SwiftUI
import UIKit

struct DSTextField: View {

    let label: String
    let placeholder: String
    @Binding var text: String

    var icon: String? = nil
    var isSecure: Bool = false
    var errorMessage: String? = nil
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType? = nil

    @FocusState private var isFocused: Bool
    @State private var isSecureVisible = false

    private var hasError: Bool { errorMessage != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            // Forms that draw their own overline pass an empty label; don't
            // leave an empty line between it and the field.
            if !label.isEmpty {
                Text(label)
                    .font(DS.Typography.subheadline)
                    .foregroundStyle(DS.Colors.textSecondary)
            }

            HStack(spacing: DS.Spacing.md) {
                if let icon {
                    Image(systemName: icon)
                        .font(DS.Typography.brandFixed(16, weight: .medium))
                        .foregroundStyle(isFocused ? DS.Colors.brand : DS.Colors.textTertiary)
                }

                Group {
                    if isSecure && !isSecureVisible {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text)
                    }
                }
                .font(DS.Typography.body)
                .foregroundStyle(DS.Colors.textPrimary)
                .keyboardType(keyboardType)
                .textContentType(textContentType)
                .focused($isFocused)

                if isSecure {
                    Button {
                        isSecureVisible.toggle()
                    } label: {
                        Image(systemName: isSecureVisible ? "eye.slash.fill" : "eye.fill")
                            .font(DS.Typography.brandFixed(15, weight: .regular))
                            .foregroundStyle(DS.Colors.textTertiary)
                    }
                }
            }
            .padding(.horizontal, DS.Spacing.lg)
            .frame(height: 52)
            // An ink-edged field; its shadow turns cherry while you type in
            // it, and the edge turns red for an error.
            .inkPanel(radius: 14, lift: isFocused || hasError ? .hot : .soft, line: 2.5, drop: CGSize(width: 3, height: 4))
            .overlay {
                if hasError {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Colors.danger, lineWidth: 2.5)
                }
            }
            .animation(DS.Motion.gentle, value: isFocused)
            .animation(DS.Motion.gentle, value: hasError)

            if let errorMessage {
                Label(errorMessage, systemImage: DS.Icons.warning)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Colors.danger)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: - Previews

#Preview("Text Fields") {
    struct Demo: View {
        @State private var email = ""
        @State private var password = ""
        @State private var name = "Olivia"

        var body: some View {
            ZStack {
                DS.Colors.background.ignoresSafeArea()

                VStack(spacing: DS.Spacing.xl) {
                    DSTextField(
                        label: "Email",
                        placeholder: "you@example.com",
                        text: $email,
                        icon: "envelope.fill",
                        keyboardType: .emailAddress
                    )
                    DSTextField(
                        label: "Password",
                        placeholder: "Enter your password",
                        text: $password,
                        icon: "lock.fill",
                        isSecure: true
                    )
                    DSTextField(
                        label: "Full Name",
                        placeholder: "Your name",
                        text: $name,
                        icon: "person.fill",
                        errorMessage: "This name is already taken"
                    )
                }
                .padding(DS.Spacing.xxl)
            }
        }
    }
    return Demo()
}
