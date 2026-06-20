// live-lrc entry point.
//
// Run with:  qs -p ./shell.qml   (or the `live-lrc` launcher from the flake)
//
// ShellRoot is Quickshell's top-level config object; it owns the single lyrics
// window. Config.window.mode picks how that window is presented — a frameless
// floating overlay (default) or a normal WM-managed window — and the Loader
// instantiates only the matching one. All real logic lives in
// qml/LyricsContent.qml; the two wrappers just window it differently.
import QtQuick
import Quickshell
import "qml"

ShellRoot {
    Loader {
        readonly property Component overlay: LyricsWindow {}
        readonly property Component normal: LyricsToplevel {}
        sourceComponent: Config.window.mode === "window" ? normal : overlay
    }
}
