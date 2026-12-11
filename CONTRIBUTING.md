# Contributing to ASCII Koi Wallpaper

Contributions are welcome.

## Local setup

Requires macOS 14+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
cd native
swift build -c release --product KoiWallpaper
swift run -c release KoiChecks
```

To build the `.app` bundle (requires `librsvg` via `brew install librsvg`):

```bash
./app/build.sh
```

## Guidelines

1. Keep changes focused and small.
2. Run `swift run -c release KoiChecks` before opening a pull request.
3. Preserve upstream MIT attribution to `pursurer/ascii-koi`.
4. Do not commit local build artifacts (`Koi Wallpaper.app/`, `native/.build/`).
