// RecordingPanel.swift
// FloatingPanel: NSPanel subclass that floats above all windows.
// Uses orderFront (not makeKeyAndOrderFront) — target app keeps keyboard focus.

import AppKit
import SwiftUI

// MARK: - FloatingPanel

final class FloatingPanel: NSPanel {

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 195),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing:   .buffered,
            defer:     false
        )
        level              = .floating
        hidesOnDeactivate  = false
        titlebarAppearsTransparent = true
        titleVisibility    = .hidden
        isMovableByWindowBackground = true
        backgroundColor    = .clear
        isOpaque           = false
        hasShadow          = true
        // Auf jedem Schreibtisch und über Vollbild-Apps sichtbar, nicht nur auf dem,
        // auf dem das Fenster zum ersten Mal erschien.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey:  Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - PanelController

@MainActor
final class PanelController {

    private static let width: CGFloat = 400

    private var panel: FloatingPanel?
    private var hostingController: NSHostingController<AnyView>?

    /// Shows the panel without stealing keyboard focus.
    func show(viewModel: RecordingViewModel) {
        if panel == nil {
            let p = FloatingPanel()
            let hc = NSHostingController(rootView: AnyView(
                RecordingPanelContent()
                    .environmentObject(viewModel)
                    .environmentObject(AppSettings.shared)
            ))
            // Größe bestimmt das Fenster (resize(to:)), nicht SwiftUI.
            hc.sizingOptions = []
            p.contentViewController = hc
            // contentViewController übernimmt die Größe der Ansicht, anfangs 0 × 0.
            // Ohne diese Zeile blieb das Fenster unsichtbar klein.
            p.setContentSize(NSSize(width: Self.width, height: 195))
            panel = p
            hostingController = hc
        }
        guard let panel else { return }
        if !panel.isVisible {
            positionPanelNearTopCenter(panel)
        }
        // orderFront wirkt nur, solange VoiKoo die aktive App ist, beim Diktieren also nie.
        // orderFrontRegardless holt das Fenster trotzdem nach vorn, ohne VoiKoo zu
        // aktivieren: die Ziel-App behält den Tastaturfokus.
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// Animates the panel to a new height, keeping the top edge fixed.
    func resize(to height: CGFloat) {
        guard let p = panel else { return }
        let current = p.frame
        let newY = current.maxY - height
        let newFrame = NSRect(x: current.minX, y: newY, width: Self.width, height: height)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            p.animator().setFrame(newFrame, display: true)
        }
    }

    // MARK: - Positioning

    /// Oben mittig auf dem Bildschirm mit dem Mauszeiger, also dort, wo gerade gearbeitet wird.
    private func positionPanelNearTopCenter(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let screen else { panel.center(); return }
        let f = screen.visibleFrame
        let s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: f.midX - s.width / 2,
                                     y: f.maxY - s.height - 20))
    }
}
