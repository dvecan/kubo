import AppKit
import SwiftUI

/// Borderless panel that can still take keyboard focus.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class PanelLayout: ObservableObject {
    nonisolated static let width: CGFloat = 460
    nonisolated static let height: CGFloat = 800
    nonisolated static let flare: CGFloat = 22
    nonisolated static let radius: CGFloat = 18

    @Published var edge: ScreenEdge = .right
    /// 0 = still the tab, 1 = the whole panel.
    @Published var progress: CGFloat = 1
    /// Where the tab is, inside the panel (top-left origin), and what it shows.
    @Published var tabRect: CGRect = .zero
    @Published var badge = 0
    /// Set when the panel grows from a project's tab instead of the Kubo tab.
    @Published var project: Project?
    /// Closes the panel, for views that need to (set by PanelController).
    var close: () -> Void = {}
    /// Closes the panel into its tab, which then vanishes in a puff (the project was unpinned).
    var closeInPuff: () -> Void = {}
    /// 0 = the closed tab as it is, 1 = gone in a puff.
    @Published var puff: CGFloat = 0

    /// Room around the panel for its shadow, on every side but the screen edge.
    nonisolated static let shadowRoom: CGFloat = 40
    var margins: EdgeInsets {
        let m = Self.shadowRoom
        switch edge {
        case .right: return EdgeInsets(top: m, leading: m, bottom: m, trailing: 0)
        case .left: return EdgeInsets(top: m, leading: 0, bottom: m, trailing: m)
        case .bottom: return EdgeInsets(top: m, leading: m, bottom: 0, trailing: m)
        }
    }

    var insets: EdgeInsets {
        edge == .bottom
            ? EdgeInsets(top: 22, leading: Self.flare + 24, bottom: 18, trailing: Self.flare + 24)
            : EdgeInsets(top: Self.flare + 20, leading: 24, bottom: Self.flare + 16, trailing: 24)
    }
}

/// The panel that slides out of the screen edge when the tab is clicked.
@MainActor
final class PanelController {
    /// True while the file chooser is open.
    static var choosingFiles = false

    let layout = PanelLayout()
    var onClose: () -> Void = {}
    /// Where the tab will reappear, so the panel shrinks exactly into it.
    var restingTabRect: () -> CGRect? = { nil }
    private(set) var isOpen = false

    private let window: KeyPanel
    private let ui: UIState
    private var outsideClickMonitor: Any?
    private var restingFrame = NSRect.zero

    init(store: Store, ui: UIState) {
        self.ui = ui
        window = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        // No system shadow: in dark mode it adds a light rim that shows along the screen edge.
        // The panel draws its own shadow instead (see PanelRoot).
        window.hasShadow = false
        window.isMovable = false
        window.hidesOnDeactivate = false
        window.title = "Kubo"  // borderless, but VoiceOver still reads the window's name
        window.animationBehavior = .none

        layout.close = { [weak self] in self?.close() }
        layout.closeInPuff = { [weak self] in self?.close(puff: true) }
        let root = PanelRoot(close: { [weak self] in self?.close() })
            .environmentObject(store)
            .environmentObject(ui)
            .environmentObject(layout)
        window.contentView = NSHostingView(rootView: root)
    }


