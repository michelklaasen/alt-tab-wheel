import QtQuick
import Qt5Compat.GraphicalEffects
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin

KWin.TabBoxSwitcher {
  id: tabBox
  property bool syncingIndex: false
  property int lastKwinIndex: -1
  property string initialActiveWinId: ""
  property bool hadOpenWindow: false
  property bool activatedByClick: false
  property var initialMinimizedIds: ({})
  property double cancelUnminimizeUntil: 0
  property var hiddenWinRef: null
  property double hiddenWinOpacity: 1.0
  property double lastGlobalCursorX: 0
  property double lastGlobalCursorY: 0

  Window {
    id: wnd
    width: 1
    height: 1
    visible: false // managed manually for smooth fade
    flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint
    color: "transparent"

    Pie {
      id: pie
      anchors.fill: parent
      focus: true
      model: tabBox.model
      bg.color: Qt.rgba(pie.bgColor.r, pie.bgColor.g, pie.bgColor.b, pie.bgAlpha)
      opacity: 0.0

      Behavior on opacity {
        NumberAnimation {
          duration: Kirigami.Units.longDuration
          easing.type: Easing.InOutQuad
          // unmap only once fully transparent
          onFinished: if ( pie.opacity===0.0 ) {
            pie.animateLayout = false;
            pie.clearClosingGhosts();
            pie.knownWindowIds = ({});
            wnd.visible = false;
          }
        }
      }

      onClicked: {
        // ignore clicks on the center hole / gaps (no piece under cursor)
        // model.activate() is undocumented KWin API - no stability guarantee.
        // For click activation only; keyboard flow uses currentIndex + Alt-release.
        if ( tabBox.model && pie.current>=0 ) {
          tabBox.activatedByClick = true;
          tabBox.model.activate(pie.current);
        }
      }

      onCancelRequested: {
        // If a non-minimized window was active before opening, reactivate it to close TabBox cleanly without switching.
        // Otherwise (no open windows / desktop active), just close the wheel without activating any window.
        if ( tabBox.model ) {
          const origIdx = pie.findActiveModelIndexByWindowId(tabBox.initialActiveWinId);
          if (origIdx >= 0) {
            tabBox.model.activate(origIdx);
            return;
          }
        }
        pie.opacity = 0.0;
      }

      onCloseRequested: (idx)=>{
        // model.close() is undocumented KWin API - no stability guarantee.
        // No documented alternative exists for closing windows from a TabBox switcher.
        if ( tabBox.model && idx>=0 ) {
          closeGuardTimer.restart();
          tabBox.model.close(idx);
        }
      }

      onClosingStarted: {
        closeGuardTimer.restart();
        tabBox.reselectUnderCursor();
      }

      onWindowMinimized: (winId) => {
        if (winId) {
          tabBox.initialMinimizedIds[winId] = true;
        }
        let anyOpen = false;
        const allWins = KWin.Workspace.windows;
        for (let i = 0; i < allWins.length; ++i) {
          const w = allWins[i];
          if (!w.minimized && w.normalWindow && !w.skipSwitcher) {
            anyOpen = true;
            break;
          }
        }
        tabBox.hadOpenWindow = anyOpen;
        tabBox.syncKwinIndex();
      }

      onLayoutUpdated: {
        if (!wnd.visible) { return; }
        if (pie.pointerActive || closeGuardTimer.running) {
          tabBox.reselectUnderCursor();
        }
      }

      onCurrentChanged: {
        if ( tabBox.syncingIndex ) { return; }
        // no hovered piece: hold keyboard selection only when not actively pointing with the mouse
        if ( current<0 && !pie.pointerActive ) { current =tabBox.currentIndex; }
        // sync currentIndex (only when keyboard-driven or mouse is directly over a thumbnail)
        else { tabBox.syncKwinIndex(); }
      }

      onPointerOnThumbnailChanged: tabBox.syncKwinIndex()
      onPointerActiveChanged: tabBox.syncKwinIndex()

      Item {
        id: centerItem
        anchors.centerIn: parent
        width: pie.inRadius*2
        height: pie.inRadius*2
        z: 10

        readonly property double targetAngle: pie.pointerActive ? pie.pointerAngle : pie.currentAngle
        readonly property bool hasTarget: pie.pointerActive || !isNaN(targetAngle)
        // hold last angle when cursor leaves (no snap-to-top flicker)
        property double lastAngle: 0
        onTargetAngleChanged: if ( hasTarget ) { lastAngle =targetAngle; }

        // keep the inside of the inner circle matching bgColor for text readability
        Rectangle {
          anchors.fill: parent
          radius: width/2
          color: Qt.rgba(pie.bgColor.r, pie.bgColor.g, pie.bgColor.b, pie.bgAlpha)
          z: 0
        }

        Rectangle {
          id: innerGlowMask
          anchors.fill: parent
          radius: width/2
          color: "white"
          visible: false
        }

        // Real-time 2D spring physics (persistent velocity so continuous mouse movement never resets it)
        property double glowVecX: 0
        property double glowVecY: 0
        property double glowVelX: 0
        property double glowVelY: 0
        property double morphStretch: 0
        property double morphVel: 0
        property double lastStepMs: 0

        function resetGlowSpring() {
          glowVecX = 0;
          glowVecY = 0;
          glowVelX = 0;
          glowVelY = 0;
          morphStretch = 0;
          morphVel = 0;
          lastStepMs = Date.now();
        }

        function stepGlowSpring() {
          const now = Date.now();
          const dt = lastStepMs > 0 ? Math.min(0.033, Math.max(0.004, (now - lastStepMs) / 1000.0)) : 0.016;
          lastStepMs = now;

          const spd = pie.glowAnimations ? Math.max(0.0, Math.min(1.0, pie.glowAnimationSpeed)) : 0.0;
          if (spd <= 0.0) {
            glowVecX = 0;
            glowVecY = 0;
            glowVelX = 0;
            glowVelY = 0;
            morphStretch = 0;
            morphVel = 0;
            return;
          }

          const tx = pie.cursorPullX;
          const ty = pie.cursorPullY;
          if (spd >= 1.0) {
            glowVecX = tx;
            glowVecY = ty;
            glowVelX = 0;
            glowVelY = 0;
            morphStretch = Math.min(1.35, Math.sqrt(tx * tx + ty * ty));
            morphVel = 0;
            return;
          }

          const omega = 0.8 * Math.pow(45.0, spd);
          const stiffness = omega * omega;
          const damping = 2.0 * 0.50 * omega;
          glowVelX += (stiffness * (tx - glowVecX) - damping * glowVelX) * dt;
          glowVelY += (stiffness * (ty - glowVecY) - damping * glowVelY) * dt;
          glowVecX += glowVelX * dt;
          glowVecY += glowVelY * dt;

          const mag = Math.min(1.35, Math.sqrt(glowVecX * glowVecX + glowVecY * glowVecY));
          const targetMorph = mag;
          const morphStiffness = stiffness * 1.8;
          const morphDamping = 2.0 * 0.53 * Math.sqrt(morphStiffness);
          morphVel += (morphStiffness * (targetMorph - morphStretch) - morphDamping * morphVel) * dt;
          morphStretch = Math.max(0.0, morphStretch + morphVel * dt);
        }

        readonly property double pullMag: Math.min(1.35, Math.sqrt(glowVecX * glowVecX + glowVecY * glowVecY))
        readonly property double pullAngle: (pullMag > 0.001) ? (Math.atan2(glowVecX, -glowVecY) * 180.0 / Math.PI) : 0

        property Gradient ringGradient: Gradient {
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: innerGlowGrad.startPos; color: "transparent" }
          GradientStop { position: innerGlowGrad.startPos + (1.0 - innerGlowGrad.startPos) * 0.35; color: Qt.rgba(1, 1, 1, 0.14) }
          GradientStop { position: innerGlowGrad.startPos + (1.0 - innerGlowGrad.startPos) * 0.72; color: Qt.rgba(1, 1, 1, 0.48) }
          GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.90) }
        }

        property Gradient ballGradient: Gradient {
          GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.90) }
          GradientStop { position: 0.35; color: Qt.rgba(1, 1, 1, 0.52) }
          GradientStop { position: 0.72; color: Qt.rgba(1, 1, 1, 0.16) }
          GradientStop { position: 1.0; color: "transparent" }
        }

        // GPU-rendered radial gradient + ColorOverlay avoids any CPU Canvas repaints on hover
        RadialGradient {
          id: innerGlowGrad
          anchors.fill: parent
          visible: false
          cached: false
          source: innerGlowMask
          readonly property bool isBall: pie.glowStyle === "ball"
          readonly property double halfW: width / 2.0
          readonly property double clampedSize: Math.max(0.01, Math.min(2.0, pie.glowSize))
          readonly property double startPos: Math.max(0.0, 1.0 - clampedSize)
          readonly property double ringBaseRad: halfW * (1.0 + 0.18 * centerItem.pullMag)
          // taper elliptical morph to 0 near center so crossing (0,0) stays circular and never visually flips
          readonly property double effMorph: centerItem.morphStretch * Math.min(1.0, centerItem.pullMag * centerItem.pullMag)

          // "ball" moves up to 36% of inner radius toward cursor; "ring" shifts opposite to reach +20% near cursor / -60% far
          horizontalOffset: isBall
              ? (0.36 * halfW * centerItem.glowVecX)
              : (-0.18 * halfW * centerItem.glowVecX)
          verticalOffset: isBall
              ? (0.36 * halfW * centerItem.glowVecY)
              : (-0.18 * halfW * centerItem.glowVecY)
          angle: centerItem.pullAngle
          verticalRadius: isBall
              ? (halfW * clampedSize * (1.0 + 0.065 * effMorph))
              : (ringBaseRad * (1.0 + 0.02 * effMorph))
          horizontalRadius: isBall
              ? (halfW * clampedSize * (1.0 - 0.04 * effMorph))
              : (ringBaseRad * (1.0 - 0.015 * effMorph))
          gradient: isBall ? centerItem.ballGradient : centerItem.ringGradient
        }

        ColorOverlay {
          id: innerGlowOverlay
          anchors.fill: innerGlowGrad
          z: 1
          visible: (pie.glowStyle === "ring" || pie.glowStyle === "ball") && pie.hasWindows
          source: innerGlowGrad
          color: Qt.rgba(pie.glowColor.r, pie.glowColor.g, pie.glowColor.b, 1.0)
          opacity: pie.glowOpacity
        }

        Canvas {
          id: needle
          anchors.fill: parent
          z: 2
          visible: centerItem.hasTarget
          rotation: centerItem.lastAngle
          onPaint: {
            let ctx =getContext("2d");
            ctx.reset();
            const cx =width/2.0;
            const tip =4.0;
            const arrowLen =Math.min(height*0.09, Kirigami.Units.gridUnit*0.85);
            const baseY =tip+arrowLen;
            const bw =Math.min(width*0.037, Kirigami.Units.gridUnit*0.37);
            ctx.beginPath();
            ctx.moveTo(cx, tip);
            ctx.lineTo(cx-bw, baseY);
            ctx.lineTo(cx+bw, baseY);
            ctx.closePath();
            ctx.fillStyle = pie.selectedOutlineColor;
            ctx.fill();
          }
          Connections {
            target: pie
            function onSelectedOutlineColorChanged() { needle.requestPaint(); }
          }
          Behavior on rotation {
            enabled: !pie.pointerActive
            RotationAnimation {
              duration: Kirigami.Units.longDuration
              direction: RotationAnimation.Shortest
            }
          }
          onWidthChanged: requestPaint()
          onHeightChanged: requestPaint()
          onVisibleChanged: requestPaint()
          Component.onCompleted: requestPaint()
        }

        Column {
          id: captionCol
          z: 4
          anchors.centerIn: parent
          width: pie.inRadius*1.75
          spacing: pie.fontSpacing

          Text {
            id: captionLabel
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            maximumLineCount: 1
            elide: Text.ElideRight
            font.family: Kirigami.Theme.defaultFont.family
            font.pointSize: Math.max(1, pie.fontSizeTitle)
            color: "#ffffff"
            text: pie.currentCaption
          }

          Text {
            id: sizeLabel
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            maximumLineCount: 1
            elide: Text.ElideRight
            // keep placeholder line height so captionLabel never shifts when currentTabTitle is empty
            opacity: pie.currentTabTitle !== "" ? 0.6 : 0.0
            font.family: Kirigami.Theme.defaultFont.family
            font.pointSize: Math.max(1, pie.fontSizeCaption)
            color: "#ffffff"
            text: pie.currentTabTitle !== "" ? pie.currentTabTitle : " "
          }
        }
      }
    }
  }

  function restoreHiddenWinOpacity() {
    if (tabBox.hiddenWinRef) {
      tabBox.hiddenWinRef.opacity = tabBox.hiddenWinOpacity;
      tabBox.hiddenWinRef = null;
    }
  }

  Timer {
    id: restoreOpacityTimer
    interval: 350
    onTriggered: tabBox.restoreHiddenWinOpacity()
  }

  function hideMinimizedWindowBriefly(win) {
    if (!win) { return; }
    if (tabBox.hiddenWinRef !== win) {
      tabBox.restoreHiddenWinOpacity();
      tabBox.hiddenWinRef = win;
      tabBox.hiddenWinOpacity = (win.opacity > 0.01) ? win.opacity : 1.0;
    }
    win.opacity = 0.0;
    restoreOpacityTimer.restart();
  }

  function reminimizeIfCancelled() {
    if (Date.now() >= tabBox.cancelUnminimizeUntil) { return; }
    const w = KWin.Workspace.activeWindow;
    if (w && tabBox.initialMinimizedIds[String(w.internalId)] && !w.minimized) {
      tabBox.hideMinimizedWindowBriefly(w);
      w.minimized = true;
    }
  }

  Connections {
    target: KWin.Workspace
    function onWindowActivated(win) {
      if (win && Date.now() < tabBox.cancelUnminimizeUntil && tabBox.initialMinimizedIds[String(win.internalId)]) {
        tabBox.hideMinimizedWindowBriefly(win);
        win.minimized = true;
      } else if (win && win === tabBox.hiddenWinRef) {
        restoreOpacityTimer.stop();
        tabBox.restoreHiddenWinOpacity();
      }
    }
  }

  function syncKwinIndex() {
    if (tabBox.syncingIndex || !tabBox.model) { return; }
    let targetIdx = pie.current;
    if (pie.pointerActive && !pie.pointerOnThumbnail) {
      // Mouse is outside all thumbnails (far away or in center circle):
      // keep visual selection on the wheel, but don't let Alt-release open it.
      targetIdx = pie.findActiveModelIndexByWindowId(tabBox.initialActiveWinId);
    }
    if (tabBox.currentIndex !== targetIdx) {
      tabBox.syncingIndex = true;
      tabBox.currentIndex = targetIdx;
      tabBox.lastKwinIndex = targetIdx;
      tabBox.syncingIndex = false;
    }
  }

  function reselectUnderCursor() {
    if (!wnd.visible || !pie.hasWindows) { return; }
    const gx = KWin.Workspace.cursorPos.x;
    const gy = KWin.Workspace.cursorPos.y;
    tabBox.lastGlobalCursorX = gx;
    tabBox.lastGlobalCursorY = gy;
    pie.handleGlobalCursor(gx, gy, wnd.x, wnd.y);
  }

  Timer {
    id: closeGuardTimer
    interval: 150
    onTriggered: {
      if (wnd.visible && pie.pointerActive) {
        tabBox.reselectUnderCursor();
      }
    }
  }

  onVisibleChanged: {
    if ( visible ) {
      // reset current BEFORE updateData so bindings re-evaluate after delegates are created
      pie.animateLayout = false;
      pie.clearClosingGhosts();
      pie.knownWindowIds = ({});
      closeGuardTimer.stop();
      pie.pointerActive = false;
      pie.pointerOnThumbnail = false;
      pie.current = -1;
      tabBox.activatedByClick = false;
      tabBox.cancelUnminimizeUntil = 0;
      restoreOpacityTimer.stop();
      tabBox.restoreHiddenWinOpacity();
      tabBox.initialActiveWinId = KWin.Workspace.activeWindow ? String(KWin.Workspace.activeWindow.internalId) : "";
      let minMap = {};
      let anyOpen = false;
      const allWins = KWin.Workspace.windows;
      for (let i = 0; i < allWins.length; ++i) {
        const w = allWins[i];
        if (w.minimized) {
          minMap[String(w.internalId)] = true;
        } else if (w.normalWindow && !w.skipSwitcher) {
          anyOpen = true;
        }
      }
      tabBox.initialMinimizedIds = minMap;
      tabBox.hadOpenWindow = anyOpen;
      let g = tabBox.screenGeometry;
      const validScreen = g && g.width > 0 && g.height > 0;
      pie.maxWheelRadius = validScreen ? (Math.min(g.width, g.height) * 0.97 / 2.0) : 0;
      const maxRing = pie.baseRingHeight * (pie.sizeMode === "static" ? 1.0 : pie.growMaxSize);
      const cappedMaxR = pie.maxWheelRadius > 0 ? Math.min(pie.inRadius + maxRing * pie.selectedScale, pie.maxWheelRadius) : (pie.inRadius + maxRing * pie.selectedScale);
      pie.pieceBoxRadius = Math.ceil(cappedMaxR) + 12;
      pie.updateData();
      // Size transparent window generously ONCE on open so growing/shrinking and 3x pop animations never resize or clip
      if ( pie.centerOnScreen && validScreen ) {
        wnd.x = g.x;
        wnd.y = g.y;
        wnd.width = g.width;
        wnd.height = g.height;
      } else {
        const maxPossibleRing = pie.baseRingHeight * (pie.sizeMode === "static" ? 1.0 : pie.growMaxSize);
        const popHeadroom = Math.max(Kirigami.Units.gridUnit * 12, pie.targetRingHeight * 1.8);
        const rawDiam = Math.ceil((pie.inRadius + Math.min(maxPossibleRing, pie.maxWheelRadius > 0 ? pie.maxWheelRadius : maxPossibleRing) + popHeadroom) * 2);
        const capDiam = validScreen ? Math.ceil(Math.max(g.width, g.height) * 1.5) : rawDiam;
        const diam = Math.max(Math.ceil(pie.targetDiameter), Math.min(rawDiam, capDiam));
        wnd.width = diam;
        wnd.height = diam;
        wnd.x = Math.round(KWin.Workspace.cursorPos.x - diam / 2);
        wnd.y = Math.round(KWin.Workspace.cursorPos.y - diam / 2);
      }
      centerItem.resetGlowSpring();
      tabBox.lastGlobalCursorX = KWin.Workspace.cursorPos.x;
      tabBox.lastGlobalCursorY = KWin.Workspace.cursorPos.y;
      pie.pointerOnThumbnail = pie.isPointOnThumbnail(tabBox.lastGlobalCursorX - wnd.x, tabBox.lastGlobalCursorY - wnd.y);
      pie.updateCursorPull(tabBox.lastGlobalCursorX, tabBox.lastGlobalCursorY, wnd.x, wnd.y);
      wnd.visible = true;
      pie.opacity = 1.0;
      pie.forceActiveFocus();
      Qt.callLater(() => { if (wnd.visible) { pie.animateLayout = true; } });
      // restore current in MRU visual order immediately (and re-verify after Repeater finishes)
      tabBox.lastKwinIndex = tabBox.currentIndex;
      tabBox.applyInitialKeyboardSelection();
      showSelectTimer.restart();
    } else {
      if (!tabBox.activatedByClick && !tabBox.hadOpenWindow && !pie.pointerOnThumbnail) {
        tabBox.cancelUnminimizeUntil = Date.now() + 300;
        const doomed = pie.kwinWindowAt(tabBox.currentIndex);
        if (doomed && tabBox.initialMinimizedIds[String(doomed.internalId)]) {
          tabBox.hideMinimizedWindowBriefly(doomed);
        }
        tabBox.reminimizeIfCancelled();
        Qt.callLater(tabBox.reminimizeIfCancelled);
      }
      pie.opacity = 0.0;
    }
  }

  Timer {
    id: cursorTrackTimer
    interval: 16
    repeat: true
    running: wnd.visible
    onTriggered: {
      const gx = KWin.Workspace.cursorPos.x;
      const gy = KWin.Workspace.cursorPos.y;
      const threshold = pie.pointerActive ? 0.5 : 2.0;
      const moved = Math.abs(gx - tabBox.lastGlobalCursorX) > threshold || Math.abs(gy - tabBox.lastGlobalCursorY) > threshold;
      if (moved) {
        tabBox.lastGlobalCursorX = gx;
        tabBox.lastGlobalCursorY = gy;
        pie.handleGlobalCursor(gx, gy, wnd.x, wnd.y);
      } else {
        pie.updateCursorPull(gx, gy, wnd.x, wnd.y);
      }
      if (pie.glowStyle === "ball" || pie.glowStyle === "ring") {
        centerItem.stepGlowSpring();
      }
    }
  }

  function applyInitialKeyboardSelection() {
    if (pie.pointerActive) { return; }
    pie.updateData();
    const n = tabBox.model ? tabBox.model.rowCount() : 0;
    if (n <= 0) { return; }
    const kwinIdx = tabBox.currentIndex;
    let targetVis = 0;
    if (n > 2 && kwinIdx === n - 1) { targetVis = n - 1; }
    else if (kwinIdx > 0 || n > 1) { targetVis = 1; }
    const targetModel = pie.visualToModel(targetVis);
    if (targetModel >= 0) {
      tabBox.syncingIndex = true;
      pie.current = targetModel;
      tabBox.currentIndex = targetModel;
      tabBox.lastKwinIndex = targetModel;
      tabBox.syncingIndex = false;
    }
  }

  Timer {
    id: showSelectTimer
    interval: 25
    onTriggered: tabBox.applyInitialKeyboardSelection()
  }

  onCurrentIndexChanged: {
    if ( tabBox.syncingIndex ) { return; }
    if ( closeGuardTimer.running ) {
      Qt.callLater(tabBox.reselectUnderCursor);
      return;
    }
    const n = tabBox.model ? tabBox.model.rowCount() : 0;
    const newIdx = tabBox.currentIndex;
    if ( pie.current !== newIdx ) {
      pie.pointerActive = false;
    }
    if ( n > 1 && tabBox.lastKwinIndex >= 0 ) {
      const fwd = (newIdx === (tabBox.lastKwinIndex + 1) % n);
      const bwd = (newIdx === (tabBox.lastKwinIndex - 1 + n) % n);
      if ( fwd || bwd ) {
        const target = pie.stepVisual(fwd ? 1 : -1);
        if ( target >= 0 ) {
          tabBox.syncingIndex = true;
          pie.current = target;
          tabBox.currentIndex = target;
          tabBox.lastKwinIndex = target;
          tabBox.syncingIndex = false;
          return;
        }
      }
    }
    tabBox.lastKwinIndex = newIdx;
    pie.current = newIdx;
  }
}
