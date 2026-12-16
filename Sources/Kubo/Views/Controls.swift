import SwiftUI

/// Borderless toolbar-style icon button with a soft hover circle. 28×28 target.
struct IconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    /// On, for a button that toggles a mode.
    var active = false
    /// Shows the label in a bubble under it on hover, sooner and clearer than the system's tooltip.
    var tip = false
    var action: () -> Void
    @State private var hovering = false
    @State private var tipShown = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? Palette.accentText : hovering ? Palette.textPrimary : Palette.textSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(hovering ? Palette.cardHover : active ? Palette.control : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { on in
            hovering = on
            guard tip else { return }
            if on {
                Task { try? await Task.sleep(for: .milliseconds(400)); if hovering { tipShown = true } }
            } else { tipShown = false }
        }
        .animation(Motion.hover, value: hovering)
        // Its right side under the button's, so the bubble stays inside the panel next to its edge.
        .overlay(alignment: .topTrailing) {
            if tipShown {
                Text(label)
                    .font(.system(size: 11 * Font.textScale, weight: .medium))
                    .foregroundStyle(Palette.textPrimary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Palette.control))
                    .fixedSize()
                    .offset(y: 36)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(Motion.hover, value: tipShown)
        .zIndex(tipShown ? 1 : 0)
        .help(tip ? "" : label)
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
                        .frame(width: 24, height: 24).padding(-4)  // 24×24 target, same tag size
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quitar \(project.name)")
            }
        }
        .font(.system(size: 13 * Font.textScale, weight: .medium))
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
    /// Full width and taller, for the actions stacked at the bottom of a view.
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14 * Font.textScale, weight: prominent ? .semibold : .regular))
            .foregroundStyle(prominent ? Palette.onAccent : Palette.textPrimary)
            .padding(.horizontal, 16)
            .frame(minWidth: 88, maxWidth: wide ? .infinity : nil, minHeight: wide ? 40 : 32)
            .background(Capsule().fill(prominent ? Palette.accent : Palette.control))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(Motion.snappy, value: configuration.isPressed)
            .animation(Motion.hover, value: isEnabled)
    }
}

/// A wide capsule button that acts only after being held for `duration`: it fills from the left while held.
/// Let go early and it empties again. VoiceOver and other assistive tech get a plain action instead.
struct HoldButton: View {
    let title: String
    var duration: Double = 3
    let action: () -> Void
    @State private var progress: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        let label = Text(title).font(.system(size: 14 * Font.textScale))
        ZStack {
            Capsule().fill(hovering ? Palette.cardHover : Palette.control)
            Capsule().fill(Palette.accent)
                .scaleEffect(x: progress, anchor: .leading)
            // Only where the fill hasn't reached: its light edges would thin the dark text on top.
            label.foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mask(Rectangle().scaleEffect(x: 1 - progress, anchor: .trailing))
            // The same text in the filled colour, shown only over the filled part.
            // Full width, so the mask tracks the fill and not the text's own width.
            label.foregroundStyle(Palette.onAccent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mask(Rectangle().scaleEffect(x: progress, anchor: .leading))
        }
        .clipShape(Capsule())
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 40) {
            action()
        } onPressingChanged: { pressing in
            // `progress` is already 1 while it animates, so a release always empties it.
            withAnimation(pressing ? .linear(duration: duration) : Motion.snappy) { progress = pressing ? 1 : 0 }
        }
        .help(String(localized: "Mantén pulsado para completar"))
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// Takes a project out to the screen edge as its own tab, or back.
struct PinButton: View {
    let project: Project
    var size: CGFloat = 24
    @EnvironmentObject private var store: Store
    @State private var hovering = false
    private var full: Bool { !project.docked && !store.canDock }

