import AppKit
import Combine
import SwiftUI

/// A focus timer (25 minutes unless another length is chosen): ready, running, paused, and a short "done" before it is ready again.
@MainActor
final class Pomodoro: ObservableObject {
    /// The lengths offered when clicking the time, in seconds.
    nonisolated static let choices = [1, 5, 10, 15, 25, 45, 50, 60, 90].map { $0 * 60 }
    /// The chosen length, kept between launches (once kept in minutes). One no longer offered goes back to 25 minutes.
    @Published var seconds = (UserDefaults.standard.object(forKey: "pomodoro.seconds") as? Int
        ?? (UserDefaults.standard.object(forKey: "pomodoro.minutes") as? Int).map { $0 * 60 })
        .flatMap { choices.contains($0) ? $0 : nil } ?? 25 * 60 {
        didSet { UserDefaults.standard.set(seconds, forKey: "pomodoro.seconds") }
    }
    var focus: TimeInterval { TimeInterval(seconds) }
    /// How long the tab rings, open, once the focus is over.
    nonisolated static let doneFor: TimeInterval = 10

    enum Phase: Equatable {
        case ready
        case running(until: Date)
        case paused(left: TimeInterval)
        case done(at: Date)
    }

    @Published private(set) var phase = Phase.ready
    @Published private(set) var now = Date()
    var onFinish: () -> Void = {}
    private var ticker: Timer?

