// LyricsToplevel — the lyrics widget as a NORMAL window.
//
// A plain toplevel (FloatingWindow): the compositor gives it a title bar /
// decorations and handles moving, resizing, minimizing and tiling like any
// other application window. This is the alternative to the layer-shell overlay
// (LyricsWindow); Config.window.mode = "window" selects it (see shell.qml).
//
// There's deliberately nothing here but the window frame: no clickthrough mask,
// no in-surface drag, no resize grip — the window manager does all of that. The
// card (LyricsContent) simply fills the window. Its corners are squared off
// (cornerRadius: 0) since a rounded card inside a square WM frame would leave
// mismatched corners; the live zoom/alignment toolbar still works as usual.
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
    }
}
