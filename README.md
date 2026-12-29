<p align="center">
  <img src="./assets/readme/hero.png" width="100%" alt="Live screenshot of ASCII Koi Wallpaper running in Metal on macOS with glowing ASCII serif clock, swimming koi, and side-floating fish name tags.">
</p>

<p align="center">
  <a href="https://github.com/esoteric-frog/ascii-koi-wallpaper/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/esoteric-frog/ascii-koi-wallpaper/ci.yml?branch=main&style=flat-square&label=tests&color=E8784F" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-0E2A32?style=flat-square&logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-5.10%20·%20Metal-E8784F?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10 and Metal">
  <a href="https://github.com/esoteric-frog/ascii-koi-wallpaper/releases/latest"><img src="https://img.shields.io/github/v/release/esoteric-frog/ascii-koi-wallpaper?style=flat-square&color=0E2A32&label=download" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/esoteric-frog/ascii-koi-wallpaper?style=flat-square&color=5A7D86" alt="MIT License"></a>
  <a href="https://github.com/pursurer/ascii-koi"><img src="https://img.shields.io/badge/based%20on-pursurer%2Fascii--koi-0E2A32?style=flat-square&logo=github&logoColor=white" alt="Based on pursurer/ascii-koi"></a>
</p>

<p align="center">
  <b>ASCII Koi Wallpaper turns your Mac desktop into a living Metal-rendered koi pond.</b><br>
  Click bare desktop to feed the fish, double-click any fish to name it, and control everything from the menu bar.<br>
  Built on <a href="https://github.com/pursurer/ascii-koi"><b>pursurer/ascii-koi</b></a> by <a href="https://github.com/pursurer"><b>pursurer</b></a> (MIT).
</p>

<p align="center">
  <a href="https://esoteric-frog.github.io/ascii-koi-wallpaper/"><img src="https://img.shields.io/badge/▶%20Try%20it%20in%20your%20browser-E8784F?style=for-the-badge" alt="Try it in your browser"></a>
</p>

---

## Credits

