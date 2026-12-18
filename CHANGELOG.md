# Changelog

All notable changes to **Lunar** are documented in this file.

## [0.2.2] - 2026-12-18

- **Universal Workspace Undo & Redo (`⌘Z` / `⇧⌘Z`):** Added a persistent SQLite undo/redo stack in `lunar-core` (`begin_undo_group`, `end_undo_group`, `get_undo_state`, `undo`, `redo`) with `WorkspaceUndoController` routing cleanly between native text editors, modal windows, study sessions, and workspace edits (deck/card CRUD, renames, chapter edits, bulk transfers, and imports).
- **Guided Deck Import & Pre-Import Preview:** Added `DeckImportSheet`, `DeckImportViewModel`, and `preview_import` / `lunar_store_preview_apkg` so importing from the File menu or Library previews detected deck title, description, category, card/duplicate counts, chapters, layers, and tags before import; declared `net.daringfireball.markdown` UTType in `Info.plist`.
- **Subject-Grouped Library & Drag-and-Drop Reordering:** Grouped Library decks into canonicalized `SubjectSection` blocks with live drag-and-drop reordering of decks within or across subjects and reordering of subject sections (`LibraryDragController`, `UnifiedLibraryDropDelegate`, `Esc` cancel).
- **Multi-Card Drag-and-Drop & Chapter Management:** Added multi-card drag payloads and drop reordering within/across chapters in Deck Detail, long-press multi-select, inline chapter creation from the empty state, and atomic chapter deletion with undo support.
- **Interactive Tactile Switches & Surface Polish:** Upgraded toggle switches with click/drag interaction math (`LunarSwitchMetrics`, `LunarSwitchDragMath`) respecting `lunarHapticsEnabled`, refined 1pt hairline borders and ambient elevation on surface cards, and polished Analytics, Card Inspector, and Deck Editor layouts.

---

## [0.2.1] - 2026-12-18

- **Search & Focus Dismissal:** Added `SearchFocusController` (native AppKit click-away monitor), `LunarGlassSearchField`, and `.lunarToolbarSearchable` so toolbar and inline search fields dismiss cleanly on outside click, `Esc`, or navigation without disturbing form fields, with `⌘F` focus support.
- **Expanded Math Symbol Palette:** Expanded the card editor LaTeX symbol popover from 53 templates (5 categories) to 176 atomic symbols across 8 categories with Italian and English names.
- **Deck-Scoped Import & Export:** Opening Import/Export from a deck now locks the sheet to that deck (`lockedDeckId`), while global menu and Settings entry points keep full deck selection and new-deck creation.
- **Complete Italian & English Localization:** Localized remaining UI strings across Analytics, Card Stats Inspector, Card Editor, Deck Detail alerts/rename sheets, Transfer Cards, 2D Grapher & snap point labels, Study Session empty state & SM-2 interval predictions, Pomodoro status item accessibility, and locale-aware date formatting.
- **Navigation & Layout Polish:** Added a toolbar back chevron in Deck Detail, respected `Reduce Motion` on multi-select transitions, disabled card drag while in multi-select mode, added animated `HorizontalFillCapsule` mastery bars, and stabilized Library tile and Sidebar row text layout.

---

## [0.2.0] - 2026-12-17

### Architecture & Core
- **Embedded Rust + SQLite Core:** Replaced the external Go HTTP daemon with an in-process Rust static library (`liblunar_core.a`) linked via C-FFI (`CLunarCore`), removing localhost port binding and child-process management. Added `concept_maps` SQLite schema support for upcoming visual mapping tools.

### Design & Study Experience
- **Native Liquid Glass Redesign:** Introduced adaptive Dark Slate and Warm Paper palettes paired with `New York` (18px) flashcard typography, offline KaTeX math rendering, `Editorial Unfold` card reveal, `Swift Glass Crossfade` transitions, Swiss Mechanical press feedback, and trackpad haptics.
- **Multi-Discipline Study & Drag-and-Drop:** Added discipline presets (Law, Mathematics, Economics, Medicine, History, Computer Science, Languages, and custom subjects), a cleaner Deck Editor dialog, reliable single/multi-selection, and native drag-and-drop for decks, chapters, cards, and sidebar transfers.
- **Italian & English Localization:** Added full Italian and English UI translations, `.lproj` bundle metadata, live macOS menu bar localization (`NativeMenuLocalizer`), and localized context menus.
- **Studio Stereo Acoustics:** Reworked `AudioCueManager` to 48 kHz stereo `AVAudioEngine` synthesis with 3-voice polyphony, organic acoustic envelopes, and sound preview buttons in Settings.
- **Optional Modules:** Moved the 2D Grapher & CAS into an optional toggleable module under Plugins; removed Gauntlet mode.

---

## [0.1.1] - 2026-11-18

### 2D Grapher
- **Interactive parameter sliders:** Undefined coefficients like `a` or `m` automatically generate live sliders with an inline `⋯` settings menu (`Natural`, `Integers`, `Step 2`, custom `Step`, and `Range` bounds).
- **2D inequalities & domain restrictions:** Plot shaded regions (`y <= x + 2`, `x^2 + y^2 < 9`, or word forms like `leq`, `less than`) with solid/dashed boundaries, and restrict curves or inequalities with `{...}` intervals (e.g. `y = x^2 {-2 <= x <= 2}`).
- **Root & intersection snapping:** Hover or click intercepts, curve-to-axis intersections, and multi-curve intersection points to pin exact coordinates on the canvas.
- **Function & symbol palette (`ƒx`):** Open the zero-lag palette on the top-right graph bar to insert constants (`π`, `e`, `φ`), inequalities, domain blocks, powers/roots (`|x|`, `ⁿ√`), logarithms (`ln`, `log₁₀`, `log_b(x)`), and trig/hyperbolic functions directly at the cursor.
- **Subscript & superscript formatting:** `^` powers and `log_b(x)` subscript bases render visually inline while keeping plain-text math copyable.
- **Region selection & PNG/JPEG export:** Click `Select` to drag a crop box (`Esc` clears/unlocks), `Copy` to place crisp high-DPI PNG images on the clipboard, or `Export` to save PNG/JPEG files.
- **Smoother equation editing:** Debounced equation parsing prevents slider re-layout lag while typing fast.

### Study, Cards & Backups
- **Study Undo (`⌘Z`):** Step backward through SM-2 ratings and Gauntlet survival turns without losing card history, including from the session-complete screen.
- **Full SQLite backup & Anki `.apkg` import:** Export and restore complete `.db` snapshots (`merge` or `replace` mode) and import standard `.apkg` decks from Settings -> Backup & Restore.
- **Interleaved card attachments:** Paste multiple clipboard images inline alongside text and LaTeX (`Image 1`, `Image 2`, ...), preserve exact visual order across preview/save, and fix editor preview layout jitter.

---

## [0.1.0] - 2026-11-16

Initial public macOS release of Lunar: local-first spaced-repetition flashcards (`Today`, `Library`, `Deck`, `Gauntlet`, `Analytics`), progressive step hints, offline KaTeX LaTeX rendering, foundational 2D grapher + CAS (`diff`, `integrate`, `solve`), and a menu-bar Pomodoro timer backed by the `lunar-core` Go SQLite daemon.
