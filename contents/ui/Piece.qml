import QtQuick
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects

import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin

Item {
  id: piece
  property double rOut: 150
  property double rIn: 40
  // Stable bounding radius so FBO layers never reallocate during animations
  property double boxRadius: 300
  property double popScale: 1.0
  Behavior on popScale {
    NumberAnimation { duration: 250; easing.type: Easing.InOutQuad; }
  }
  property double angle: 150
  property double offset: 5
  property double rotation: 0
  property double layoutWeight: 1.0
  property alias icon: icon
  property alias iconColors: pieceIconColors
  property string caption: ""
  property string tabTitle: ""
  property string appKey: ""
  property bool minimized: false
  property bool isSelected: false
  property color resolvedColor: Kirigami.Theme.highlightColor
  property color outlineColor: Kirigami.Theme.highlightColor
  property color bgFillColor: "transparent"
  property var windowId

  // shrink icons on narrow slices (≥45° = full size, tapering to 0.45×)
  readonly property double iconScale: Math.max(0.45, 1.0-(angle<45 ? (45-angle)/90 : 0))

  // half-angle in radians (used frequently in arc calculations)
  readonly property double angle2: angle*Math.PI/360.0
  // chord length at outer radius
  readonly property double chord1: 2.0*rOut*Math.sin(angle2)

  // Stable GPU texture dimensions (avoids per-frame FBO reallocation while animating)
  readonly property double effBoxR: Math.max(boxRadius, rOut)
  width: Math.ceil(2.0 * effBoxR + 12)
  height: Math.ceil(effBoxR + 6)

  // Precomputed GPU arc parameters in degrees
  readonly property bool hasArc: angle > 0.05
  readonly property double a1Deg: hasArc ? (calcCenterAngle(rOut) * 180.0 / Math.PI) : 0
  readonly property double a2Deg: hasArc ? (calcCenterAngle(Math.max(0, rIn - 1)) * 180.0 / Math.PI) : 0
  readonly property double rOutRing: Math.max(1, rOut - 1.5)
  readonly property double rInRing: Math.min(rOutRing - 1, rIn + 1.0)
  readonly property double a1RingDeg: hasArc ? (calcCenterAngle(rOutRing) * 180.0 / Math.PI) : 0
  readonly property double a2RingDeg: hasArc ? (calcCenterAngle(rInRing) * 180.0 / Math.PI) : 0

  Kirigami.ImageColors {
    id: pieceIconColors
    source: icon.source
    fallbackDominant: Kirigami.Theme.highlightColor
    fallbackHighlight: Kirigami.Theme.highlightColor
    fallbackAverage: Kirigami.Theme.highlightColor
    Component.onCompleted: if (source) { Qt.callLater(update); }
  }

  Connections {
    target: icon
    function onSourceChanged() {
      if (icon.source) { Qt.callLater(pieceIconColors.update); }
    }
  }

  function calcCenterAngle(r) {
    if (r <= 0) { return 0; }
    let a = Math.PI/2.0 - angle2;
    let adj = offset * Math.sin(a);
    let opp = offset * Math.cos(a);
    let radSq = Math.max(0, r*r - opp*opp);
    let leg = Math.max(0, Math.sqrt(radSq) - adj);
    let chord = 2.0 * leg * Math.sin(angle2);
    let ratio = Math.max(-1.0, Math.min(1.0, chord / (2.0 * r)));
    return 2.0 * Math.asin(ratio);
  }

  transform: Rotation {
    origin {
      x: width/2
      y: height
    }
    angle: piece.rotation
  }

  // GPU-rendered annular sector mask (zero CPU Canvas repaints)
  Shape {
    id: mask
    anchors.fill: parent
    visible: false
    layer.enabled: true
    layer.smooth: true
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: 0
      strokeColor: "transparent"
      fillColor: "black"
      PathAngleArc {
        centerX: piece.width / 2
        centerY: piece.height
        radiusX: piece.hasArc ? piece.rOut : 0
        radiusY: piece.hasArc ? piece.rOut : 0
        startAngle: -90.0 - piece.a1Deg / 2.0
        sweepAngle: piece.a1Deg
        moveToStart: true
      }
      PathAngleArc {
        centerX: piece.width / 2
        centerY: piece.height
        radiusX: piece.hasArc ? Math.max(0, piece.rIn - 1) : 0
        radiusY: piece.hasArc ? Math.max(0, piece.rIn - 1) : 0
        startAngle: -90.0 + piece.a2Deg / 2.0
        sweepAngle: -piece.a2Deg
        moveToStart: false
      }
      PathLine {
        x: piece.width / 2 + (piece.hasArc ? piece.rOut * Math.cos((-90.0 - piece.a1Deg / 2.0) * Math.PI / 180.0) : 0)
        y: piece.height + (piece.hasArc ? piece.rOut * Math.sin((-90.0 - piece.a1Deg / 2.0) * Math.PI / 180.0) : 0)
      }
    }
  }

  Item {
    id: maskedContent
    anchors.fill: parent

    layer.enabled: true
    layer.smooth: true
    layer.effect: OpacityMask {
      maskSource: mask
    }

    // Match the wheel background behind the thumbnail so hovered/expanded slices never bleed transparency
    Rectangle {
      anchors.fill: parent
      color: piece.bgFillColor
    }

    Item {
      id: contentWrapper
      // Always show live thumbnails (including minimized windows when KWin provides them)
      visible: true
      opacity: 1.0
      y: piece.height - piece.rOut - 20
      anchors.horizontalCenter: parent.horizontalCenter
      readonly property double h: rOut - rIn + 40
      readonly property double w: Math.max(1, chord1 + 2 * Math.max(offset, 3))
      readonly property bool hasThumbnail: thumb.implicitWidth > 0 && thumb.implicitHeight > 0
      // guard against zero-division before thumbnail has a size
      readonly property double k: hasThumbnail
          ? Math.max(h / thumb.implicitHeight, w / thumb.implicitWidth) : 1.0
      width: hasThumbnail ? thumb.implicitWidth * k : w
      height: hasThumbnail ? thumb.implicitHeight * k : h

      KWin.WindowThumbnail {
        id: thumb
        anchors.fill: parent
        wId: windowId
        transform: [
          Rotation {
            angle: -piece.rotation
            origin.x: thumb.width / 2
            origin.y: thumb.height / 2
          }
        ]
      }
    }
  }

  Kirigami.Icon {
    id: icon
    width: Kirigami.Units.iconSizes.large * 2 * piece.iconScale
    height: Kirigami.Units.iconSizes.large * 2 * piece.iconScale
    anchors.horizontalCenter: parent.horizontalCenter
    // centered on the ring (midway between rIn and rOut), not at the pie center
    y: piece.height - (piece.rIn + piece.rOut) / 2 - height / 2
    opacity: Math.min(1.0, piece.layoutWeight * 2.5)
    scale: Math.min(1.0, 0.35 + piece.layoutWeight * 0.65)
    smooth: true
    antialiasing: true
    transform: Rotation {
      origin {
        x: icon.width / 2
        y: icon.height / 2
      }
      angle: -piece.rotation
    }
  }

  // GPU-rendered accent ring drawn OUTSIDE maskedContent so OpacityMask doesn't clip it
  Shape {
    id: accentRing
    anchors.fill: parent
    visible: piece.isSelected && piece.hasArc
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: 3
      strokeColor: piece.outlineColor
      fillColor: "transparent"
      joinStyle: ShapePath.MiterJoin
      PathAngleArc {
        centerX: piece.width / 2
        centerY: piece.height
        radiusX: piece.rOutRing
        radiusY: piece.rOutRing
        startAngle: -90.0 - piece.a1RingDeg / 2.0
        sweepAngle: piece.a1RingDeg
        moveToStart: true
      }
      PathAngleArc {
        centerX: piece.width / 2
        centerY: piece.height
        radiusX: piece.rInRing
        radiusY: piece.rInRing
        startAngle: -90.0 + piece.a2RingDeg / 2.0
        sweepAngle: -piece.a2RingDeg
        moveToStart: false
      }
      PathLine {
        x: piece.width / 2 + piece.rOutRing * Math.cos((-90.0 - piece.a1RingDeg / 2.0) * Math.PI / 180.0)
        y: piece.height + piece.rOutRing * Math.sin((-90.0 - piece.a1RingDeg / 2.0) * Math.PI / 180.0)
      }
    }
  }
}