    var body: some View {
        Button {
            withAnimation(Motion.snappy) { store.toggleDocked(project.id) }
        } label: {
            Image(systemName: project.docked ? "pin.fill" : "pin")
                .font(.system(size: size > 24 ? 13 : 11, weight: .medium))
                .foregroundStyle(project.docked ? Palette.accentText : (hovering ? Palette.textPrimary : Palette.textSecondary))
                .frame(width: size, height: size)
                .background(Circle().fill(hovering ? Palette.cardHover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(full)
        .opacity(full ? 0.4 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help(full ? String(localized: "Ya hay 8 proyectos en el borde") : project.docked ? String(localized: "Quitar del borde") : String(localized: "Sacar al borde"))
        .accessibilityLabel(project.docked ? String(localized: "Quitar \(project.name) del borde") : String(localized: "Sacar \(project.name) al borde"))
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

extension View {
    /// Content scrolling under the bottom of a scroll view fades out instead of being cut.
    /// The same height is added below the content, so the last row can scroll clear of the fade.
    func fadingBottomEdge(_ height: CGFloat = 24) -> some View {
        contentMargins(.bottom, height, for: .scrollContent)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: height)
                }
            }
    }
}

/// The look of a chip that opens a list: like the quick days, filled while its list is open.
private struct ChipLabel: View {
    let text: String
    let open: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Text(text).monospacedDigit()
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
        }
        .font(.system(size: 13 * Font.textScale, weight: .semibold))
        .foregroundStyle(open ? Palette.onAccent : Palette.textPrimary)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(open ? Palette.accent : (hovering ? Palette.cardHover : Palette.control)))
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
    }
}

/// One choice in a chip's list, or in the "…" menu.
struct ListRow: View {
    let title: String
    let selected: Bool
    var centered = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14 * Font.textScale, weight: selected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(selected ? Palette.onAccent : Palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: centered ? .center : .leading)
                .padding(.horizontal, centered ? 0 : 12)
                .background(Capsule().fill(selected ? Palette.accent : (hovering ? Palette.cardHover : .clear)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A choice as a chip; a click opens its options in a list in the panel's style.
struct ChipMenu: View {
    struct Option {
        let title: String
        let selected: Bool
        let action: () -> Void
    }
    let label: LocalizedStringKey
    let title: String
    let options: [Option]
    /// An option set apart under a separator, such as "Fecha y hora concretas…".
    var extra: Option? = nil
    @State private var open = false

    var body: some View {
        Button { open = true } label: { ChipLabel(text: title, open: open) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text(label))
            .accessibilityValue(title)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(spacing: 2) {
                    ForEach(options.indices, id: \.self) { i in row(options[i]) }
                    if let extra {
                        Divider().overlay(Palette.separator).padding(.vertical, 4)
                        row(extra)
                    }
                }
                .padding(6)
                .frame(minWidth: 200)
                .presentationBackground(Palette.panel)
            }
    }

    private func row(_ option: Option) -> some View {
        ListRow(title: option.title, selected: option.selected) { open = false; option.action() }
    }
}

/// A time as a chip like the quick days; a click opens the times of the day, every 15 minutes.
struct TimeChip: View {
    @Binding var minutes: Int
    @State private var open = false

    var body: some View {
        Button { open = true } label: { ChipLabel(text: Cal.time(minutes), open: open) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Hora"))
            .accessibilityValue(Cal.time(minutes))
            .popover(isPresented: $open, arrowEdge: .bottom) {
                TimeList(selected: minutes) { minutes = $0; open = false }
                    .presentationBackground(Palette.panel)
            }
    }
}

private struct TimeList: View {
    let selected: Int
    let pick: (Int) -> Void

    /// Every 15 minutes, plus the chosen time if it falls in between.
    private var times: [Int] { Array(Set(stride(from: 0, to: 24 * 60, by: 15)).union([selected])).sorted() }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(times, id: \.self) { m in
                        ListRow(title: Cal.time(m), selected: m == selected, centered: true) { pick(m) }.id(m)
                    }
                }
                .padding(6)
            }
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
        .frame(width: 120, height: 260)
    }
}
