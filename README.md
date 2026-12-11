<p align="center">
  <img src="./assets/readme/hero.png" width="100%" alt="ASCII Koi Wallpaper running behind macOS desktop icons with a deep teal pond, serif clock, swimming koi with side-floating name tags, and a frosted-glass menu bar popover.">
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

This project is built on top of [**pursurer/ascii-koi**](https://github.com/pursurer/ascii-koi) by [pursurer](https://github.com/pursurer) (MIT License). The original web koi simulation, ASCII glyph rendering, water palettes, and clock typography come from `pursurer/ascii-koi`; this repo ports the pond to native Swift + Metal for macOS desktop wallpaper use and adds the menu bar popover, Pond Studio, rare visitors, and fish naming.

## Try it first

No Mac needed to preview the pond. Open the [**interactive try-it page**](https://esoteric-frog.github.io/ascii-koi-wallpaper/) in your browser to feed the koi, watch the caustics, and switch waters.

## Features

<p align="center">
  <img src="./assets/readme/features.svg" width="100%" alt="Three feature cards: Native Metal engine that pauses when covered or locked, Menu bar popover with water swatches and frame rate controls, and Pond Studio with 10 species and 25 rare trophy fish.">
</p>

- **Native Swift + Metal rendering:** Draws directly behind your desktop icons across every connected display with no WebKit process.
- **Smart power management:** Automatically pauses whenever windows cover the desktop or the screen locks, plus a one-click **Low power** mode (stays still until you click).
- **Menu bar popover:** Click the monochrome koi icon in the menu bar to switch between **Pond**, **Black**, and **Light** water, toggle **Browsing mode**, adjust frame rate (`15` / `30` / `60 fps`), set **Fish names** (`Always` / `Hover` / `Off`), or open **Pond Studio**.
- **Pond Studio & rare fish:** Customize 10 pond species (koi, fantail, minnow, loach, catfish, turtle, ray, axolotl, crayfish, frog), catch 25 rare visitors, and double-click any fish to give it a side-floating name tag.
- **Clean exit:** Temporarily matches your desktop picture to the water tone so the macOS menu bar tints cleanly, and restores your original wallpaper on Quit.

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
