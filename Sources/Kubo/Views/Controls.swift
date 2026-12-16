import SwiftUI

/// Borderless toolbar-style icon button with a soft hover circle. 28×28 target.
struct IconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(hovering ? Palette.textPrimary : Palette.textSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(hovering ? Palette.cardHover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Slight shrink on press, like native controls.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

/// A project shown as quiet secondary text with its space icon.
struct ProjectLabel: View {
    let project: Project
    var body: some View {
        HStack(spacing: 3) {
            ProjectIcon(project: project, size: 10)
            Text(project.name).lineLimit(1)
        }
        .font(.wCaption)
        .foregroundStyle(Palette.textSecondary)
    }
}

/// Removable project token, used in the task form.
struct ProjectTag: View {
    let project: Project
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 4) {
            ProjectIcon(project: project, size: 11)
            Text(project.name).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12))
                        .symbolRenderingMode(.hierarchical)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quitar \(project.name)")
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Palette.textPrimary)
        .padding(.leading, 8)
        .padding(.trailing, onRemove == nil ? 8 : 4)
        .padding(.vertical, 3)
        .background(Capsule().fill(Palette.control))
    }
}

/// Inset grouped box, like System Settings.
struct FormSection<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}

/// One row inside a `FormSection`: icon, label and a trailing control.
struct FormRow<Trailing: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(Palette.textSecondary)
                .frame(width: 18)
            Text(title).font(.wBody).foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }
}

struct RowDivider: View {
    var inset: CGFloat = 40
    var body: some View {
        Rectangle().fill(Palette.separator).frame(height: 0.5).padding(.leading, inset)
    }
}

/// Pill button: accent-filled for the main action, grey for the rest.
struct CapsuleButtonStyle: ButtonStyle {
    var prominent: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: prominent ? .semibold : .regular))
            .foregroundStyle(prominent ? Palette.onAccent : Palette.textPrimary)
            .padding(.horizontal, 16)
            .frame(minWidth: 88, minHeight: 32)
            .background(Capsule().fill(prominent ? Palette.accent : Palette.control))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(Motion.snappy, value: configuration.isPressed)
            .animation(Motion.hover, value: isEnabled)
    }
}

/// The file's own Finder icon.
/// A line icon like the rest of the app, not the Finder's coloured file icon.
struct FileIcon: View {
    var body: some View {
        Image(systemName: "doc")
            .font(.system(size: 14))
            .foregroundStyle(Palette.textSecondary)
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}
