import QtQuick
import QtQuick.Shapes
import Qt5Compat.GraphicalEffects
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin
import "load_variables.js" as Variables

Rectangle {
  id: pie
  color: "transparent"

  property alias model: pieces.model
  property int current: -1

  // loaded from ../../variables.txt (edit variables.txt to customize)
  readonly property var _cfg: Variables.load()
  property double selectedScale: _cfg.selectedPopScale
  property double nonSelectedOpacity: 1.0
  property double minimizedOpacity: 1.0
  property color bgColor: _cfg.bgColor
  property double bgAlpha: _cfg.bgAlpha
  property double bgOutline: _cfg.bgOutline
  property string glowStyle: _cfg.glowStyle
  property bool glowAnimations: _cfg.glowAnimations
  property double glowAnimationSpeed: _cfg.glowAnimationSpeed
  property double glowOpacity: _cfg.glowOpacity
  property double glowSize: _cfg.glowSize
  property bool selectedOutlineIconColor: _cfg.selectedOutlineIconColor
  property string selectedOutlineDefaultColor: _cfg.selectedOutlineDefaultColor
  property var appGlowPresets: _cfg.appGlowPresets
  property int fontSizeTitle: _cfg.fontSizeTitle
  property int fontSizeCaption: _cfg.fontSizeCaption
  property double fontSpacing: _cfg.fontSpacing
  property bool centerOnScreen: _cfg.centerOnScreen
  property string closingAnimation: _cfg.closingAnimation

  // free cursor angle tracking for the selection arrow & global cursor pull for slime glow
  property bool pointerActive: false
  property bool pointerOnThumbnail: false
  property double pointerAngle: 0
  property double cursorPullX: 0
  property double cursorPullY: 0

  function updateCursorPull(globalX, globalY, winX, winY) {
    const cx = winX + width / 2.0;
    const cy = winY + height / 2.0;
    const dx = globalX - cx;
    const dy = globalY - cy;
    const dist = Math.sqrt(dx * dx + dy * dy);
    if (dist > 0.5) {
      const ratio = Math.min(1.0, dist / Math.max(1.0, inRadius * 1.25));
      cursorPullX = (dx / dist) * ratio;
      cursorPullY = (dy / dist) * ratio;
    } else {
      cursorPullX = 0;
      cursorPullY = 0;
    }
  }

  function handleGlobalCursor(globalX, globalY, winX, winY) {
    const lx = globalX - winX;
    const ly = globalY - winY;
    const tx = lx - width / 2.0;
    const ty = ly - height / 2.0;
    if (tx !== 0 || ty !== 0) {
      pointerActive = true;
      pointerAngle = (Math.atan2(tx, -ty) * 180.0 / Math.PI + 360) % 360;
    }
    updateCursorPull(globalX, globalY, winX, winY);
    pointerOnThumbnail = isPointOnThumbnail(lx, ly);
    current = getPieIdx(lx, ly);
  }

  // true MRU order of window internalIds (most recent at index 0)
  property var mruOrder: []

  // fixed inner hole radius and scalable outer thumbnail ring height (DPI-aware)
  readonly property double inRadius: Kirigami.Units.gridUnit * _cfg.innerCircleSize
  property double baseRingHeight: Kirigami.Units.gridUnit * _cfg.outerRingSize

  // wheel size mode ("grow" or "static") configured in variables.txt
  property bool animateLayout: false
  property int activeWeightAnims: 0
  property double totalWeight: 0
  property var knownWindowIds: ({})
  property bool _updateScheduled: false
  property string sizeMode: _cfg.sizeMode
  property double growMinSize: _cfg.growMinSize
  property double growMaxSize: _cfg.growMaxSize
  property double growAmount: _cfg.growAmount
  readonly property double effectiveCount: (totalWeight > 0) ? totalWeight : pieces.count
  readonly property double sizeFactor: (sizeMode === "static")
      ? 1.0
      : Math.min(growMaxSize, growMinSize + Math.max(0, effectiveCount - 1.0) * growAmount)
  // max outer wheel radius from active screen (set by main.qml on open); keeps screenFit smooth during animations
  property double maxWheelRadius: 0
  readonly property int hasWindows: (pieces.count > 0 || closingGhosts.count > 0) ? 1 : 0
  readonly property double scalePad: Math.max(bgOutline + Kirigami.Units.gridUnit * 2, Math.max(0.07, (selectedScale - 1.0) * 0.75) * (inRadius + baseRingHeight * sizeFactor * hasWindows))
  readonly property double screenFit: {
    if (maxWheelRadius <= 0 || !hasWindows) { return 1.0; }
    // Reserve room for selectedScale pop-out so the expanded thumbnail just barely stays inside the screen
    const availRing = Math.max(Kirigami.Units.gridUnit * 4, (maxWheelRadius - inRadius) / Math.max(1.0, selectedScale));
    const naturalRing = baseRingHeight * sizeFactor;
    return naturalRing > 0 ? Math.min(1.0, availRing / naturalRing) : 1.0;
  }
  readonly property double targetRingHeight: baseRingHeight * sizeFactor * screenFit
  property double ringHeight: targetRingHeight
  Behavior on ringHeight {
    enabled: pie.animateLayout && pie.activeWeightAnims === 0
    NumberAnimation { duration: 250; easing.type: Easing.InOutQuad; }
  }
  readonly property double targetDiameter: (inRadius + targetRingHeight * hasWindows + scalePad) * 2
  // Stable bounding radius for Piece layers so FBOs never reallocate during animations
  property double pieceBoxRadius: 300
  property alias bg: bg

  // angle, caption, tab title, and color of the selected piece - drives center UI
  readonly property double currentAngle: (current>=0 && current<pieces.count && pieces.itemAt(current))
      ? pieces.itemAt(current).rotation : NaN
  readonly property string currentCaption: (current>=0 && current<pieces.count && pieces.itemAt(current))
      ? pieces.itemAt(current).caption : ""
  readonly property string currentTabTitle: (current>=0 && current<pieces.count && pieces.itemAt(current))
      ? pieces.itemAt(current).tabTitle : ""
  readonly property color currentPieceColor: (current>=0 && current<pieces.count && pieces.itemAt(current))
      ? pieces.itemAt(current).resolvedColor : Kirigami.Theme.highlightColor

  property color glowColor: currentPieceColor
  Behavior on glowColor {
    ColorAnimation { duration: 400; easing.type: Easing.InOutQuad; }
  }

  readonly property color resolvedOutlineDefaultColor: (selectedOutlineDefaultColor && String(selectedOutlineDefaultColor).toLowerCase() !== "system")
      ? selectedOutlineDefaultColor
      : Kirigami.Theme.highlightColor
  readonly property color selectedOutlineColor: selectedOutlineIconColor ? currentPieceColor : resolvedOutlineDefaultColor

  function resolvePieceColor(appKey, caption, colorsObj) {
    const preset = lookupAppPreset(pie.appGlowPresets, appKey, caption);
    if (preset) { return preset; }
    if (!colorsObj) { return Kirigami.Theme.highlightColor; }
    const candidates = [colorsObj.highlight, colorsObj.dominant, colorsObj.average];
    for (let i = 0; i < candidates.length; ++i) {
      const c = candidates[i];
      if (c && c.a > 0.1 && c.hslSaturation >= 0.22) {
        return Qt.hsla(c.hslHue, Math.max(0.55, c.hslSaturation), Math.min(0.65, Math.max(0.45, c.hslLightness)), 1.0);
      }
    }
    return Kirigami.Theme.highlightColor;
  }

  signal clicked(var mouse);
  signal cancelRequested();
  signal closeRequested(int idx);
  signal closingStarted();
  signal windowMinimized(string winId);
  signal layoutUpdated();

  // base size + padding for selectedScale pop-out
  implicitHeight: targetDiameter
  implicitWidth: targetDiameter

  QtObject {
    id: _private
    property var modelToVisual: []
    property var visualToModel: []

    function updateData() {
      const count = pieces.count;
      let order = [];
      for (let i = 0; i < count; ++i) {
        const item = pieces.itemAt(i);
        const wId = item ? String(item.windowId) : "";
        if (!pie.animateLayout && wId) {
          pie.knownWindowIds[wId] = true;
        }
        const mruIdx = wId ? pie.mruOrder.indexOf(wId) : -1;
        order.push({ modelIdx: i, rank: mruIdx >= 0 ? mruIdx : (pie.mruOrder.length + i) });
      }
      order.sort((a, b) => a.rank - b.rank);

      let m2v = [];
      let v2m = [];
      for (let v = 0; v < order.length; ++v) {
        const m = order[v].modelIdx;
        m2v[m] = v;
        v2m[v] = m;
      }
      _private.modelToVisual = m2v;
      _private.visualToModel = v2m;
      pie.recomputeWeights();
      pie.layoutUpdated();
    }
  }

  function clearClosingGhosts() {
    closingGhostsModel.clear();
    pie.activeWeightAnims = 0;
  }

  function recomputeWeights() {
    const count = pieces.count;
    const ghostCount = closingGhosts.count;
    if (count <= 0 && ghostCount <= 0) {
      pie.totalWeight = 0;
      return;
    }

    // Collect active (non-closing) real items in visual order
    let realItems = [];
    for (let v = 0; v < count; ++v) {
      const m = (_private.visualToModel[v] !== undefined) ? _private.visualToModel[v] : v;
      const item = pieces.itemAt(m);
      if (item && !item.isClosing) {
        realItems.push(item);
      }
    }

    // Build unified ordered slot list combining real items and phantom closing gaps
    let slots = [];
    for (let v = 0; v <= realItems.length; ++v) {
      for (let g = 0; g < ghostCount; ++g) {
        const ghost = closingGhosts.itemAt(g);
        if (!ghost) { continue; }
        const targetPos = Math.max(0, Math.min(realItems.length, ghost.insertAt));
        if (targetPos === v) {
          slots.push({ isGhost: true, obj: ghost, w: Math.max(0.0, ghost.gapWeight) });
        }
      }
      if (v < realItems.length) {
        slots.push({ isGhost: false, obj: realItems[v], w: Math.max(0.0, realItems[v].layoutWeight) });
      }
    }

    let sumW = 0.0;
    for (let i = 0; i < slots.length; ++i) {
      sumW += slots[i].w;
    }
    const totalSpan = (sumW <= 1.0) ? (180.0 * sumW) : Math.min(360.0, 180.0 * sumW);
    let cumAngle = 0.0;
    for (let i = 0; i < slots.length; ++i) {
      const s = slots[i];
      const ang = (sumW > 0.0001) ? (totalSpan * s.w / sumW) : 0.0;
      const rot = cumAngle + ang / 2.0;
      cumAngle += ang;
      if (s.isGhost) {
        s.obj.gapAngle = ang;
        s.obj.gapCenterAngle = rot;
      } else {
        s.obj.sliceAngle = ang;
        s.obj.sliceRotation = rot;
      }
    }
    pie.totalWeight = sumW;
  }

  function requestClose(idx) {
    if (idx < 0 || idx >= pieces.count) { return; }
    const item = pieces.itemAt(idx);
    if (!item || item.isClosing || item.pendingClose) { return; }
    if (closingAnimation !== "pop" && closingAnimation !== "squish") {
      pie.closeRequested(idx);
      return;
    }

    // Keep item visible & selected during 1-frame snapshot so thumbnail + icon + highlight stroke are all captured
    const targetWid = String(item.windowId);
    const visIdx = item.visualIdx;
    const gw = item.width;
    const gh = item.height;
    const gRot = item.rotation;
    const gAngle = item.angle;
    const gRIn = item.rIn;
    const gROut = item.rOut;
    const gOffset = item.offset;
    const gOutlineColor = String(item.outlineColor);
    const gWasSelected = item.isSelected;
    const mode = closingAnimation;
    const shootDist = Math.max(1.0, item.rOut - item.rIn);

    item.pendingClose = true;
    const grabbed = item.grabToImage(function(result) {
      // Find current model index for this windowId (in case another window closed in the same frame)
      let closeIdx = -1;
      for (let i = 0; i < pieces.count; ++i) {
        const it = pieces.itemAt(i);
        if (it && String(it.windowId) === targetWid) {
          closeIdx = i;
          it.isClosing = true;
          break;
        }
      }
      closingGhostsModel.append({
        "imgUrl": String(result.url),
        "mode": mode,
        "gw": gw,
        "gh": gh,
        "gRot": gRot,
        "gAngle": gAngle,
        "gRIn": gRIn,
        "gROut": gROut,
        "gOffset": gOffset,
        "gOutlineColor": gOutlineColor,
        "gWasSelected": gWasSelected,
        "insertAt": visIdx,
        "shootDist": shootDist
      });
      pie.recomputeWeights();
      pie.closingStarted();
      if (closeIdx >= 0) {
        pie.closeRequested(closeIdx);
      }
    });
    if (!grabbed) {
      item.pendingClose = false;
      pie.closeRequested(idx);
    }
  }

  function cleanClassToken(raw) {
    let s = String(raw || "").trim();
    if (!s) { return ""; }
    s = s.replace(/\.desktop$/i, "");
    if (s.indexOf(".") >= 0) {
      const parts = s.split(".");
      const last = parts[parts.length - 1];
      const lastLower = last ? last.toLowerCase() : "";
      const genericTails = ["client", "app", "desktop", "gui", "main", "window", "exe", "bin"];
      if (parts.length >= 2 && genericTails.indexOf(lastLower) >= 0) {
        s = parts[parts.length - 2];
      } else if (last) {
        s = last;
      }
    }
    s = s.toLowerCase();
    // strip Chromium/Brave/Chrome PWA app-id hashes (e.g. brave-hnpfjngllnobng...-default)
    s = s.replace(/-(?:crx_)?[a-p]{16,}(?:-[a-z0-9_]+)*$/i, "");
    s = s.replace(/-(?:default|profile[_-]?\d+|browser|bin|wayland)$/i, "");
    if (/^(?:crx_)?[a-p]{16,}(?:-[a-z0-9_]+)*$/i.test(s)) {
      return "";
    }
    return s;
  }

  function rawAppKey(win) {
    if (!win) { return ""; }
    return cleanClassToken(win.resourceClass)
        || cleanClassToken(win.desktopFileName)
        || cleanClassToken(win.resourceName);
  }

  function formatAppName(win, fallbackCaption) {
    const key = rawAppKey(win);
    if (!key) {
      const fb = String(fallbackCaption || "").trim();
      const sep = fb.lastIndexOf(" \u2014 ");
      if (sep >= 0) { return fb.slice(sep + 3).trim(); }
      const sep2 = fb.lastIndexOf(" - ");
      if (sep2 >= 0) { return fb.slice(sep2 + 3).trim(); }
      return fb;
    }
    const names = {
      "brave": "Brave",
      "dolphin": "Dolphin",
      "kitty": "Kitty",
      "discord": "Discord",
      "vesktop": "Vesktop",
      "firefox": "Firefox",
      "librewolf": "LibreWolf",
      "chromium": "Chromium",
      "google-chrome": "Chrome",
      "code": "VS Code",
      "codium": "VSCodium",
      "konsole": "Konsole",
      "alacritty": "Alacritty",
      "wezterm": "WezTerm",
      "obs": "OBS",
      "gimp": "GIMP",
      "dragonplayer": "Dragon Player",
      "dragon": "Dragon Player",
      "vlc": "VLC",
      "mpv": "mpv",
      "steam": "Steam",
      "kate": "Kate",
      "okular": "Okular",
      "gwenview": "Gwenview",
      "ark": "Ark",
      "systemsettings": "System Settings",
      "spectacle": "Spectacle",
      "spotify": "Spotify",
      "telegramdesktop": "Telegram",
      "thunderbird": "Thunderbird",
      "obsidian": "Obsidian"
    };
    if (names[key]) { return names[key]; }
    return key.replace(/[-_]+/g, " ").replace(/\b\w/g, (c) => c.toUpperCase());
  }

  function lookupAppPreset(presets, appKey, caption) {
    if (!presets) { return null; }
    const norm = (s) => String(s || "").toLowerCase().replace(/[\s_-]+/g, "");
    const k1 = String(appKey || "").toLowerCase();
    const k2 = String(caption || "").toLowerCase();
    const n1 = norm(k1);
    const n2 = norm(k2);
    const keys = Object.keys(presets);
    // 1. Exact or separator-normalized match
    for (let i = 0; i < keys.length; ++i) {
      const pk = keys[i];
      const pl = pk.toLowerCase();
      const pn = norm(pk);
      if (!pn) { continue; }
      if (pl === k1 || pl === k2 || pn === n1 || pn === n2) {
        return presets[pk];
      }
    }
    // 2. Prefix/word match (e.g. "artcraft" matches "artcraft launcher")
    for (let i = 0; i < keys.length; ++i) {
      const pk = keys[i];
      const pl = pk.toLowerCase();
      const pn = norm(pk);
      if (!pn) { continue; }
      if ((k1 && k1.indexOf(pl) === 0) || (k2 && k2.indexOf(pl) === 0) ||
          (n1 && n1.indexOf(pn) === 0) || (n2 && n2.indexOf(pn) === 0)) {
        return presets[pk];
      }
    }
    return null;
  }

  function formatTabTitle(rawCaption, appName, appKey) {
    let title = String(rawCaption || "").trim();
    if (!title) { return ""; }
    const norm = (s) => String(s || "").toLowerCase().replace(/[\s_\-\u2013\u2014]+/g, "");
    const matchTargets = [
      norm(appName),
      norm(appKey),
      "mozillafirefox",
      "googlechrome",
      "visualstudiocode",
      "bravebrowser",
      "spotifypremium",
      "spotifyfree"
    ].filter((s) => s.length > 0);
    const matchesApp = (segment) => {
      const n = norm(segment);
      if (!n) { return false; }
      for (let i = 0; i < matchTargets.length; ++i) {
        if (n === matchTargets[i]) { return true; }
      }
      return false;
    };

    // Split on spaced separators (keeping separators so inner text stays intact, and hyphenated words like "foo-bar" aren't split)
    const parts = title.split(/(\s+(?:--+|[\u2014\u2013\u2015\-\|\u00B7\u2022])\s+|\s*:\s+)/);
    while (parts.length >= 3 && matchesApp(parts[parts.length - 1])) {
      parts.pop();
      parts.pop();
    }
    while (parts.length >= 3 && matchesApp(parts[0])) {
      parts.shift();
      parts.shift();
    }
    title = parts.join("").trim();
    if (matchesApp(title)) {
      return "";
    }
    return title;
  }

  function initMruOrder() {
    const wins = KWin.Workspace.stackingOrder;
    let order = [];
    if (KWin.Workspace.activeWindow) {
      order.push(String(KWin.Workspace.activeWindow.internalId));
    }
    for (let i = wins.length - 1; i >= 0; --i) {
      const id = String(wins[i].internalId);
      if (order.indexOf(id) < 0) {
        order.push(id);
      }
    }
    pie.mruOrder = order;
  }

  function recordMru(win) {
    if (!win) { return; }
    const id = String(win.internalId);
    let liveIds = {};
    const allWins = KWin.Workspace.windows;
    for (let i = 0; i < allWins.length; ++i) {
      liveIds[String(allWins[i].internalId)] = true;
    }
    let next = [id];
    for (let i = 0; i < pie.mruOrder.length; ++i) {
      const existing = pie.mruOrder[i];
      if (existing !== id && liveIds[existing]) {
        next.push(existing);
      }
    }
    pie.mruOrder = next;
    _private.updateData();
  }

  function visualToModel(visIdx) {
    const n = pieces.count;
    if (n <= 0) { return -1; }
    const v = ((visIdx % n) + n) % n;
    return (_private.visualToModel[v] !== undefined) ? _private.visualToModel[v] : v;
  }

  function findActiveModelIndexByWindowId(winId) {
    if (!winId) { return -1; }
    const target = String(winId);
    for (let i = 0; i < pieces.count; ++i) {
      const it = pieces.itemAt(i);
      if (it && !it.isClosing && !it.minimized && String(it.windowId) === target) {
        return i;
      }
    }
    return -1;
  }

  function kwinWindowAt(idx) {
    if (idx < 0 || idx >= pieces.count) { return null; }
    const it = pieces.itemAt(idx);
    return it ? it.kwinWindow : null;
  }

  function modelToVisual(modIdx) {
    const n = pieces.count;
    if (n <= 0 || modIdx < 0 || modIdx >= n) { return -1; }
    return (_private.modelToVisual[modIdx] !== undefined) ? _private.modelToVisual[modIdx] : modIdx;
  }

  function stepVisual(step) {
    const n = pieces.count;
    if (n <= 0) { return -1; }
    const curVis = modelToVisual(pie.current);
    const startVis = (curVis >= 0) ? curVis : ((step > 0) ? -1 : 0);
    return visualToModel(startVis + step);
  }

  Connections {
    target: KWin.Workspace
    function onWindowActivated(win) {
      pie.recordMru(win);
    }
  }

  // Hit-test uses STABLE uniform layout of active (non-closing) slices.
  // First visual slice (v = 0) starts with its left edge vertical at 12 o'clock (0°) and spans clockwise.
  function getPieIdx(x, y) {
    const n = pieces.count;
    if (n <= 0) { return -1; }
    const tx = x - width / 2;
    const ty = y - height / 2;
    const d = tx * tx + ty * ty;
    if (d < 1) { return pie.current; }
    const mouseAngle = (Math.atan2(tx, -ty) * 180.0 / Math.PI + 360) % 360;
    let activeModels = [];
    for (let v = 0; v < n; ++v) {
      const m = (_private.visualToModel[v] !== undefined) ? _private.visualToModel[v] : v;
      const item = pieces.itemAt(m);
      if (item && !item.isClosing) {
        activeModels.push(m);
      }
    }
    const activeCount = activeModels.length;
    if (activeCount <= 0) { return -1; }
    const central = Math.min(180.0, 360.0 / activeCount);
    for (let j = 0; j < activeCount; ++j) {
      const startAngle = j * central;
      const endAngle = (j + 1) * central;
      if (mouseAngle >= startAngle && mouseAngle < endAngle) { return activeModels[j]; }
    }
    return -1;
  }

  function isPointOnThumbnail(x, y) {
    const idx = getPieIdx(x, y);
    if (idx < 0 || idx >= pieces.count) { return false; }
    const item = pieces.itemAt(idx);
    if (!item || item.isClosing) { return false; }
    const tx = x - width / 2.0;
    const ty = y - height / 2.0;
    const dist = Math.sqrt(tx * tx + ty * ty);
    return dist >= item.rIn && dist <= item.rOut;
  }

  function updateData() {
    _private.updateData();
  }

  function scheduleUpdate() {
    if (_updateScheduled) { return; }
    _updateScheduled = true;
    Qt.callLater(() => {
      _updateScheduled = false;
      _private.updateData();
    });
  }

  // cycle selection by step (+1 / -1) in MRU visual order, wrapping; shared by wheel
  function cycle(step) {
    if ( pieces.count<=0 ) { return; }
    pie.pointerActive = false;
    pie.current = stepVisual(step);
  }

  // move selection spatially in direction (dx, dy): (0,-1)=Up, (0,1)=Down, (-1,0)=Left, (1,0)=Right
  function moveInDirection(dx, dy) {
    const n = pieces.count;
    if (n <= 1) { return; }
    pie.pointerActive = false;
    const curVisRaw = modelToVisual(pie.current);
    const curVis = (curVisRaw >= 0) ? curVisRaw : 0;
    const central = Math.min(180.0, 360.0 / n);
    const curRad = (curVis + 0.5) * central * Math.PI / 180.0;
    const cx = Math.sin(curRad);
    const cy = -Math.cos(curRad);

    let bestInCone = -1;
    let bestInConeCost = Infinity;
    let bestAny = -1;
    let bestAnyCost = Infinity;

    for (let v = 0; v < n; ++v) {
      if (v === curVis) { continue; }
      const rad = (v + 0.5) * central * Math.PI / 180.0;
      const vx = Math.sin(rad) - cx;
      const vy = -Math.cos(rad) - cy;
      const forward = vx * dx + vy * dy;
      if (forward <= 0.01) { continue; }
      const side = Math.abs(vx * dy - vy * dx);
      const dist = Math.sqrt(vx * vx + vy * vy);
      const cost = dist + 2.0 * side;

      if (forward >= side && cost < bestInConeCost) {
        bestInConeCost = cost;
        bestInCone = v;
      }
      if (cost < bestAnyCost) {
        bestAnyCost = cost;
        bestAny = v;
      }
    }

    const targetVis = (bestInCone >= 0) ? bestInCone : bestAny;
    if (targetVis >= 0) {
      pie.current = visualToModel(targetVis);
    }
  }

  function minimizePiece(idx) {
    if (idx < 0 || idx >= pieces.count) { return; }
    const item = pieces.itemAt(idx);
    if (!item || item.isClosing || !item.kwinWindow) { return; }
    item.kwinWindow.minimized = true;
    pie.windowMinimized(String(item.windowId));
  }

  Keys.onPressed: (event) => {
    if (event.key === Qt.Key_Up) {
      pie.moveInDirection(0, -1);
    } else if (event.key === Qt.Key_Down) {
      pie.moveInDirection(0, 1);
    } else if (event.key === Qt.Key_Left) {
      pie.moveInDirection(-1, 0);
    } else if (event.key === Qt.Key_Right) {
      pie.moveInDirection(1, 0);
    } else if (event.key === Qt.Key_Q) {
      pie.minimizePiece(pie.current);
    } else if (event.key === Qt.Key_W) {
      pie.requestClose(pie.current);
    } else {
      return;
    }
    event.accepted = true;
  }

  Kirigami.PlaceholderMessage {
    anchors.centerIn: parent
    width: parent.width*0.5
    // render above the opaque bg disc (a later sibling), otherwise it's hidden
    z: 100
    visible: pieces.count===0 && closingGhosts.count===0
    text: "No active windows."
  }

  MouseArea {
    id: mouseHandler
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    hoverEnabled: true

    Kirigami.ShadowedRectangle {
      id: bg
      anchors.centerIn: parent
      width: (pie.inRadius + pie.ringHeight * pie.hasWindows + pie.bgOutline) * 2
      height: width
      radius: width/2
      color: "transparent"
      shadow.size: Kirigami.Units.gridUnit*1.5
      shadow.yOffset: Kirigami.Units.smallSpacing
      shadow.color: Qt.rgba(0, 0, 0, 0.5)
    }

    onClicked: (mouse)=>{
      if ( mouse.button===Qt.RightButton ) { pie.requestClose(pie.current); }
      else if ( mouse.button===Qt.LeftButton ) {
        if ( pie.isPointOnThumbnail(mouse.x, mouse.y) ) { pie.clicked(mouse); }
        else { pie.cancelRequested(); }
      }
    }

    onWheel: (wheel)=>{
      pie.cycle(wheel.angleDelta.y>0 ? -1 : 1);
    }

    onPositionChanged: (mouse) => {
      mouse.accepted = false;
    }

    ListModel {
      id: closingGhostsModel
    }

    Repeater {
      id: closingGhosts
      model: closingGhostsModel

      delegate: Item {
        id: ghostDelegate
        z: isSquish ? 2 : 5
        width: model.gw
        height: model.gh
        x: pie.width / 2 - width / 2
        y: pie.height / 2 - height

        property int insertAt: model.insertAt
        property double gapWeight: 1.0
        property double gapAngle: model.gAngle
        property double gapCenterAngle: model.gRot
        property double ghostShoot: 0.0
        property double ghostOpacity: 1.0
        property string animMode: model.mode
        property double shootDist: model.shootDist

        readonly property bool isSquish: animMode === "squish"
        readonly property bool hasArc: gapAngle > 0.05
        readonly property double curOffset: model.gOffset * Math.min(1.0, gapWeight * 2.0)
        readonly property double curRIn: model.gRIn
        readonly property double curROut: model.gROut
        readonly property double a1Deg: hasArc ? calcCenterAngleDeg(curROut) : 0
        readonly property double a2Deg: hasArc ? calcCenterAngleDeg(Math.max(0, curRIn - 1)) : 0
        readonly property double rOutRing: Math.max(1, curROut - 1.5)
        readonly property double rInRing: Math.min(rOutRing - 1, curRIn + 1.0)
        readonly property double a1RingDeg: hasArc ? calcCenterAngleDeg(rOutRing) : 0
        readonly property double a2RingDeg: hasArc ? calcCenterAngleDeg(rInRing) : 0

        function calcCenterAngleDeg(r) {
          if (r <= 0) { return 0; }
          const angle2 = gapAngle * Math.PI / 360.0;
          const a = Math.PI / 2.0 - angle2;
          const adj = curOffset * Math.sin(a);
          const opp = curOffset * Math.cos(a);
          const radSq = Math.max(0, r * r - opp * opp);
          const leg = Math.max(0, Math.sqrt(radSq) - adj);
          const chord = 2.0 * leg * Math.sin(angle2);
          const ratio = Math.max(-1.0, Math.min(1.0, chord / (2.0 * r)));
          return (2.0 * Math.asin(ratio)) * 180.0 / Math.PI;
        }

        onGapWeightChanged: pie.recomputeWeights()

        // GPU cropping mask for "squish": narrows the wedge cleanly without compressing the thumbnail or icon
        Shape {
          id: ghostMask
          anchors.fill: parent
          visible: false
          layer.enabled: ghostDelegate.isSquish
          layer.smooth: true
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillColor: "black"
            PathAngleArc {
              centerX: ghostDelegate.width / 2
              centerY: ghostDelegate.height
              radiusX: ghostDelegate.hasArc ? ghostDelegate.curROut : 0
              radiusY: ghostDelegate.hasArc ? ghostDelegate.curROut : 0
              startAngle: -90.0 - ghostDelegate.a1Deg / 2.0
              sweepAngle: ghostDelegate.a1Deg
              moveToStart: true
            }
            PathAngleArc {
              centerX: ghostDelegate.width / 2
              centerY: ghostDelegate.height
              radiusX: ghostDelegate.hasArc ? Math.max(0, ghostDelegate.curRIn - 1) : 0
              radiusY: ghostDelegate.hasArc ? Math.max(0, ghostDelegate.curRIn - 1) : 0
              startAngle: -90.0 + ghostDelegate.a2Deg / 2.0
              sweepAngle: -ghostDelegate.a2Deg
              moveToStart: false
            }
            PathLine {
              x: ghostDelegate.width / 2 + (ghostDelegate.hasArc ? ghostDelegate.curROut * Math.cos((-90.0 - ghostDelegate.a1Deg / 2.0) * Math.PI / 180.0) : 0)
              y: ghostDelegate.height + (ghostDelegate.hasArc ? ghostDelegate.curROut * Math.sin((-90.0 - ghostDelegate.a1Deg / 2.0) * Math.PI / 180.0) : 0)
            }
          }
        }

        Item {
          anchors.fill: parent
          layer.enabled: ghostDelegate.isSquish
          layer.smooth: true
          layer.effect: OpacityMask {
            maskSource: ghostMask
          }

          Image {
            anchors.fill: parent
            source: model.imgUrl
            smooth: true
            opacity: ghostDelegate.ghostOpacity * (ghostDelegate.isSquish ? Math.min(1.0, ghostDelegate.gapWeight * 4.0) : 1.0)
            transform: Rotation {
              origin.x: ghostDelegate.width / 2
              origin.y: ghostDelegate.height - (ghostDelegate.curRIn + ghostDelegate.curROut) / 2
              angle: ghostDelegate.isSquish ? (model.gRot - ghostDelegate.gapCenterAngle) : 0
            }
          }
        }

        // Live narrowing stroke that sweeps inward over the thumbnail and icon in "squish" mode
        Shape {
          anchors.fill: parent
          visible: ghostDelegate.isSquish && model.gWasSelected && ghostDelegate.hasArc
          opacity: Math.min(1.0, ghostDelegate.gapWeight * 4.0)
          preferredRendererType: Shape.CurveRenderer

          ShapePath {
            strokeWidth: 3
            strokeColor: model.gOutlineColor
            fillColor: "transparent"
            joinStyle: ShapePath.MiterJoin
            PathAngleArc {
              centerX: ghostDelegate.width / 2
              centerY: ghostDelegate.height
              radiusX: ghostDelegate.rOutRing
              radiusY: ghostDelegate.rOutRing
              startAngle: -90.0 - ghostDelegate.a1RingDeg / 2.0
              sweepAngle: ghostDelegate.a1RingDeg
              moveToStart: true
            }
            PathAngleArc {
              centerX: ghostDelegate.width / 2
              centerY: ghostDelegate.height
              radiusX: ghostDelegate.rInRing
              radiusY: ghostDelegate.rInRing
              startAngle: -90.0 + ghostDelegate.a2RingDeg / 2.0
              sweepAngle: -ghostDelegate.a2RingDeg
              moveToStart: false
            }
            PathLine {
              x: ghostDelegate.width / 2 + ghostDelegate.rOutRing * Math.cos((-90.0 - ghostDelegate.a1RingDeg / 2.0) * Math.PI / 180.0)
              y: ghostDelegate.height + ghostDelegate.rOutRing * Math.sin((-90.0 - ghostDelegate.a1RingDeg / 2.0) * Math.PI / 180.0)
            }
          }
        }

        transform: [
          Translate {
            y: -ghostDelegate.ghostShoot
          },
          Rotation {
            origin.x: ghostDelegate.width / 2
            origin.y: ghostDelegate.height
            angle: ghostDelegate.isSquish ? ghostDelegate.gapCenterAngle : model.gRot
          }
        ]

        function finishGhost() {
          if (index >= 0 && index < closingGhostsModel.count) {
            closingGhostsModel.remove(index);
          }
          pie.recomputeWeights();
        }

        NumberAnimation {
          id: ghostSquishAnim
          target: ghostDelegate
          property: "gapWeight"
          from: 1.0
          to: 0.0
          duration: 250
          easing.type: Easing.InOutQuad
          onStarted: pie.activeWeightAnims += 1
          onStopped: {
            pie.activeWeightAnims = Math.max(0, pie.activeWeightAnims - 1);
            ghostDelegate.finishGhost();
          }
        }

        ParallelAnimation {
          id: ghostPopAnim
          onStarted: pie.activeWeightAnims += 1
          NumberAnimation {
            target: ghostDelegate
            property: "ghostShoot"
            from: 0.0
            to: ghostDelegate.shootDist
            duration: 300
            easing.type: Easing.OutQuart
          }
          NumberAnimation {
            target: ghostDelegate
            property: "ghostOpacity"
            from: 1.0
            to: 0.0
            duration: 300
            easing.type: Easing.OutCubic
          }
          SequentialAnimation {
            PauseAnimation { duration: 50 }
            NumberAnimation {
              target: ghostDelegate
              property: "gapWeight"
              from: 1.0
              to: 0.0
              duration: 250
              easing.type: Easing.InOutQuad
            }
          }
          onStopped: {
            pie.activeWeightAnims = Math.max(0, pie.activeWeightAnims - 1);
            ghostDelegate.finishGhost();
          }
        }

        Component.onCompleted: {
          pie.recomputeWeights();
          if (animMode === "pop") {
            ghostPopAnim.restart();
          } else {
            ghostSquishAnim.restart();
          }
        }
      }
    }

    Repeater {
      id: pieces

      onModelChanged: {
        pie.scheduleUpdate();
      }

      onCountChanged: {
        pie.scheduleUpdate();
      }

      onItemAdded: {
        pie.scheduleUpdate();
      }

      onItemRemoved: {
        pie.scheduleUpdate();
      }

      Component.onCompleted: {
        pie.initMruOrder();
        pie.updateData();
      }

      delegate: Piece {
        id: pieceDelegate

        // guard against NaN (360/undefined) which permanently latches Behavior animations
        readonly property int visualIdx: (_private.modelToVisual[index] !== undefined) ? _private.modelToVisual[index] : index
        // cap at 180°: a lone window's 360° slice is degenerate (chord→0), and the
        // chord (= preview width) is widest at 180°, so this gives the biggest preview.
        // Only bites when pieces.count==1; for 2+ windows 360/n is already ≤180.
        readonly property double centralAngle: Math.min(180.0, 360.0/Math.max(1, pieces.count))
        readonly property bool _startsAsBloom: pie.animateLayout && String(model.windowId) !== "" && !pie.knownWindowIds[String(model.windowId)]

        property bool isClosing: false
        property bool pendingClose: false
        property bool _bloomCounted: false
        property double sliceAngle: _startsAsBloom ? 0.0 : centralAngle
        property double sliceRotation: (visualIdx + 0.5) * centralAngle

        boxRadius: pie.pieceBoxRadius
        visible: !isClosing
        layoutWeight: _startsAsBloom ? 0.0 : 1.0
        onLayoutWeightChanged: pie.recomputeWeights()

        NumberAnimation {
          id: bloomAnim
          target: pieceDelegate
          property: "layoutWeight"
          from: 0.0
          to: 1.0
          duration: 250
          easing.type: Easing.InOutQuad
          onStopped: {
            if (pieceDelegate._bloomCounted) {
              pieceDelegate._bloomCounted = false;
              pie.activeWeightAnims = Math.max(0, pie.activeWeightAnims - 1);
            }
          }
        }

        Component.onCompleted: {
          const wid = String(model.windowId);
          const shouldBloom = pie.animateLayout && wid && !pie.knownWindowIds[wid];
          if (wid) { pie.knownWindowIds[wid] = true; }
          if (shouldBloom) {
            if (!_bloomCounted) {
              _bloomCounted = true;
              pie.activeWeightAnims += 1;
            }
            layoutWeight = 0.0;
            pie.updateData();
            bloomAnim.restart();
          }
        }

        Component.onDestruction: {
          if (_bloomCounted) {
            _bloomCounted = false;
            pie.activeWeightAnims = Math.max(0, pie.activeWeightAnims - 1);
          }
        }

        // lookup live KWin::Window for real-time caption (ClientModel never emits dataChanged)
        readonly property var kwinWindow: {
            var windows = KWin.Workspace.windows;
            for (var i = 0; i < windows.length; i++) {
                if (String(windows[i].internalId) === String(model.windowId)) {
                    return windows[i];
                }
            }
            return null;
        }
        appKey: pie.rawAppKey(kwinWindow)
        caption: pie.formatAppName(kwinWindow, model.caption)
        tabTitle: pie.formatTabTitle(kwinWindow ? kwinWindow.caption : model.caption, caption, appKey)
        minimized: model.minimized
        isSelected: !isClosing && pie.current === index
        resolvedColor: pie.resolvePieceColor(appKey, caption, iconColors)
        outlineColor: pie.selectedOutlineIconColor ? resolvedColor : pie.resolvedOutlineDefaultColor
        bgFillColor: pie.bg.color
        // selected piece renders above neighbors
        z: isSelected ? 1 : 0
        opacity: Math.min(1.0, layoutWeight * 4.0) * ((pie.current>=0 && pie.current!==index)? pie.nonSelectedOpacity : (model.minimized? pie.minimizedOpacity : 1.0))

        popScale: isSelected ? pie.selectedScale : 1.0
        rIn: pie.inRadius
        rOut: pie.inRadius + pie.ringHeight * popScale
        offset: Math.min(1.0 * Math.max(1, pie.effectiveCount), pie.inRadius * 0.5) * Math.min(1.0, layoutWeight * 2.0)
        angle: sliceAngle
        x: pie.width/2-width/2
        y: pie.height/2-height
        // start slice 0 with its left edge vertical at 12 o'clock (0°), extending clockwise
        rotation: sliceRotation

        windowId: model.windowId
        icon.source: model.icon

        Behavior on offset {
          enabled: pie.animateLayout && pie.activeWeightAnims === 0
          NumberAnimation { duration: 250; easing.type: Easing.InOutQuad; }
        }

        Behavior on angle {
          enabled: pie.animateLayout && pie.activeWeightAnims === 0
          NumberAnimation { duration: 250; easing.type: Easing.InOutQuad; }
        }

        Behavior on rotation {
          enabled: pie.animateLayout && pie.activeWeightAnims === 0
          NumberAnimation { duration: 250; easing.type: Easing.InOutQuad; }
        }
      }
    }
  }
}
