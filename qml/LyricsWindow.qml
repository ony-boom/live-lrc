// LyricsWindow — the floating, draggable lyrics widget.
//
// Implemented as a FULL-SCREEN, transparent layer-shell overlay (PanelWindow +
// WlrLayershell) whose only visible content is a movable rounded "card". This
// design is deliberate:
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
// Wires Quickshell's native MPRIS service to the Python fetcher and the
// auto-scrolling view: picks an active player, refetches on song change,
// drives playback-position sync, and renders the right fallback state.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import "LrcParser.js" as LrcParser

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

    // Only the card receives clicks; everything else passes through to windows
    // below. Use EXPLICIT geometry (not `item: card`) so the clickable region is
    // guaranteed to be the full card rect — `item:` was leaving part of the card
    // (its right side, where the controls live) outside the input region. No
    // radius here: a rounded mask would clip clicks at the corners; visual
    // rounding stays on the card Rectangle.
    mask: Region {
        x: card.x
        y: card.y
        width: card.width
        height: card.height
    }

    // All live UI state below is LOCAL and writable, with plain Config/literal
    // defaults — NOT bound to State.*. State loads from disk asynchronously and
    // bindings onto the singleton's JsonAdapter don't re-evaluate when that load
    // lands, so a binding here would (a) never pick up the persisted value and
    // (b) leave a half-initialized value for the first click. Instead we seed
    // from State once it has loaded (seedFromState, wired below) and assign
    // directly on user action; State is written separately for persistence.
    property real cardX: Config.window.x
    property real cardY: Config.window.y
    property real cardW: Config.window.width
    property real cardH: Config.window.height

    // Minimum card size when resizing.
    readonly property int minCardW: 240
    readonly property int minCardH: 160

    // ---- Live zoom + alignment ----------------------------------------
    property real zoom: 1.0
    property string alignName: Config.theme.textAlign

    // Apply persisted overrides from State (call once State has loaded). Each
    // value only overrides when actually set (sentinel guards), so first-run
    // defaults survive.
    function seedFromState() {
        if (State.winX >= 0) win.cardX = State.winX;
        if (State.winY >= 0) win.cardY = State.winY;
        if (State.winW > 0) win.cardW = State.winW;
        if (State.winH > 0) win.cardH = State.winH;
        if (State.zoom > 0) win.zoom = State.zoom;
        if (State.align !== "") win.alignName = State.align;
    }

    readonly property int hAlign:
        alignName === "left" ? Text.AlignLeft
        : alignName === "right" ? Text.AlignRight
        : Text.AlignHCenter
    readonly property int lyricFontSize: Math.round(Config.theme.fontSize * zoom)
    readonly property int titleFontSize: Math.round(Config.theme.titleFontSize * zoom)

    function setZoom(z) {
        const clamped = Math.max(0.5, Math.min(3.0, z));
        win.zoom = clamped;     // local + reactive -> updates the UI now
        State.zoom = clamped;   // persist for next launch
    }
    function cycleAlign() {
        const order = ["left", "center", "right"];
        const next = order[(order.indexOf(win.alignName) + 1) % order.length];
        win.alignName = next;   // local + reactive
        State.align = next;     // persist
    }

    // ---- Active MPRIS player selection ---------------------------------
    property var player: null

    function pickPlayer() {
        const players = Mpris.players ? Mpris.players.values : [];
        if (!players || players.length === 0) return null;
        for (let i = 0; i < players.length; i++) {
            if (players[i].playbackState === MprisPlaybackState.Playing)
                return players[i];
        }
        return players[0];
    }

    Component.onCompleted: {
        player = pickPlayer();
        // Ensure the State directory exists so writeAdapter() can persist.
        // (State is a Singleton and can't run a Process reliably itself.)
        ensureStateDir.exec({
            command: ["mkdir", "-p", State.dir],
            clearEnvironment: false
        });
        // If State's file already loaded (fast/sync), apply it now; the
        // Connections below covers the async case.
        seedFromState();
    }

    // One-shot mkdir for the State directory (see Component.onCompleted).
    Process { id: ensureStateDir }
    Connections {
        target: Mpris.players
        function onValuesChanged() { win.player = win.pickPlayer(); }
    }
    // Re-seed when State finishes loading its file from disk (async).
    Connections {
        target: State
        function onLoadedFromDisk() { win.seedFromState(); }
    }

    // ---- Track state (reactive views of the player) --------------------
    readonly property string trackTitle: player ? player.trackTitle : ""
    readonly property string trackArtist: player ? player.trackArtist : ""
    readonly property string trackAlbum: player ? player.trackAlbum : ""
    readonly property real trackLength: player ? player.length : 0
    readonly property bool playing: player
        && player.playbackState === MprisPlaybackState.Playing
    readonly property real positionMs: player ? player.position * 1000 : 0

    // ---- Lyrics state ---------------------------------------------------
    property var lines: []                 // parsed [{timeMs,text}] when synced
    property var payload: fetcher.result   // latest backend result
    // True from song-change until the new fetch resolves. While loading we must
    // NOT treat the still-stale payload as valid, or we'd show an empty lyric
    // area instead of a loading state.
    readonly property bool loading: fetcher.loading || refetchTimer.running
    readonly property bool isSynced:
        !loading && payload && payload.found && payload.synced
    readonly property bool isPlain:
        !loading && payload && payload.found && !payload.synced
    readonly property int activeIndex:
        isSynced ? LrcParser.activeIndex(lines, positionMs) : -1

    // ---- Fetch on song change (debounced) ------------------------------
    // title and artist can change in separate ticks; debounce so we issue one
    // fetch per actual song change and reset scroll/lyrics immediately.
    onTrackTitleChanged: refetchTimer.restart()
    onTrackArtistChanged: refetchTimer.restart()

    Timer {
        id: refetchTimer
        interval: 250
        repeat: false
        onTriggered: {
            win.lines = [];
            if (win.trackTitle) {
                fetcher.fetch(win.trackTitle, win.trackArtist,
                              win.trackAlbum, win.trackLength);
            }
        }
    }

    Fetcher {
        id: fetcher
        // Backend source toggles come from config.
        useCache: Config.sources.cache
        enableMusixmatch: Config.sources.musixmatch
        onResolved: function(p) {
            // Ignore stale results for a track we've already moved past.
            if (!p || p.title !== win.trackTitle) return;
            win.lines = (p.found && p.synced) ? LrcParser.parse(p.lrc) : [];
        }
    }

    // MPRIS position doesn't self-update; nudge it so positionMs (and the
    // active line) refresh smoothly while playing. (Per Quickshell docs.)
    Timer {
        running: win.playing
        interval: Config.behavior.positionPollMs
        repeat: true
        onTriggered: if (win.player) win.player.positionChanged()
    }

    // Control button. The hit area (this Item) is larger than the visible pill
    // for an easy click target (Fitts); the pill scales down on press for
    // tactile feedback. `action` is called directly on click.
    component CtlButton: Item {
        id: btn
        property string label
        property var action
        implicitWidth: 38     // hit area ≥ visible pill (Fitts)
        implicitHeight: 34

        Rectangle {
            id: pill
            anchors.centerIn: parent
            width: 34
            height: 30
            // Concentric with the toolbar's radius (toolbar 12 − ~4 inset).
            radius: 8
            color: ma.pressed ? "#59ffffff"
                   : ma.containsMouse ? "#3dffffff" : "#1fffffff"
            scale: ma.pressed ? 0.92 : 1.0
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            Text {
                anchors.centerIn: parent
                text: btn.label
                color: Config.theme.titleColor
                font.family: Config.theme.fontFamily
                font.pixelSize: 14
                // Slight tracking so the short glyphs (A−, L) read cleanly.
                font.letterSpacing: 0.5
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent     // expanded hit area
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: if (btn.action) btn.action()
        }
    }

    // ---- UI -------------------------------------------------------------
    // The visible surface: a rounded translucent card, freely positioned inside
    // the (static, full-screen) window via x/y.
    Rectangle {
        id: card
        x: win.cardX
        y: win.cardY
        width: win.cardW
        height: win.cardH
        radius: Config.theme.cornerRadius
        color: Config.theme.background
        clip: true
        // Subtle alpha-white hairline so the card edge reads against any
        // wallpaper without a hard line.
        border.width: 1
        border.color: "#1fffffff"

        // Gentle entrance (ease-out, <300ms): fade + slight scale-up on load.
        property bool shown: false
        Component.onCompleted: shown = true
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.975
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

        Column {
            anchors.fill: parent

            // Drag handle + now-playing header.
            Item {
                id: header
                width: parent.width
                height: 56

                MouseArea {
                    id: dragArea
                    // Controls now live in a separate bottom toolbar, so the
                    // whole header is a drag handle again.
                    anchors.fill: parent
                    enabled: Config.behavior.draggable
                    cursorShape: Qt.OpenHandCursor
                    // Glitch-free drag: work in the STATIC window frame via
                    // mapToItem(null, ...). The pointer's scene position is
                    // invariant to where the card is, so moving the card can't
                    // feed back into the next event (unlike a moving surface).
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
                    // Persist the new position once, on release (not per-move,
                    // which would hammer the state file on disk).
                    onReleased: {
                        State.winX = Math.round(win.cardX);
                        State.winY = Math.round(win.cardY);
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 2
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: win.trackTitle || "—"
                        color: Config.theme.titleColor
                        font.family: Config.theme.fontFamily
                        font.pixelSize: win.titleFontSize
                        font.bold: true
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: win.trackArtist
                        color: Config.theme.artistColor
                        font.family: Config.theme.fontFamily
                        font.pixelSize: Math.round(win.titleFontSize * 0.75)
                    }
                }
            }

            // Body: swaps between synced view, plain text, and status messages.
            Item {
                width: parent.width
                height: parent.height - header.height

                // 1) Synced lyrics — auto-scrolling karaoke view.
                Lyrics {
                    anchors.fill: parent
                    visible: win.isSynced
                    lines: win.lines
                    activeIndex: win.activeIndex

                    baseFontSize: win.lyricFontSize     // zoom-scaled
                    hAlign: win.hAlign
                    fontFamily: Config.theme.fontFamily
                    currentScale: Config.theme.currentScale
                    scrollDurationMs: Config.behavior.scrollDurationMs
                    showInterludes: Config.behavior.showInterludes
                    currentColor: Config.theme.currentColor
                    upcomingColor: Config.theme.upcomingColor
                    pastColor: Config.theme.pastColor
                }

                // 2) Plain (unsynced) lyrics — static, scrollable.
                Flickable {
                    anchors.fill: parent
                    visible: win.isPlain
                    contentHeight: plainText.implicitHeight + 32
                    clip: true
                    Text {
                        id: plainText
                        width: parent.width - 48
                        x: 24; y: 16
                        wrapMode: Text.WordWrap
                        horizontalAlignment: win.hAlign
                        color: Config.theme.upcomingColor
                        font.family: Config.theme.fontFamily
                        font.pixelSize: win.lyricFontSize
                        text: win.isPlain ? win.payload.plain : ""
                    }
                }

                // Ctrl+scroll to zoom. WheelHandler only activates with Ctrl
                // held (acceptedModifiers), so plain scrolling still reaches the
                // lyric list. A no-button MouseArea does NOT receive wheel
                // events reliably — this does.
                WheelHandler {
                    acceptedModifiers: Qt.ControlModifier
                    onWheel: function(event) {
                        win.setZoom(win.zoom + (event.angleDelta.y > 0 ? 0.1 : -0.1));
                    }
                }

                // 3) Status messages (loading / nothing playing / not found).
                Text {
                    id: statusText
                    anchors.centerIn: parent
                    width: parent.width - 40
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: Config.theme.statusColor
                    font.family: Config.theme.fontFamily
                    font.pixelSize: 15
                    visible: !win.isSynced && !win.isPlain

                    readonly property bool searching: win.player && win.loading
                    text: {
                        if (!win.player) return "No music playing";
                        if (searching) return "Searching for lyrics…";
                        if (win.payload && !win.payload.found) return "No lyrics found";
                        return "…";
                    }

                    // Gentle pulse while searching → signals "working" without a
                    // spinner. Opacity is clean (1.0) in every other state.
                    property real pulse: 1.0
                    opacity: searching ? pulse : 1.0
                    SequentialAnimation on pulse {
                        running: statusText.searching
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.45; duration: 650; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.45; to: 1.0; duration: 650; easing.type: Easing.InOutSine }
                    }
                }
            }
        }

        // Floating control toolbar — bottom-center, away from the top edge and
        // corners (where panels/mask edges can interfere). Direct sibling of the
        // card so it sits above the lyric body. Fades up a touch on hover so it
        // recedes while reading but stays discoverable.
        Rectangle {
            id: toolbar
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            width: toolbarRow.implicitWidth + 12
            height: toolbarRow.implicitHeight + 8
            radius: 12
            // Neutral dark tint (not pure black) with a hairline edge.
            color: "#cc191920"
            border.width: 1
            border.color: "#1fffffff"
            opacity: toolbarHover.hovered ? 1.0 : 0.78
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            HoverHandler { id: toolbarHover }

            Row {
                id: toolbarRow
                anchors.centerIn: parent
                spacing: 4

                CtlButton {
                    label: win.alignName === "left" ? "L"
                           : win.alignName === "right" ? "R" : "C"
                    action: () => win.cycleAlign()
                }
                CtlButton { label: "A−"; action: () => win.setZoom(win.zoom - 0.1) }
                CtlButton { label: "A+"; action: () => win.setZoom(win.zoom + 0.1) }
            }
        }

        // Resize grip (bottom-right). No permanent indicator — just an
        // invisible corner hot-zone (with a faint hover hint) that resizes the
        // card in-surface via the same static-frame mapToItem(null) trick as
        // the move drag; persists on release. Disabled with dragging.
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
                    State.winW = Math.round(win.cardW);
                    State.winH = Math.round(win.cardH);
                }
            }
        }
    }
}
