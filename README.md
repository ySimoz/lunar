<p align="center">
  <a href="#features">
    <img src="docs/assets/lunar-hero.svg" alt="Lunar — Flashcards, spaced repetition, and focus on macOS" width="100%" />
  </a>
</p>

Lunar is a local-first macOS study workspace for active recall, spaced repetition, and distraction-free focus across any subject—law, medicine, languages, economics, humanities, or sciences. Built natively in SwiftUI atop an embedded Rust SQLite engine, it opens fast, works offline, and stores your library on your Mac.

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#install">Install</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

---

<p align="center">
  <img src="docs/assets/screen-deck.png" alt="Lunar deck view displaying Law chapters, flat card rows, and due filters in Dark Slate" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/screen-study.png" alt="Lunar distraction-free study stage with New York 18px serif card typography and Liquid Glass dock" width="100%" />
</p>

<details>
<summary>More screenshots: Today hub and optional 2D Grapher module</summary>

<p align="center">
  <img src="docs/assets/screen-today.png" alt="Lunar Today hub with summary metrics and multi-discipline due decks" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/screen-grapher.png" alt="Lunar optional 2D Grapher and CAS module enabled under Plugins" width="100%" />
</p>

</details>

---

## Features

- **Spaced repetition (`SM-2`):** Tracks cards due today, schedules intervals (`Again`, `Hard`, `Good`, `Easy`), restores interrupted sessions after relaunch, and lets you undo (`⌘Z`) mid-session.
- **Progressive hints & rich cards:** Break complex topics into ordered hint steps before revealing the answer, paste interleaved clipboard images alongside notes, and optionally render LaTeX offline with `KaTeX`.
- **Multi-discipline organization:** Create decks for Law, Medicine, Economics, Languages, History, Computer Science, Mathematics, or custom subjects; group cards by chapter; reorder chapters, cards, and decks via drag-and-drop.
- **Native macOS design & localization:** Adapts to Dark Slate and Warm Paper appearances, sets `New York` serif (18px) for comfortable long-form reading, speaks English and Italian (including system menus), responds with subtle trackpad haptics, and plays synthesized stereo acoustic cues.
- **Focus timer & backups:** Run Pomodoro sessions from the sidebar or macOS menu bar, import Anki `.apkg` / JSON / Markdown / TSV decks, and back up or restore full `.db` snapshots.
- **Optional modules:** Keep the workspace minimal by default, or enable optional tools such as the 2D Grapher & symbolic solver from **Plugins** when your coursework calls for them.

---

## Install

### Download `v0.2.0`

Download `Lunar-0.2.0-macos.zip` from [GitHub Releases](https://github.com/ySimoz/lunar/releases/latest), unzip it, and drag `Lunar.app` to Applications.

> [!NOTE]
> Release bundles are ad-hoc signed. On first launch, right-click `Lunar.app` and choose **Open** if macOS prompts about an unidentified developer.

### Build from source

Requires **macOS 14+**, **Xcode Command Line Tools (Swift 6)**, and **Rust 1.80+**.

```bash
git clone https://github.com/ySimoz/lunar.git
cd lunar

# Build an isolated debug bundle (uses ~/Library/Application Support/Lunar-Debug/lunar.db)
./scripts/build_debug.sh
open "build/debug/Lunar Debug.app"

# Or build a distributable release bundle + .zip
./scripts/build_release.sh --zip
open build/release/Lunar.app
```

---

## Architecture

Lunar runs inside a single macOS process. `LunarApp` links directly against the compiled Rust static library `liblunar_core.a` through the `CLunarCore` C module (`lunar_store_*` FFI functions)—no background server, no open ports, and zero inter-process overhead.

<p align="center">
  <img src="docs/assets/lunar-arch.svg" alt="Lunar single-process architecture: SwiftUI Lunar.app statically linked over CLunarCore C-FFI to the Rust static library and SQLite" width="100%" />
</p>

### Stack

| Layer | Technology | Responsibility |
| :--- | :--- | :--- |
| **Desktop UI** | Swift 6, SwiftUI, AppKit (`macOS 14+`) | Navigation shell, Study stage, native EN/IT menus, Pomodoro status item |
| **Typesetting & Audio** | `WKWebView` + `KaTeX`, `AVAudioEngine` | Offline formula rendering, interleaved image cards, 48 kHz stereo cues |
| **Optional Modules** | Toggleable SwiftUI plugins | Opt-in study tools (2D Grapher & CAS; foundation ready for concept maps) |
| **FFI Bridge** | `CLunarCore` (`lunar_core.h`) | C-ABI bridge passing UTF-8 JSON payloads and raw binary backup buffers |
| **Core Engine** | Rust (`lunar_core` staticlib) | SM-2 scheduling, mastery stats, `.apkg` / Markdown / JSON I/O, schema CRUD |
| **Storage** | Bundled SQLite3 (`rusqlite`) | Local storage with foreign-key cascades, undo logs, and `concept_maps` table |

### Repository Layout

```text
lunar/
├── LunarApp/             Swift 6 package (UI, ViewModels, KaTeX, Plugins, Audio, CLunarCore)
├── rust-core/            Rust staticlib crate (SM-2, SQLite store, stats, C-FFI exports)
├── scripts/              App icon generation, debug/release bundling, codesigning
└── .github/workflows/    macOS 15 CI: cargo test, swift test, release .zip packaging
```

### Build Modes & CI

| Mode | Command | Bundle ID | Database Path |
| :--- | :--- | :--- | :--- |
| **Debug** | `./scripts/build_debug.sh` | `com.lunar.macos.debug` | `~/Library/Application Support/Lunar-Debug/lunar.db` |
| **Release** | `./scripts/build_release.sh --zip` | `com.lunar.macos` | `~/Library/Application Support/Lunar/lunar.db` |

Run both test suites locally before tagging a release:

```bash
cd rust-core && MACOSX_DEPLOYMENT_TARGET=14.0 cargo test && cargo build --release
cd ../LunarApp && swift test
```

[`.github/workflows/release.yml`](.github/workflows/release.yml) runs `cargo test`, `swift test`, builds `Lunar-<version>-macos.zip` + `.sha256` on `macos-15`, and publishes a GitHub Release automatically whenever a `v*` tag is pushed.