    var remaining: TimeInterval { remaining(at: now) }
    /// At any instant, not only at the last tick, so the fill can move every frame.
    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .ready: focus
        case .running(let until): max(0, until.timeIntervalSince(now))
        case .paused(let left): left
        case .done: 0
        }
    }
    var progress: Double { progress(at: now) }
    func progress(at now: Date) -> Double { 1 - remaining(at: now) / focus }

    func start(now: Date = Date()) { self.now = now; phase = .running(until: now + focus); startTicker() }
    func pause(now: Date = Date()) {
        guard case .running(let until) = phase else { return }
        phase = .paused(left: max(0, until.timeIntervalSince(now)))
    }
    func resume(now: Date = Date()) {
        guard case .paused(let left) = phase else { return }
        self.now = now
        phase = .running(until: now + left)
    }
    func stop() { phase = .ready }

    func tick(now: Date = Date()) {
        self.now = now
        switch phase {
        case .running(let until) where now >= until:
            phase = .done(at: now)
            onFinish()
        case .done(let at) where now.timeIntervalSince(at) >= Self.doneFor:
            phase = .ready
        default: break
        }
    }

    private func startTicker() {
        guard ticker == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// "24:59"
    nonisolated static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// The pomodoro's tab, before the Kubo tab: on its left at the bottom, above it on the sides.
/// shortcut: the timer lives in memory only, so quitting Kubo drops a running focus; persist it if that matters.
@MainActor
final class PomodoroTab {
    /// Body length along the edge, sized for the longest row: clock, "Empezar", gap and 25:00.
    nonisolated static let length: CGFloat = {
        let font = NSFont.systemFont(ofSize: ProjectTabs.nameSize, weight: .medium)
        let w = { (s: String) in (s as NSString).size(withAttributes: [.font: font]).width }
        return ceil(16 + 15 + 8 + w(String(localized: "Empezar")) + ProjectTabs.countGap + w("25:00") + 16)
    }()
    /// Room it takes before the Kubo tab, gap included.
    nonisolated static let room: CGFloat = length + ProjectTabs.gap

    /// Hidden from the panel's clock button; on until then.
    nonisolated static let shownKey = "pomodoroShown"
    static var shown: Bool { UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }

    /// How far it stands out of the edge while it rings.
    nonisolated static let openThickness: CGFloat = 112
    /// One swing of the bell, and its sound.
    nonisolated static let ringEvery: TimeInterval = 1.2

    let pomodoro = Pomodoro()
    private let window: NSPanel
    private let host: NSHostingView<PomodoroTabView>
    private var hidden = false
    private var ringing: AnyCancellable?
    private var ringer: Timer?
    /// The window is open to the ringing size; it opens before the tab grows and closes after it shrinks.
    private var open = false

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isFloatingPanel = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        window.animationBehavior = .none
        host = NSHostingView(rootView: PomodoroTabView(pomodoro: pomodoro, edge: .right, thickness: 0))
        window.contentView = host
        ringing = pomodoro.$phase
            .map { if case .done = $0 { true } else { false } }
            .removeDuplicates()
            .sink { [weak self] on in self?.ring(on) }
    }

    private func ring(_ on: Bool) {
        ringer?.invalidate()
        ringer = nil
        if on {
            setOpen(true)
            let bell = NSSound(named: "Glass")
            bell?.play()
            let t = Timer(timeInterval: Self.ringEvery, repeats: true) { _ in bell?.stop(); bell?.play() }
            RunLoop.main.add(t, forMode: .common)
            ringer = t
        } else {
            // After the tab has shrunk back, unless it rings again meanwhile.
            DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.reduce ? 0 : 0.6)) { [weak self] in
                guard let self, ringer == nil else { return }
                setOpen(false)
            }
        }
    }

    private func setOpen(_ on: Bool) {
        open = on
        guard let edge, let tabBody else { return }
        window.setFrame(frame(tabBody, edge: edge), display: true)
    }

    private func frame(_ body: CGRect, edge: ScreenEdge) -> CGRect {
        let o = TabController.outline(of: body, edge: edge)
        guard open else { return o }
        let t = Self.openThickness
        return switch edge {
        case .bottom: CGRect(x: o.minX, y: o.minY, width: o.width, height: t)
        case .right: CGRect(x: o.maxX - t, y: o.minY, width: t, height: o.height)
        case .left: CGRect(x: o.minX, y: o.minY, width: t, height: o.height)
        }
    }

    /// The tab's body before `tab` (the Kubo tab's resting rect).
    nonisolated static func body(before tab: CGRect, edge: ScreenEdge) -> CGRect {
        edge == .bottom
            ? CGRect(x: tab.minX - ProjectTabs.gap - length, y: tab.minY, width: length, height: tab.height)
            : CGRect(x: tab.minX, y: tab.maxY + ProjectTabs.gap, width: tab.width, height: length)
    }

    private var edge: ScreenEdge?
    private var tabBody: CGRect?

    func layout(before tab: CGRect, edge: ScreenEdge, animated: Bool) {
        let edgeChanged = edge != self.edge
        self.edge = edge
        let body = Self.body(before: tab, edge: edge)
        tabBody = body
        host.rootView = PomodoroTabView(pomodoro: pomodoro, edge: edge, thickness: edge == .bottom ? body.height : body.width)
        ProjectTabs.move(window, to: frame(body, edge: edge), animated: animated, edgeChanged: edgeChanged)
        if !Self.shown { window.orderOut(nil) } else if !hidden { window.orderFrontRegardless() }
    }

    /// Back after the panel closed: out of the edge like the project tabs, first since it comes first.
    func reveal() {
        hidden = false
        guard Self.shown else { return }
        guard let edge, !Motion.reduce else { return window.orderFrontRegardless() }
        ProjectTabs.slideOut(window, to: window.frame, edge: edge, delay: 0)
    }

    func setHidden(_ hide: Bool) {
        hidden = hide
        if hide || !Self.shown { window.orderOut(nil) } else { window.orderFrontRegardless() }
    }
}

/// Same shape, colours, paddings and type as the other tabs. Ready: clock, "Empezar" and 25:00.
/// Running or paused: controls and time, while the badge's yellow fills the tab like the Completar button.
/// On the sides the same row reads upwards, and the yellow rises from the bottom.
struct PomodoroTabView: View {
    @ObservedObject var pomodoro: Pomodoro
    let edge: ScreenEdge
    /// Out of the edge at rest; while it rings it takes the whole (open) window.
    let thickness: CGFloat

    @State private var choosing = false
    /// Mouse button down: the face dims at once, like the other tabs.
    @State private var pressed = false

    private var vertical: Bool { edge != .bottom }
    private var ready: Bool { pomodoro.phase == .ready }

