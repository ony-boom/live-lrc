// LyricsWindow — the lyrics widget as a floating, draggable OVERLAY.
//
// Implemented as a FULL-SCREEN, transparent layer-shell overlay (PanelWindow +
// WlrLayershell) whose only visible content is a movable rounded card
// (LyricsContent). This design is deliberate:
//
//   * Layer-shell surfaces are never tiled by the compositor, so the widget
//     genuinely floats above other windows.
//   * The card is moved by changing a child Item's x/y INSIDE a static surface,
//     never by moving the surface itself. Moving the surface (via `margins`)
//     makes the compositor reconfigure it and shifts the pointer's
//     surface-local coordinates mid-drag — which causes the drag to oscillate
//     and glitch. Moving an item inside a fixed surface has no such feedback.
//   * A clickthrough `mask` restricts input to the card, so the rest of the
//     full-screen overlay passes pointer events through to the desktop.
//
// All the actual widget logic + visuals live in LyricsContent. This file only
// adds the overlay-specific bits: the clickthrough mask, in-surface drag/resize,
// and persistence of the card geometry. The normal-window variant is
// LyricsToplevel.qml; Config.window.mode selects between them (see shell.qml).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: win

    // Layer from config: top (above windows) | overlay (above fullscreen) |
    // bottom (behind everything).
    WlrLayershell.layer: Config.window.layer === "overlay" ? WlrLayer.Overlay
                       : Config.window.layer === "bottom" ? WlrLayer.Bottom
                       : WlrLayer.Top
    WlrLayershell.namespace: "live-lrc"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Fill the screen (all four anchors) but reserve no space and stay
    // transparent — only the card is drawn, and only the card is clickable.
    anchors { top: true; left: true; right: true; bottom: true }
    exclusiveZone: 0
    color: "transparent"

    // True while the user is dragging or resizing the card.
    readonly property bool interacting: dragArea.pressed || gripArea.pressed

    // Only the card receives clicks; everything else passes through to windows
    // below. Use EXPLICIT geometry (not `item: card`) so the clickable region is
    // guaranteed to be the full card rect — `item:` was leaving part of the card
    // (its right side, where the controls live) outside the input region. No
    // radius here: a rounded mask would clip clicks at the corners; visual
    // rounding stays on the card.
    //
    // WHILE dragging/resizing, expand the input region to the whole surface: a
    // layer-shell mask overrides Qt's pointer grab, so a fast drag that lets the
    // pointer outrun the card would leave the card-sized region and the
    // compositor would stop sending motion events (the drag stalls). A
    // full-surface region during interaction keeps the pointer inside it.
    mask: Region {
        x: win.interacting ? 0 : card.x
        y: win.interacting ? 0 : card.y
        width: win.interacting ? win.width : card.width
        height: win.interacting ? win.height : card.height
    }

    // Live card geometry. LOCAL and writable, with plain Config defaults — NOT
    // bound to UiState.*. UiState loads from disk asynchronously and bindings onto
    // the singleton's JsonAdapter don't re-evaluate when that load lands, so a
    // binding here would never pick up the persisted value. Instead we seed from
    // UiState once it has loaded (seedGeometry, wired below) and assign directly on
    // drag/resize; UiState is written separately for persistence.
    property real cardX: Config.window.x
    property real cardY: Config.window.y
    property real cardW: Config.window.width
    property real cardH: Config.window.height

    // Minimum card size when resizing — the shared UX minimum (LyricsContent).
    readonly property int minCardW: card.minWidth
    readonly property int minCardH: card.minHeight

    // Apply persisted card geometry from UiState (call once UiState has loaded).
    // Each value only overrides when actually set (sentinel guards), so
    // first-run defaults survive.
    function seedGeometry() {
        if (UiState.winX >= 0) win.cardX = UiState.winX;
        if (UiState.winY >= 0) win.cardY = UiState.winY;
        if (UiState.winW > 0) win.cardW = UiState.winW;
        if (UiState.winH > 0) win.cardH = UiState.winH;
    }

    Component.onCompleted: seedGeometry()
    Connections {
        target: UiState
        function onLoadedFromDisk() { win.seedGeometry(); }
    }

    // The visible surface: the widget card, freely positioned inside the
    // (static, full-screen) window via x/y. LyricsContent draws + drives itself;
    // this window only positions it and layers drag/resize affordances on top.
    LyricsContent {
        id: card
        x: win.cardX
        y: win.cardY
        width: win.cardW
        height: win.cardH

        // Drag handle over the header region. Layered on top of the content
        // (which puts nothing interactive in the header), so a press there moves
        // the card. Glitch-free drag: work in the STATIC window frame via
        // mapToItem(null, ...). The pointer's scene position is invariant to
        // where the card is, so moving the card can't feed back into the next
        // event (unlike a moving surface).
        MouseArea {
            id: dragArea
            width: parent.width
            height: card.headerHeight
            enabled: Config.behavior.draggable
            cursorShape: Qt.OpenHandCursor
            property real grabX
            property real grabY
            onPressed: function(e) {
                const p = mapToItem(null, e.x, e.y);
                grabX = p.x - card.x;
                grabY = p.y - card.y;
            }
            onPositionChanged: function(e) {
                const p = mapToItem(null, e.x, e.y);
                const maxX = Math.max(0, win.width - card.width);
                const maxY = Math.max(0, win.height - card.height);
                win.cardX = Math.max(0, Math.min(maxX, p.x - grabX));
                win.cardY = Math.max(0, Math.min(maxY, p.y - grabY));
            }
            // Persist the new position once, on release (not per-move, which
            // would hammer the state file on disk).
            onReleased: {
                UiState.winX = Math.round(win.cardX);
                UiState.winY = Math.round(win.cardY);
            }
        }

        // Resize grip (bottom-right). No permanent indicator — just an invisible
        // corner hot-zone (with a faint hover hint) that resizes the card
        // in-surface via the same static-frame mapToItem(null) trick as the move
        // drag; persists on release. Disabled with dragging.
        Item {
            id: grip
            visible: Config.behavior.draggable
            width: 24
            height: 24
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            // Faint hint that only appears on hover, so there's no always-on
            // indicator cluttering the corner. Inset a little from the very
            // corner so it doesn't fight the card's rounded edge.
            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: 5
                color: "#ffffff"
                opacity: gripArea.containsMouse ? 0.14 : 0.0
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                id: gripArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.SizeFDiagCursor
                property real startW
                property real startH
                property real startSX
                property real startSY
                onPressed: function(e) {
                    const p = mapToItem(null, e.x, e.y);
                    startW = win.cardW; startH = win.cardH;
                    startSX = p.x; startSY = p.y;
                }
                onPositionChanged: function(e) {
                    // hoverEnabled makes this fire on hover too — only resize
                    // while actually dragging, or the card jumps to the cursor.
                    if (!pressed) return;
                    const p = mapToItem(null, e.x, e.y);
                    const maxW = win.width - win.cardX;
                    const maxH = win.height - win.cardY;
                    win.cardW = Math.max(win.minCardW, Math.min(maxW, startW + (p.x - startSX)));
                    win.cardH = Math.max(win.minCardH, Math.min(maxH, startH + (p.y - startSY)));
                }
                onReleased: {
                    UiState.winW = Math.round(win.cardW);
                    UiState.winH = Math.round(win.cardH);
                }
            }
        }
    }
}
