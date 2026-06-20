// LyricsToplevel — the lyrics widget as a NORMAL window.
//
// A plain toplevel (FloatingWindow): the compositor gives it a title bar /
// decorations and handles moving, resizing, minimizing and tiling like any
// other application window. This is the alternative to the layer-shell overlay
// (LyricsWindow); Config.window.mode = "window" selects it (see shell.qml).
//
// The window manager handles move/resize/minimize via its frame. As a
// convenience we also let the user drag the header to move the window —
// delegated to the compositor via startSystemMove() (NOT our own math, unlike
// the overlay), so it's the native move with no input-region quirks. The card
// (LyricsContent) fills the window with squared corners (cornerRadius: 0) since
// a rounded card inside a square WM frame would leave mismatched corners.
import QtQuick
import Quickshell

FloatingWindow {
    id: win

    // Desired initial size; the compositor/user can resize from here.
    implicitWidth: Config.window.width
    implicitHeight: Config.window.height
    // Enforce the shared UX minimum (LyricsContent); the WM won't let the user
    // shrink below it.
    minimumSize: Qt.size(card.minWidth, card.minHeight)

    // Opaque background matching the card so the WM frame edges blend.
    color: Config.theme.background

    // Show the now-playing track in the title bar.
    title: card.trackTitle
           ? (card.trackTitle + (card.trackArtist ? " — " + card.trackArtist : ""))
           : "live-lrc"

    LyricsContent {
        id: card
        anchors.fill: parent
        cornerRadius: 0   // square: the WM frame provides the window's edges

        // Drag the header to move the window — handed to the compositor.
        MouseArea {
            width: parent.width
            height: card.headerHeight
            cursorShape: Qt.OpenHandCursor
            onPressed: win.startSystemMove()
        }
    }
}