    var body: some View {
        // The wave keeps moving while the time runs, and the bell while it rings.
        let running = if case .running = pomodoro.phase { true } else { false }
        let endedAt: Date? = if case .done(let at) = pomodoro.phase { at } else { nil }
        GeometryReader { geo in
            let full = vertical ? geo.size.width : geo.size.height
            let across = endedAt != nil ? full : min(thickness, full)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !(running || endedAt != nil) || Motion.reduce)) { context in
                let phase = Motion.reduce ? 0 : context.date.timeIntervalSinceReferenceDate * 2.4
                // From the frame's own time, not the half-second tick, so it grows smoothly.
                let fill = ready ? 0 : CGFloat(pomodoro.progress(at: running && !Motion.reduce ? context.date : pomodoro.now))
                ZStack {
                    face(fill: fill, phase: phase, open: endedAt != nil)
                    if let endedAt { bell(swinging: context.date.timeIntervalSince(endedAt), across: across) }
                }
                // While it rings, a click anywhere on the open tab ends it, not only on the row.
                .onTapGesture { if endedAt != nil { pomodoro.stop() } }
            }
            .frame(width: vertical ? across : nil, height: vertical ? nil : across)
            .frame(width: geo.size.width, height: geo.size.height,
                   alignment: edge == .bottom ? .bottom : edge == .right ? .trailing : .leading)
        }
        // Grows out of the edge as it starts ringing, and back in.
        .animation(Motion.reduce ? nil : .spring(response: 0.45, dampingFraction: 0.72), value: endedAt != nil)
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !pressed { pressed = true } }
            .onEnded { _ in pressed = false })
        // On the whole tab, so on the sides it points at the tab and not at the turned row. Like the panel's lists.
        .popover(isPresented: $choosing, arrowEdge: edge == .bottom ? .top : edge == .right ? .leading : .trailing) {
            VStack(spacing: 2) {
                ForEach(Pomodoro.choices, id: \.self) { s in
                    ListRow(title: String(localized: "\(s / 60) min"), selected: s == pomodoro.seconds) {
                        pomodoro.seconds = s
                        choosing = false
                    }
                }
            }
            .padding(6)
            .frame(width: 140)
            .presentationBackground(Palette.panel)
        }
    }

    /// Rung at the top of the open tab: a wide, steady swing from its top, slowing at each side,
    /// one full swing per ring. It eases in over the first moment instead of jumping.
    private func bell(swinging t: TimeInterval, across: CGFloat) -> some View {
        let angle = Motion.reduce ? 0 : 30 * min(1, t / 0.4) * sin(2 * .pi * t / PomodoroTab.ringEvery)
        // From the outer face, like the reference: 40 pt in.
        let inset = 40.0
        return GeometryReader { geo in
            Image(systemName: "bell.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Palette.tabBadgeText)
                .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: -0.1))  // hung just above it
                .position(edge == .bottom ? CGPoint(x: geo.size.width / 2, y: inset)
                          : edge == .right ? CGPoint(x: inset, y: geo.size.height / 2)
                          : CGPoint(x: geo.size.width - inset, y: geo.size.height / 2))
        }
        .opacity(across > thickness + 40 ? 1 : 0)  // only once there is room for it
        .accessibilityLabel(Text("Foco terminado"))
    }

    private func face(fill: CGFloat, phase: Double, open: Bool) -> some View {
        let f = TabController.flare
        return GeometryReader { geo in
            let along = vertical ? geo.size.height : geo.size.width
            let across = vertical ? geo.size.width : geo.size.height
            // Everything inside is laid out as the bottom row, then turned to read upwards on the sides.
            let turned = { (v: AnyView) in
                v.frame(width: along, height: across)
                    .rotationEffect(.degrees(vertical ? -90 : 0))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            ZStack {
                NotchShape(edge: edge, radius: TabController.cornerRadius, flare: f).fill(Palette.tabBg)
                NotchShape(edge: edge, radius: TabController.cornerRadius, flare: f).fill(Palette.tabBadge)
                    .mask(turned(AnyView(Wave(progress: fill, phase: phase))))
                // Open, the row keeps to the edge and leaves the rest to the bell.
                turned(AnyView(ZStack {
                    // Yellow text where the fill has not reached, brown text over it.
                    row.foregroundStyle(Palette.tabFg)
                        .mask(Wave(progress: fill, phase: phase, behind: true))
                    row.foregroundStyle(Palette.tabBadgeText)
                        .mask(Wave(progress: fill, phase: phase))
                }
                .frame(maxHeight: .infinity, alignment: open ? (edge == .left ? .top : .bottom) : .center)
                .opacity(pressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.1), value: pressed)))
            }
        }
    }

    /// Paddings of the row before it is turned: 10 on the outer side, 14 on the edge side, 16 along it, plus the flares.
    private var insets: EdgeInsets {
        let (outer, inner): (CGFloat, CGFloat) = (10, 14)
        let along = 16 + TabController.flare
        // Turned -90°, the row's top faces left: the outer side on the right edge, the edge itself on the left one.
        return edge == .left
            ? EdgeInsets(top: inner, leading: along, bottom: outer, trailing: along)
            : EdgeInsets(top: outer, leading: along, bottom: inner, trailing: along)
    }

    private var row: some View {
        HStack(spacing: 8) {
            switch pomodoro.phase {
            case .ready:
                Image(systemName: "clock.fill").font(.system(size: 12, weight: .medium))  // a filled circle reads smaller; 12 matches the project icons at 11
                text(String(localized: "Empezar"))
                // A click anywhere from the gap to the tab's end picks another length:
                // the shape takes in the row's paddings there too, without moving the layout.
                Button { choosing = true } label: {
                    HStack(spacing: 8) {
                        Spacer(minLength: ProjectTabs.countGap - 2 * 8)  // the row's spacing goes on both sides of it
                        text(Pomodoro.clock(pomodoro.focus)).monospacedDigit()
                    }
                    .padding(EdgeInsets(top: insets.top, leading: 0, bottom: insets.bottom, trailing: insets.trailing))
                    .contentShape(Rectangle())
                    .padding(EdgeInsets(top: -insets.top, leading: 0, bottom: -insets.bottom, trailing: -insets.trailing))
                }
                .buttonStyle(.plain)
                .help(Text("Duración"))
                .accessibilityLabel(Text("Duración"))
            case .running, .paused:
                if case .running = pomodoro.phase {
                    control("pause.fill", "Pausar") { pomodoro.pause() }
                } else {
                    control("play.fill", "Reanudar") { pomodoro.resume() }
                }
                control("stop.fill", "Detener") { pomodoro.stop() }
                Spacer(minLength: ProjectTabs.countGap - 2 * 8)  // the row's spacing goes on both sides of it
                text(Pomodoro.clock(pomodoro.remaining)).monospacedDigit()
            case .done:
                Spacer(minLength: 0)
                text(String(localized: "Terminar foco"))
                Spacer(minLength: 0)
            }
        }
        .padding(insets)
        .contentShape(Rectangle())
        .onTapGesture {
            if ready { pomodoro.start() } else if case .done = pomodoro.phase { pomodoro.stop() }  // ends the ringing
        }
        .accessibilityElement(children: ready ? .ignore : .contain)
        .accessibilityLabel(ready ? Text("Empezar foco") : Text(Pomodoro.clock(pomodoro.remaining)))
        .accessibilityAddTraits(ready ? .isButton : [])
        .accessibilityAction { if ready { pomodoro.start() } }
    }

    /// The project tabs' type.
    private func text(_ string: String) -> some View {
        Text(string).font(.system(size: ProjectTabs.nameSize, weight: .medium)).lineLimit(1).fixedSize()
    }

    private func control(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(Text(label))
    }
}

/// The fill's front as a moving wave instead of a straight line: filled from the left up to `progress`,
/// or, with `behind`, from the wave to the right.
private struct Wave: Shape {
    var progress: CGFloat
    var phase: Double
    var behind = false
    static let amplitude: CGFloat = 3
    static let wavelength: CGFloat = 26

    func path(in rect: CGRect) -> Path {
        let a = Self.amplitude
        // Past both ends at 0 and 1, so no sliver of wave shows when empty or full.
        let front = rect.minX - 2 * a + progress * (rect.width + 4 * a)
        let x = { (y: CGFloat) in front + a * CGFloat(sin(Double(y / Self.wavelength) * 2 * .pi + phase)) }
        var p = Path()
        p.move(to: CGPoint(x: behind ? rect.maxX : rect.minX, y: rect.minY))
        for y in stride(from: rect.minY, through: rect.maxY, by: 2) { p.addLine(to: CGPoint(x: x(y), y: y)) }
        p.addLine(to: CGPoint(x: x(rect.maxY), y: rect.maxY))
        p.addLine(to: CGPoint(x: behind ? rect.maxX : rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
