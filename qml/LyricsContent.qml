// LyricsContent — the lyrics widget itself, independent of how it's windowed.
//
// This is the rounded "card": now-playing header, the auto-scrolling synced
// view (with plain/loading/empty fallbacks), and the live zoom/alignment
// toolbar. It also owns ALL the logic — MPRIS player selection, per-song
// refetch, playback-position sync, and the zoom/alignment state (persisted via
// UiState).
//
// It is window-agnostic on purpose: it fills its parent and knows nothing about
// whether it lives inside a layer-shell overlay (LyricsWindow) or a normal
// toplevel window (LyricsToplevel). Anything window-specific — moving, resizing,
// the clickthrough mask, geometry persistence — stays in those wrappers. That
// split is what lets the same widget render in either window mode.
import QtQuick
import Quickshell.Io
import Quickshell.Services.Mpris
import "LrcParser.js" as LrcParser

Rectangle {
    id: content

    // Visual card surface. `cornerRadius` is settable so the normal-window mode
    // (which sits in a square WM frame) can square the corners off.
    property int cornerRadius: Config.theme.cornerRadius
    radius: cornerRadius
    color: Config.theme.background
    clip: true
    // Optional hairline edge (off by default). The alpha-white tint adapts to
    // any wallpaper; toggle via Config.theme.cardBorder.
    border.width: Config.theme.cardBorder ? 1 : 0
    border.color: "#1fffffff"

    // Exposed for the window wrappers: the overlay lays its drag handle over the
    // header region, and the normal window uses the track for its title bar.
    readonly property alias headerHeight: header.height

    // Minimum usable size, enforced by both window wrappers (resize grip clamp /
    // FloatingWindow.minimumSize). Sized so the header, a few lyric lines and
    // the toolbar all stay legible — below this the widget stops being useful.
    readonly property int minWidth: 360
    readonly property int minHeight: 240

    // Tracks the pointer being anywhere over the card, so the control toolbar
    // can stay hidden until the user hovers the widget.
    HoverHandler { id: cardHover }

    // Gentle entrance (ease-out, <300ms): fade + slight scale-up on load.
    property bool shown: false
    Component.onCompleted: {
        // Trigger the entrance FIRST — nothing below may throw and leave the
        // card stuck at opacity 0 (this exact bug: a later assignment aborted
        // the handler and the card never became visible).
        shown = true;
        player = pickPlayer();
        // Ensure the UiState directory exists so writeAdapter() can persist.
        // (UiState is a Singleton and can't run a Process reliably itself.)
        ensureStateDir.exec({
            command: ["mkdir", "-p", UiState.dir],
            clearEnvironment: false
        });
        // If UiState's file already loaded (fast/sync), apply it now; the
        // Connections below covers the async case.
        seedFromUiState();
    }
    opacity: shown ? 1.0 : 0.0
    scale: shown ? 1.0 : 0.975
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    // ---- Live UI overrides (zoom / alignment / toolbar) ----------------
    // LOCAL writable props seeded from UiState (not bound to it): bindings onto a
    // singleton JsonAdapter don't re-evaluate on its async load/write, so we
    // seed once and assign directly on user action, persisting separately.
    property real zoom: 1.0
    property string alignName: Config.theme.textAlign
    // Toolbar position (-1/-1 = default bottom-center) and orientation.
    property real toolbarX: -1
    property real toolbarY: -1
    property string toolbarOrient: "horizontal"

    function seedFromUiState() {
        // Guard against undefined (the UiState file may not have loaded yet):
        // assigning undefined to these typed props throws and would abort the
        // caller. Truthy checks cover both the "" sentinel and undefined.
        if (UiState.zoom > 0) content.zoom = UiState.zoom;
        if (UiState.align) content.alignName = UiState.align;
        if (UiState.tbX >= 0) content.toolbarX = UiState.tbX;
        if (UiState.tbY >= 0) content.toolbarY = UiState.tbY;
        if (UiState.tbOrient) content.toolbarOrient = UiState.tbOrient;
    }

    readonly property int hAlign:
        alignName === "left" ? Text.AlignLeft
        : alignName === "right" ? Text.AlignRight
        : Text.AlignHCenter
    readonly property int lyricFontSize: Math.round(Config.theme.fontSize * zoom)
    readonly property int titleFontSize: Math.round(Config.theme.titleFontSize * zoom)

    function setZoom(z) {
        const clamped = Math.max(0.5, Math.min(3.0, z));
        content.zoom = clamped;   // local + reactive -> updates the UI now
        UiState.zoom = clamped;   // persist for next launch
    }
    function cycleAlign() {
        const order = ["left", "center", "right"];
        const next = order[(order.indexOf(content.alignName) + 1) % order.length];
        content.alignName = next; // local + reactive
        UiState.align = next;     // persist
    }
    // Move the toolbar to (x,y) in card coords, clamped inside the card; persist.
    function setToolbarPos(x, y) {
        content.toolbarX = Math.max(0, Math.min(content.width - toolbar.width, x));
        content.toolbarY = Math.max(0, Math.min(content.height - toolbar.height, y));
        UiState.tbX = Math.round(content.toolbarX);
        UiState.tbY = Math.round(content.toolbarY);
    }
    function toggleToolbarOrient() {
        const next = content.toolbarOrient === "vertical" ? "horizontal" : "vertical";
        content.toolbarOrient = next;
        UiState.tbOrient = next;
    }

    // One-shot mkdir for the UiState directory (see Component.onCompleted).
    Process { id: ensureStateDir }
    // Re-seed live overrides when UiState finishes loading from disk (async).
    Connections {
        target: UiState
        function onLoadedFromDisk() { content.seedFromUiState(); }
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

    Connections {
        target: Mpris.players
        function onValuesChanged() { content.player = content.pickPlayer(); }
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
            content.lines = [];
            if (content.trackTitle) {
                fetcher.fetch(content.trackTitle, content.trackArtist,
                              content.trackAlbum, content.trackLength);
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
            if (!p || p.title !== content.trackTitle) return;
            content.lines = (p.found && p.synced) ? LrcParser.parse(p.lrc) : [];
        }
    }

    // Manual re-fetch (the "Retry" button in the not-found state). Forces a
    // fresh fetch past the cache, so a cached "not found" can be retried.
    function retry() {
        if (!content.trackTitle) return;
        content.lines = [];
        fetcher.fetch(content.trackTitle, content.trackArtist,
                      content.trackAlbum, content.trackLength, true);
    }

    // MPRIS position doesn't self-update; nudge it so positionMs (and the
    // active line) refresh smoothly while playing. (Per Quickshell docs.)
    Timer {
        running: content.playing
        interval: Config.behavior.positionPollMs
        repeat: true
        onTriggered: if (content.player) content.player.positionChanged()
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
    Column {
        anchors.fill: parent

        // Now-playing header. (The drag handle, when present, is layered over
        // this region by the overlay window — not here, so the normal-window
        // mode leaves moving to the compositor.)
        Item {
            id: header
            width: parent.width
            // Taller than the title/artist text so there's generous breathing
            // room above and below it (was cramped at 56).
            height: 76

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                // Match the lyrics container's side padding (Lyrics.sidePadding,
                // 24px) so the title/artist line up with the lyric lines.
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 2
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: content.trackTitle || "—"
                    color: Config.theme.titleColor
                    font.family: Config.theme.fontFamily
                    font.pixelSize: content.titleFontSize
                    font.bold: true
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: content.trackArtist
                    color: Config.theme.artistColor
                    font.family: Config.theme.fontFamily
                    font.pixelSize: Math.round(content.titleFontSize * 0.75)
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
                visible: content.isSynced
                lines: content.lines
                activeIndex: content.activeIndex

                baseFontSize: content.lyricFontSize     // zoom-scaled
                hAlign: content.hAlign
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
                visible: content.isPlain
                contentHeight: plainText.implicitHeight + 32
                clip: true
                Text {
                    id: plainText
                    width: parent.width - 48
                    x: 24; y: 16
                    wrapMode: Text.WordWrap
                    horizontalAlignment: content.hAlign
                    color: Config.theme.upcomingColor
                    font.family: Config.theme.fontFamily
                    font.pixelSize: content.lyricFontSize
                    text: content.isPlain ? content.payload.plain : ""
                }
            }

            // Ctrl+scroll to zoom. WheelHandler only activates with Ctrl held
            // (acceptedModifiers), so plain scrolling still reaches the lyric
            // list. A no-button MouseArea does NOT receive wheel events
            // reliably — this does.
            WheelHandler {
                acceptedModifiers: Qt.ControlModifier
                onWheel: function(event) {
                    content.setZoom(content.zoom + (event.angleDelta.y > 0 ? 0.1 : -0.1));
                }
            }

            // 3) Status messages (loading / nothing playing / not found), with
            // a manual Retry offered once a search finished empty.
            Column {
                anchors.centerIn: parent
                width: parent.width - 48   // 24px sides, matching the lyrics
                spacing: 16
                visible: !content.isSynced && !content.isPlain

                // A completed search that turned up nothing — where Retry helps.
                readonly property bool notFound:
                    content.player && !content.loading
                    && content.payload && !content.payload.found

                Text {
                    id: statusText
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: Config.theme.statusColor
                    font.family: Config.theme.fontFamily
                    font.pixelSize: 15

                    readonly property bool searching: content.player && content.loading
                    text: {
                        if (!content.player) return "No music playing";
                        if (searching) return "Searching for lyrics…";
                        if (content.payload && !content.payload.found) return "No lyrics found";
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

                // Retry pill — forces a fresh fetch past the cache. Hit area
                // (this Item) is larger than the visible pill (Fitts); the pill
                // scales on press for tactile feedback (same language as the
                // toolbar buttons).
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: parent.notFound
                    implicitWidth: retryPill.width + 8
                    implicitHeight: retryPill.height + 8

                    Rectangle {
                        id: retryPill
                        anchors.centerIn: parent
                        width: retryRow.implicitWidth + 24
                        height: 32
                        radius: 8
                        color: retryMa.pressed ? "#59ffffff"
                               : retryMa.containsMouse ? "#3dffffff" : "#1fffffff"
                        scale: retryMa.pressed ? 0.92 : 1.0
                        border.width: 1
                        border.color: "#1fffffff"
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        Row {
                            id: retryRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "↻"
                                color: Config.theme.titleColor
                                font.family: Config.theme.fontFamily
                                font.pixelSize: 15
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Retry"
                                color: Config.theme.titleColor
                                font.family: Config.theme.fontFamily
                                font.pixelSize: 13
                                font.letterSpacing: 0.5
                            }
                        }
                    }

                    MouseArea {
                        id: retryMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: content.retry()
                    }
                }
            }
        }
    }

    // Floating control toolbar — draggable (grip) and switchable between a
    // horizontal row and a vertical column. Defaults to bottom-center; position
    // and orientation persist via UiState. Fades up a touch on hover so it
    // recedes while reading but stays discoverable.
    Rectangle {
        id: toolbar
        readonly property bool vertical: content.toolbarOrient === "vertical"

        width: toolbarGrid.implicitWidth + 12
        height: toolbarGrid.implicitHeight + 8
        // Default bottom-center until dragged; once positioned, clamp inside the
        // card so a resize/orientation change never strands it off-edge.
        x: content.toolbarX < 0 ? (content.width - width) / 2
           : Math.max(0, Math.min(content.width - width, content.toolbarX))
        y: content.toolbarY < 0 ? (content.height - height - 12)
           : Math.max(0, Math.min(content.height - height, content.toolbarY))
        radius: 12
        // Neutral dark tint (not pure black) with a hairline edge.
        color: "#cc191920"
        border.width: 1
        border.color: "#1fffffff"
        // Hidden until the pointer is over the card; brightens further while
        // hovering the toolbar itself. Stays out of the way while reading.
        opacity: cardHover.hovered ? (toolbarHover.hovered ? 1.0 : 0.78) : 0.0
        // visible:false when fully faded so it can't take clicks when hidden.
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        // Morph the pill with a spring, not a flat ease — easing can't settle
        // organically, which made the orientation switch feel mechanical. One
        // balanced spring (gentle single overshoot, no ringing) drives the
        // reshape AND the button reflow, so they move as one physical object.
        Behavior on width { SpringAnimation { spring: 4; damping: 0.4; mass: 1; epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4; damping: 0.4; mass: 1; epsilon: 0.5 } }

        HoverHandler { id: toolbarHover }

        Grid {
            id: toolbarGrid
            anchors.centerIn: parent
            spacing: 4
            // One row when horizontal (huge column cap), one column when vertical.
            columns: toolbar.vertical ? 1 : 100
            // Glide the buttons to their new row/column slots — same spring as
            // the container, so the whole pill morphs cohesively.
            move: Transition {
                SpringAnimation { properties: "x,y"; spring: 4; damping: 0.4; mass: 1; epsilon: 0.5 }
            }

            // Drag handle — press and drag to reposition the toolbar in the card.
            // Smaller than the buttons (it's a grip, not a primary action), but
            // its hit area still spans the full height for an easy grab.
            Item {
                id: tbGrip
                implicitWidth: 20
                implicitHeight: 34
                Text {
                    anchors.centerIn: parent
                    text: "⠿"                       // braille-dots drag affordance
                    color: Config.theme.titleColor
                    font.pixelSize: 12
                    opacity: tbGripMa.pressed ? 1.0 : 0.6
                }
                MouseArea {
                    id: tbGripMa
                    anchors.fill: parent
                    cursorShape: Qt.SizeAllCursor
                    // Offset of the grab point from the toolbar origin, in card
                    // coords. Reading the pointer in the static card frame
                    // (mapToItem(content)) keeps the drag from feeding back as
                    // the toolbar moves.
                    property real grabDX
                    property real grabDY
                    onPressed: function(e) {
                        const p = mapToItem(content, e.x, e.y);
                        grabDX = p.x - toolbar.x;
                        grabDY = p.y - toolbar.y;
                    }
                    onPositionChanged: function(e) {
                        if (!pressed) return;
                        const p = mapToItem(content, e.x, e.y);
                        content.setToolbarPos(p.x - grabDX, p.y - grabDY);
                    }
                }
            }

            CtlButton {
                label: content.alignName === "left" ? "L"
                       : content.alignName === "right" ? "R" : "C"
                action: () => content.cycleAlign()
            }
            CtlButton { label: "A−"; action: () => content.setZoom(content.zoom - 0.1) }
            CtlButton { label: "A+"; action: () => content.setZoom(content.zoom + 0.1) }
            // Orientation toggle — glyph shows the current axis.
            CtlButton {
                label: toolbar.vertical ? "⇅" : "⇄"
                action: () => content.toggleToolbarOrient()
            }
        }
    }
}
