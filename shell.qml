// live-lrc entry point.
//
// Run with:  qs -p ./shell.qml   (or the `live-lrc` launcher from the flake)
//
// ShellRoot is Quickshell's top-level config object; it owns the single
// floating lyrics window. All real logic lives in qml/LyricsWindow.qml.
import Quickshell
import "qml"

ShellRoot {
    LyricsWindow {}
}
