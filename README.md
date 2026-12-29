# Alt Tab Wheel

An alt+tab window switching wheel made for KDE Plasma 6 😎. This is a vibecoded fork of [CircularAltTab-KWin](https://github.com/lubdhak7414/CircularAltTab-KWin) by Safwan Usaid Lubdhak (originally based on [PieTabSwitcher-KWin](https://github.com/Riflio/PieTabSwitcher-KWin) by Pavel K). Credits for the original idea go to them. I used Gemini Neon for this project. 

## Screenshots

![Alt Tab Wheel Preview 1](screenshots/Alt%20Tab%20Wheel%20Preview%201.jpg)
![Alt Tab Wheel Preview 2](screenshots/Alt%20Tab%20Wheel%20Preview%202.jpg)
![Alt Tab Wheel Preview 3](screenshots/Alt%20Tab%20Wheel%20Preview%203.jpg)

## Features

- All windows show up in one big wheel and are sorted clockwise (rather than 2 separate ones in the original repo)
- Cool animations, little moving colored glowing ball or on the inside or an inner glow. Windows can shoot out or squish when closed.
- Windows get colored outlines according to their icon.
- Customizable. Size, animations, coloring, text can all be customized.
- Captions show the program name and the tab/subtitle name (for instance: Dolphin / Home)

### Mouse controls

- Hover over a thumbnail and release alt to activate.
- Right click over a window to close it.
- Left click a window to activate it.

### Keyboard controls

While holding down alt:

- Press Q to minimize a window.
- Press W to close a window.
- Move around with the arrow keys.
- Close with Esc.

## Installation

*Everything below here is written by Gemini Neon*

### 1. Install dependency

Requires `qt6-5compat` for opacity mask rendering:

```bash
# Arch / CachyOS
sudo pacman -S qt6-5compat

# Fedora
sudo dnf install qt6-qt5compat

# Ubuntu / Debian
sudo apt install qt6-5compat-dev
```

### 2. Clone and install

**Option A — Symlink (recommended if you want to edit `variables.txt` or `git pull` updates):**

```bash
git clone https://github.com/michelklaasen/alt-tab-wheel.git
mkdir -p ~/.local/share/kwin/tabbox
ln -sfn "$(pwd)/alt-tab-wheel" ~/.local/share/kwin/tabbox/alttabwheel
```

**Option B — Install via `kpackagetool6`:**

```bash
git clone https://github.com/michelklaasen/alt-tab-wheel.git
kpackagetool6 --type KWin/WindowSwitcher --install ./alt-tab-wheel
```

### 3. Enable in KDE

Open **System Settings → Window Management → Task Switcher** and select **Alt Tab Wheel**.

*(Tip: after editing `variables.txt`, switch to another task switcher and back in System Settings—or log out and back in—to reload your changes.)*

## Configuration

All settings live in [variables.txt](variables.txt) in the project root (keep the `var <name> = <value>;` syntax):

| Section | Variables | What it controls |
| :--- | :--- | :--- |
| **Background** | `background_color`, `background_opacity`, `background_outline` | Wheel & center disc color, opacity, and optional outer border width |
| **Text** | `font_size_title`, `font_size_caption`, `font_spacing` | Program title size, subtitle/tab size, and spacing between them |
| **Position** | `center_on_screen` | `true` centers on the active screen; `false` opens around the mouse cursor |
| **Size** | `inner_circle_size`, `outer_ring_size`, `size_mode`, `grow_minimum_size`, `grow_maximum_size`, `grow_amount`, `selected_thumbnail_scale` | Inner hub radius, outer ring thickness, `"grow"` vs `"static"` sizing, and hovered slice pop-out scale |
| **Coloring** | `selected_outline_icon_color`, `selected_outline_default_color`, `application_glow_presets`, `glow_style`, `glow_animations`, `glow_animation_speed`, `glow_opacity`, `glow_size` | Icon-colored vs custom outline & pointer color, per-app hex overrides, and `"ball"` / `"ring"` / `"disabled"` inner glow |
| **Animations** | `closing_animation` | Closing animation style: `"pop"` (shoot outward), `"squish"` (crop inward), or `"off"` |

## License

GPLv3 — see [LICENSE](LICENSE).
