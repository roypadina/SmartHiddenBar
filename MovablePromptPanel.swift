import AppKit
import SwiftUI

@MainActor
final class MovablePromptPanel: PopupMovePanel {
    private var screens: NSObjectProtocol?

    func place(size: NSSize, insets: EdgeInsets, visibleFrame: NSRect, move: PopupMove? = nil,
               fallback: @escaping @MainActor () -> NSRect? = { (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame }) {
        let move = move ?? PopupMove()
        let left = insets.leading, top = insets.top, horizontal = insets.leading + insets.trailing
        setFrame(Self.defaultFrame(size, in: visibleFrame), display: false)
        popupMove = move
        move.attach(to: self) { size in
            PopupMove.Card(width: size.width - horizontal, leftInset: left, topInset: top)
        }
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                         object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let visibleFrame = fallback() else { return }
                let card = PopupMove.Card(width: size.width - horizontal, leftInset: left, topInset: top)
                move.setFrame(move.placed(Self.defaultFrame(size, in: visibleFrame), card: card), on: self)
            }
        }
    }

    private static func defaultFrame(_ size: NSSize, in visible: NSRect) -> NSRect {
        NSRect(x: visible.maxX - size.width, y: visible.maxY - size.height, width: size.width, height: size.height)
    }

    func stopMoving() {
        if let screens { NotificationCenter.default.removeObserver(screens) }
        screens = nil
        popupMove?.detach()
    }
}