This project is built on top of [**pursurer/ascii-koi**](https://github.com/pursurer/ascii-koi) by [pursurer](https://github.com/pursurer) (MIT License). The original web koi simulation, ASCII glyph rendering, water palettes, and clock typography come from `pursurer/ascii-koi`; this repo ports the pond to native Swift + Metal for macOS desktop wallpaper use and adds the menu bar popover, Pond Studio, 10 pond species, 25 rare trophy visitors, and fish naming.

## Try it first

No Mac needed to preview the pond. Open the [**interactive try-it page**](https://esoteric-frog.github.io/ascii-koi-wallpaper/) in your browser to feed the koi, watch the caustics, and switch waters.

---

## Major features

### 1. Native Metal desktop wallpaper

The pond renders directly on the GPU behind your desktop icons on every connected display, with no WebKit process and minimal CPU usage.

- **Three water themes:** Switch instantly between **Pond** (deep teal), **Black** (obsidian ink), and **Light** (warm parchment). Your real macOS desktop color is matched automatically so the menu bar tints cleanly, and your original wallpaper is restored on Quit.
- **Smart power saving:** Automatically pauses rendering whenever windows cover the desktop or the screen locks. Enable **Low power** to keep the pond still until you click to feed.
- **Interactive feeding & side-floating name tags:** Click bare desktop to drop food pellets and ripples. Double-click any fish to name or rename it; name tags float cleanly beside each fish without covering its body.

### 2. Native macOS menu bar popover

Click the monochrome koi icon in your menu bar to control every pond setting without opening a full settings window.

<p align="center">
  <img src="./assets/readme/menubar-popover.png" width="338" alt="Screenshot of the Koi Wallpaper menu bar popover showing Pond, Black, and Light water swatches, Browsing mode and Low power tiles, Fish names, Motion, Swim after click controls, Open at login, Reload, and Quit.">
</p>

- **Visual water swatches:** Preview and switch between **Pond**, **Black**, and **Light** water (`⌘1`–`⌘3`).
- **Browsing mode (`⌘B`):** Bring the pond above desktop icons when you want to click and feed anywhere directly.
- **Low power & motion controls:** Choose **15 / 30 / 60 fps**, toggle **Low power** (still until clicked), and set how long fish swim after a click (**Covered**, **20 s**, or **60 s**).
- **Name tag display:** Toggle fish names between **Always**, **Hover**, and **Off**.
- **Open at login:** Native `SMAppService` toggle plus quick **Reload** (`⌘R`) and **Quit** (`⌘Q`) actions (also available on right-click).

### 3. Pond Studio: 10 species & custom fish designer

Open **Pond Studio** (`⌘,`) to design custom fish with a live Metal preview, manage named fish, and browse your rare catch collection.

<p align="center">
  <img src="./assets/readme/pond-studio.png" width="560" alt="Screenshot of Pond Studio showing a live Metal preview of a Kohaku koi, Designer, Named Fish, and Rare Collection tabs, species picker, shape and motion sliders, fin length, barbels toggle, and markings and palette controls.">
</p>

- **10 pond species:** Classic Koi, Fantail Goldfish, Minnow, Loach, Catfish, Pond Turtle, Freshwater Ray, Axolotl, Crayfish, and Pond Frog (with hop bursts and reactive darting).
- **Deep customization:** Tune length, body width, tail flare, swim speed, fin length (**Short / Standard / Flowing**), barbels, markings (**Kohaku, Sanke, Showa, Tancho, Calico, Striped, Solid**), and custom color harmonies, or hit **Randomize All**.
- **Multi-monitor roster:** Named and custom fish distribute uniquely across all connected displays so the same named fish never duplicates across screens. They swim from one screen to the next where the screens touch.
- **Tank & swim speed:** Move any fish out of the pond into the **Tank** and back, and set swim speed up to 18x.

### 4. Lily pads & frogs

Drop up to 12 lily pads for each screen from the menu bar. They spread over all your screens, with more on the bigger ones. About half of them bring a frog.

<p align="center">
  <img src="./assets/readme/lily-pads.gif" width="720" alt="A pond frog swims to a lily pad, leaps on, sits with its legs folded, and leaps back into the water while koi swim past.">
</p>

- **Frogs that hop:** Frogs swim to a free pad, leap on, sit for a while, then hop to another pad or leap back into the water. Frogs you design in Pond Studio do it too.
- **Remove one pad:** Click **Remove** in the menu bar popover. The pads turn red; click a pad to take it away, and click the water when you are done. **Pond Studio** can clear them all.

<p align="center">
  <img src="./assets/readme/lily-pad-menu.png" width="312" alt="The top of the menu bar popover with water swatches, Browsing mode, Low power, and the lily pad row: Drop a lily pad, 12 of 12, and a Remove button.">
</p>

### 5. 25 rare trophy visitors & cozy fish care

- **25 rare visitors:** Sparkling rare species visit the pond on an active-time schedule. Click a rare visitor to catch it, name it, and unlock it in your **Rare Collection** where you can toggle it in or out of your pond anytime.
- **Cozy hunger & care:** Named fish track wall-clock hunger and overfeeding plumpness in Pond Studio, and you can feed any named fish directly from the **Named Fish** tab.

---

## Install on macOS

Requires **macOS 14 (Sonoma) or later**.

### Option 1: One-line Terminal install (recommended)

Downloads the latest release, installs `Koi Wallpaper.app` into `/Applications`, clears the macOS quarantine attribute, and launches the app:

```bash
curl -fsSL https://raw.githubusercontent.com/esoteric-frog/ascii-koi-wallpaper/main/install.sh | bash
```

### Option 2: Download from Releases

1. Download `Koi-Wallpaper.zip` from [**Releases**](https://github.com/esoteric-frog/ascii-koi-wallpaper/releases/latest).
2. Unzip it and drag **`Koi Wallpaper.app`** into `/Applications`.
3. Because the app is ad-hoc signed (no paid Apple Developer ID), clear the quarantine flag once before opening:

```bash
xattr -dr com.apple.quarantine "/Applications/Koi Wallpaper.app"
open "/Applications/Koi Wallpaper.app"
```

### Option 3: Build from source

Requires only Xcode Command Line Tools (`xcode-select --install`) and `librsvg` (`brew install librsvg`). No Xcode required.

```bash
git clone https://github.com/esoteric-frog/ascii-koi-wallpaper.git
cd ascii-koi-wallpaper
./app/build.sh
open "Koi Wallpaper.app"
```

## Controls & shortcuts

| Action | How |
| --- | --- |
| Feed the koi | Click bare desktop (or enable **Browsing mode** to click over icons) |
| Name or rename a fish | Double-click any fish |
| Drop or remove a lily pad | Click koi icon in menu bar -> **Drop a lily pad** or **Remove** |
| Catch a rare visitor | Click a sparkling rare visitor |
| Open Pond Studio | Click koi icon in menu bar -> **Pond Studio** (`⌘,`) |
| Switch water theme | `⌘1` Pond · `⌘2` Black · `⌘3` Light (when popover is open) |
| Toggle Browsing mode | `⌘B` (when popover is open) |
| Reload / Quit | `⌘R` / `⌘Q` (or right-click the menu bar icon) |

## Preferences (optional `defaults`)

```bash
# Crisp 2x retina canvas (default is 1x for the classic soft ASCII look)
defaults write local.koi-wallpaper dpr -float 2

# Hide the clock, day, and date (pond only)
defaults write local.koi-wallpaper noClock -bool true
```

## License

MIT License. See [LICENSE](LICENSE) and upstream [LICENSE-ascii-koi.txt](LICENSE-ascii-koi.txt).

<p align="center">
  <img src="./assets/readme/footer.svg" width="100%" alt="ASCII Koi Wallpaper footer based on pursurer/ascii-koi.">
</p>