    /// Grows the panel out of the tab: the tab's black shape widens, then lengthens into the panel.
    func open(from tab: CGRect, edge: ScreenEdge, badge: Int, screen: NSScreen, project: Project? = nil) {
        let anchor = CGPoint(x: tab.midX, y: tab.midY)
        layout.edge = edge
        layout.badge = badge
        layout.project = project
        let vf = screen.visibleFrame
        let size: CGSize = edge == .bottom
            ? CGSize(width: PanelLayout.width + 2 * PanelLayout.flare, height: min(PanelLayout.height, vf.height - 8))
            : CGSize(width: PanelLayout.width, height: min(PanelLayout.height + 2 * PanelLayout.flare, vf.height))

        func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), max(lo, hi)) }
        var frame = NSRect(origin: .zero, size: size)
        switch edge {
        case .right:
            frame.origin = CGPoint(x: vf.maxX - size.width, y: clamp(anchor.y - size.height / 2, vf.minY, vf.maxY - size.height))
        case .left:
            frame.origin = CGPoint(x: vf.minX, y: clamp(anchor.y - size.height / 2, vf.minY, vf.maxY - size.height))
        case .bottom:
            frame.origin = CGPoint(x: clamp(anchor.x - size.width / 2, vf.minX, vf.maxX - size.width), y: vf.minY)
        }
        restingFrame = frame
        layout.tabRect = CGRect(x: tab.minX - frame.minX, y: frame.maxY - tab.maxY, width: tab.width, height: tab.height)

        let m = layout.margins
        let windowFrame = NSRect(x: frame.minX - m.leading, y: frame.minY - m.bottom,
                                 width: frame.width + m.leading + m.trailing, height: frame.height + m.top + m.bottom)
        window.setFrame(windowFrame, display: false)
        isOpen = true
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { layout.progress = Motion.reduce ? 1 : 0 }
        window.alphaValue = Motion.reduce ? 0 : 1
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(nil)

        if Motion.reduce {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; window.animator().alphaValue = 1 }
        } else {
            // Next frame, so the tab-shaped first frame is on screen before it grows.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isOpen else { return }
                withAnimation(.spring(response: 0.46, dampingFraction: 0.84)) {
                    self.layout.progress = 1
                }
            }
        }

        // Clicking anywhere outside the app closes the panel, except while the form is open, or on the microphone permission
        // dialog and the file chooser, which macOS draws in other processes.
        // A left click closes it on release, and only if the pointer stayed put: dragging a file or a
        // screenshot from another app onto the panel starts with a press outside, and must keep it open.
        var downAt: CGPoint?
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                // Nor while a task is being written: a click elsewhere (to copy something, say) must not hide the form.
                guard !AudioRecorder.askingPermission, !Self.choosingFiles, self?.ui.draft == nil else { return }
                let at = NSEvent.mouseLocation
                switch event.type {
                case .leftMouseDown: downAt = at
                case .leftMouseUp:
                    guard let start = downAt else { return }
                    downAt = nil
                    if hypot(at.x - start.x, at.y - start.y) < 6 { self?.close() }
                default: self?.close()
                }
            }
        }
    }

    #if DEBUG
    /// Freezes the tab-to-panel shape at `progress`, or ends the freeze with `nil`.
    func debugMorph(_ progress: CGFloat?) {
        var t = Transaction()
        t.disablesAnimations = true
        if let progress {
            withTransaction(t) { layout.progress = progress }
        } else {
            withTransaction(t) { layout.progress = 1 }
        }
    }

    /// Writes what the panel draws to a PNG (used to check the UI without screen recording).
    func snapshot(to url: URL) {
        guard let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif

    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// `puff`: the tab it shrinks into is going away, so it vanishes in a puff instead of handing over to it.
    /// Call it before the tab is removed, so the panel still shrinks into the tab's place.
    func close(puff: Bool = false) {
        guard isOpen else { return }
        isOpen = false
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        ui.showProjectPicker = false
        if ui.search?.isEmpty == true { ui.search = nil }

        let finish: () -> Void = { [weak self] in
            guard let self, !self.isOpen else { return }
            // Tab first, then the panel goes: both change in the same screen update.
            self.onClose()
            self.window.orderOut(nil)
            self.window.alphaValue = 1
        }
        if Motion.reduce {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; window.animator().alphaValue = 0 },
                                                 completionHandler: { Task { @MainActor in finish() } })
            return
        }
        // Shrinks back into the tab, at the tab's resting size, which then takes over in the same place.
        if let tab = restingTabRect() {
            let f = restingFrame
            layout.tabRect = CGRect(x: tab.minX - f.minX, y: f.maxY - tab.maxY, width: tab.width, height: tab.height)
        }
        // logicallyComplete: hand over to the tab once it looks done, not after the spring's long tail.
        if puff {
            // Vanishes while it shrinks: slow at first, so it still reads as going into its tab.
            withAnimation(.spring(response: 0.36, dampingFraction: 1)) { layout.progress = 0 }
            withAnimation(.easeIn(duration: 0.4)) {
                layout.puff = 1
            } completion: { [weak self] in
                finish()
                self?.layout.puff = 0
            }
            return
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 1), completionCriteria: .logicallyComplete) {
            layout.progress = 0
        } completion: {
            finish()
        }
    }


}
