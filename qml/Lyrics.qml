// Lyrics — auto-scrolling synced-lyric view with the current line highlighted.
//
// The view centers the active (playback) line itself via scrollToActive(),
// animating contentY from wherever the view currently is — so it glides
// smoothly even after the user has scrolled far away. Manual scrolling pauses
// auto-scroll (userScrolling) and it resumes a few seconds after the user
// stops. Set `lines` to the parsed [{timeMs, text}] array, `activeIndex` to the
// playback line.
//
// Smoothness notes (these matter — see git history):
//   * The "grow the current line" emphasis uses `scale`, NOT font.pixelSize.
//     Animating font size changes implicitHeight -> the delegate resizes ->
//     the whole list reflows mid-scroll and the centering target jumps. scale
//     is a GPU transform with no layout effect, so the scroll stays smooth.
//   * Delegate height is fixed (font never changes), so contentY never shifts
//     under the running scroll animation.
//   * cacheBuffer keeps off-screen delegates alive so scrolling doesn't stutter
//     creating/destroying items.
pragma ComponentBehavior: Bound
import QtQuick

ListView {
    id: view

    property var lines: []
    // Active line index (-1 = intro / before first line). Drive from outside.
    property int activeIndex: -1

    // Theming / behavior knobs (driven from Config by the parent window).
    property int baseFontSize: 18           // current line is scaled, not resized
    property string fontFamily: ""           // "" = system default
    property real currentScale: 1.22
    property int scrollDurationMs: 400
    property bool showInterludes: true
    property color currentColor: "#ffffff"
    property color upcomingColor: "#8cffffff"
    property color pastColor: "#52ffffff"
    // Horizontal text alignment flag (Text.AlignLeft/HCenter/Right).
    property int hAlign: Text.AlignHCenter
    // Side padding for lyric lines (px each side).
    property int sidePadding: 24

    model: lines

    clip: true
    // We position the active line OURSELVES (scrollToActive) rather than using
    // ListView's highlight-range follow: the built-in follow jumps when the
    // view has been manually scrolled far from the current line. Driving
    // contentY through an explicit animation glides smoothly from any position.
    highlightRangeMode: ListView.NoHighlightRange
    highlight: null
    boundsBehavior: Flickable.StopAtBounds
    // Keep ~2 screens of delegates alive above/below so scrolling never has to
    // build a delegate mid-glide (the usual source of stutter).
    cacheBuffer: Math.round(height * 2) + 600
    // Render on integer pixel boundaries to avoid shimmering text while moving.
    pixelAligned: true
    interactive: true
    maximumFlickVelocity: 2500

    // True while the user is reading ahead (manually scrolling); auto-scroll is
    // paused so a line change doesn't yank the view out from under them.
    property bool userScrolling: false

    // Smoothly center the active (playback) line. Measures the target contentY
    // via positionViewAtIndex, then animates from the CURRENT position — so it
    // glides gracefully even after the user has scrolled far away.
    function scrollToActive() {
        if (activeIndex < 0 || count === 0 || height <= 0) return;
        const from = contentY;
        positionViewAtIndex(activeIndex, ListView.Center);
        const to = contentY;
        contentY = from;                 // restore (the measure is invisible)
        scrollAnim.stop();
        if (Math.abs(to - from) < 1) return;
        scrollAnim.from = from;
        scrollAnim.to = to;
        scrollAnim.start();
    }

    NumberAnimation {
        id: scrollAnim
        target: view
        property: "contentY"
        duration: view.scrollDurationMs
        easing.type: Easing.InOutCubic
    }

    // Follow playback (unless the user is mid-read-ahead).
    onActiveIndexChanged: if (!userScrolling) scrollToActive()
    Component.onCompleted: scrollToActive()
    // New song / re-parse: jump-follow once content settles.
    onCountChanged: if (!userScrolling) Qt.callLater(scrollToActive)

    // Pause auto-scroll on user interaction; resume a few seconds after they
    // stop, gliding back to the current line.
    onMovementStarted: { userScrolling = true; scrollAnim.stop(); resumeTimer.stop(); }
    onMovementEnded: resumeTimer.restart()
    Timer {
        id: resumeTimer
        interval: 3500
        onTriggered: { view.userScrolling = false; view.scrollToActive(); }
    }

    delegate: Item {
        id: row
        required property int index
        required property var modelData

        width: view.width
        // Stable height: the font size never animates, so this never changes
        // out from under an in-flight scroll.
        height: label.implicitHeight + 18

        // Emphasis follows the PLAYBACK line (activeIndex), never the scroll
        // position — so reading ahead doesn't move the highlight.
        readonly property bool isCurrent: index === view.activeIndex
        readonly property bool isPast: index < view.activeIndex

        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            // Pin to the aligned edge so scaling grows INWARD from that edge and
            // the line never slides off-screen. Unused anchors are cleared.
            anchors.left: view.hAlign === Text.AlignLeft ? parent.left : undefined
            anchors.right: view.hAlign === Text.AlignRight ? parent.right : undefined
            anchors.horizontalCenter: view.hAlign === Text.AlignHCenter
                                      ? parent.horizontalCenter : undefined
            anchors.leftMargin: view.sidePadding
            anchors.rightMargin: view.sidePadding

            // Reserve room for the current-line magnification: wrap at a width
            // that, once multiplied by currentScale, still fits inside the side
            // padding. Constant across all lines, so no re-wrap (and no scroll
            // reflow) when a line becomes current.
            width: (parent.width - 2 * view.sidePadding) / Math.max(1, view.currentScale)
            horizontalAlignment: view.hAlign
            wrapMode: Text.WordWrap

            // Blank timed lines become an interlude glyph, unless disabled.
            text: row.modelData.text.length ? row.modelData.text
                  : (view.showInterludes ? "♪" : "")
            font.pixelSize: view.baseFontSize  // fixed — never animated
            font.family: view.fontFamily       // "" -> system default

            // Emphasis comes from transform + color, never from layout. Scale
            // from the aligned edge so that edge stays put.
            transformOrigin: view.hAlign === Text.AlignLeft ? Item.Left
                             : view.hAlign === Text.AlignRight ? Item.Right
                             : Item.Center
            scale: row.isCurrent ? view.currentScale : 1.0
            color: row.isCurrent ? view.currentColor
                   : (row.isPast ? view.pastColor : view.upcomingColor)

            Behavior on scale {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Behavior on color {
                ColorAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
        }
    }
}
