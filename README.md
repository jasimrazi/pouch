<div align="center">
  <img src="Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="112" height="112" alt="Pouch app icon" />
  <h1>Pouch</h1>
  <p>A native macOS menu bar clipboard history manager inspired by the Windows 11 clipboard flyout (<code>Win+V</code>).</p>
</div>

---

## Features

- **Global Hotkey (`Cmd+Shift+V`)**: Opens a non-activating floating flyout near your mouse cursor (clamped to the current screen) without stealing focus from the active app. Fully customizable in Settings via `KeyboardShortcuts`.
- **Captures Text, Images, and Files**: Polls `NSPasteboard.general.changeCount` every `0.5s` for plain text, PNG/TIFF images (stored as PNGs up to 20 MB), and file URLs, recording the source app name and relative timestamp.
- **Smart Filtering & Deduplication**: Ignores empty or whitespace-only text, ignores self-writes made during paste-back, and moves duplicate copies back to the top instead of creating duplicates.
- **Password Manager Protection**: Skips entries tagged with `org.nspasteboard.ConcealedType` or `org.nspasteboard.TransientType` (enabled by default).
- **Persistent History & Pins**: Stores up to 25 unpinned items by default (configurable from 10 to 100) in `~/Library/Application Support/Pouch/history.json` with PNGs in `~/Library/Application Support/Pouch/images/`. Pinned items stay on top and are never evicted.
- **Windows 11–Style Flyout UI**: Rounded (`12pt`) translucent `.regularMaterial` panel (`360 × 480`) supporting Light and Dark Mode, text previews (up to 4 lines), scaled image thumbnails with pixel dimensions, file icons with paths, `"Clear all"` (keeps pinned items), and an empty state (`"Nothing copied yet"`).
- **Instant Auto-Paste (with Safe Fallback)**: Writes the selected item back to the clipboard in its original type, restores focus to the previous app, and posts a synthetic `Cmd+V` (`CGEvent`) after ~80 ms. If Accessibility permission is not yet granted, Pouch still copies the item, displays a `"Copied. Press Cmd+V to paste"` HUD, and shows an in-popup **Grant** banner.
- **App Exclusion List**: Disable the global shortcut in specific apps (by bundle ID, such as `com.google.Chrome`, `com.tinyspeck.slackmacgap`, or `notion.id`) so `Cmd+Shift+V` passes through cleanly (e.g., for "Paste as Plain Text").

---

## Keyboard & Mouse Controls

| Action | Shortcut / Gesture |
| --- | --- |
| Toggle clipboard popup | `Cmd+Shift+V` (default, customizable) |
| Move selection | `Up` / `Down` |
| Paste selected item | `Return` or click card |
| Pin / unpin selected item | `Cmd+P` or hover pin button |
| Delete selected item | `Delete` / `Backspace` or hover `×` button |
| Live search (text & filenames) | Start typing while popup is open (`Backspace` edits query) |
| Close popup | `Esc`, click outside, or switch apps |

---

## Menu Bar & Settings

Pouch runs as a menu-bar-only app (`LSUIElement = YES`) with no Dock icon. Click the clipboard icon in the menu bar for:

- **Open Clipboard History** — opens the popup near your cursor.
- **Clear History** — clears all unpinned items while preserving pinned items.
- **Settings...** — opens the Preferences window with:
  - **Global Shortcut** recorder (`KeyboardShortcuts.Recorder`)
  - **Unpinned History Limit** slider & stepper (`10`–`100` items)
  - **Password Manager Privacy** toggle (`Don't store text copied from password managers`, default ON)
  - **Launch at Login** toggle (`SMAppService.mainApp`)
  - **Accessibility Permission** status indicator & **Open Accessibility Settings...** button
  - **Disable Hotkey in These Apps** bundle ID list with manual input and a quick-add **Running Apps** menu

---

## Architecture & Key Components

| Component | Responsibility |
| --- | --- |
| [PouchApp.swift](PouchApp.swift) | `@main` `AppDelegate`, `NSStatusItem` menu bar setup, `Settings` window management, and service wiring |
| [Models/ClipboardItem.swift](Models/ClipboardItem.swift) | `Codable` item model (`id`, `type`, `text`, `imagePath`, `imageWidth`/`imageHeight`, `imageHash`, `fileURLs`, `timestamp`, `isPinned`, `sourceAppName`) |
| [Models/AppSettings.swift](Models/AppSettings.swift) | `@Observable` `UserDefaults`-backed preferences (`historyLimit`, `ignorePasswordManagers`, `excludedBundleIDs`) |
| [Services/ClipboardMonitor.swift](Services/ClipboardMonitor.swift) | `0.5s` pasteboard polling, concealed/transient type filtering, self-write tracking, and file/image/text extraction |
| [Services/ClipboardStore.swift](Services/ClipboardStore.swift) | JSON & PNG persistence, SHA-256 image deduplication, pin ordering, unpinned eviction, and search filtering |
| [Services/HotkeyManager.swift](Services/HotkeyManager.swift) | Global shortcut registration via `KeyboardShortcuts` and `NSWorkspace` active-app observation for excluded bundle IDs |
| [Services/PasteService.swift](Services/PasteService.swift) | Pasteboard write-back, app reactivation, synthetic `Cmd+V` `CGEvent` posting, Accessibility checks, and fallback HUD notice |
| [UI/PopupPanel.swift](UI/PopupPanel.swift) & [UI/PopupPanelController.swift](UI/PopupPanelController.swift) | `.nonactivatingPanel` `NSPanel` subclass (`canBecomeKey = true`), cursor-clamped positioning, auto-dismiss monitors, and keyboard routing |
| [UI/PopupView.swift](UI/PopupView.swift) & [UI/ClipboardCardView.swift](UI/ClipboardCardView.swift) | Windows 11 flyout layout, live search bar, card previews, hover actions, relative timestamps, and Accessibility banner |
| [UI/SettingsView.swift](UI/SettingsView.swift) | SwiftUI Preferences form for shortcuts, history size, privacy, startup, Accessibility, and app exclusions |

---

## Requirements

- macOS 14.0+ (Sonoma or later)
- Xcode 15+ (Swift 5.9+)
- Dependency: [`KeyboardShortcuts`](https://github.com/sindresorhus/KeyboardShortcuts) (Swift Package Manager)

---

## Building, Installing, and Testing

### Run from Xcode
1. Open `Pouch.xcodeproj` in Xcode.
2. Wait for Swift Package Manager to resolve `KeyboardShortcuts`.
3. Select the **Pouch** scheme and press **Cmd+R**.

### Build & Install to `/Applications`
```bash
xcodebuild -project Pouch.xcodeproj -scheme Pouch -configuration Release -destination 'platform=macOS' build
```
Copy the resulting `Pouch.app` from `DerivedData/.../Build/Products/Release/Pouch.app` into `/Applications` to run Pouch standalone without Xcode.

### Run Unit Tests
Press **Cmd+U** in Xcode or run:
```bash
xcodebuild test -project Pouch.xcodeproj -scheme Pouch -destination 'platform=macOS'
```

---

## Granting Accessibility Permission

To automatically paste items into the active app with synthetic `Cmd+V` events, Pouch needs **Accessibility** access:

1. On first launch (or via the **Grant** button in the popup / **Settings...**), macOS prompts you for Accessibility permission.
2. Open **System Settings → Privacy & Security → Accessibility** and enable **Pouch**.
3. Without Accessibility permission, selecting an item still copies it to the clipboard and shows `"Copied. Press Cmd+V to paste"`.

### Note on Rebuilding in Xcode
macOS ties Accessibility permissions to the app binary's code signature (`cdhash` when ad-hoc signed). Rebuilding Pouch changes that signature, so macOS may keep showing **Pouch** toggled ON in System Settings while rejecting auto-paste.

To fix this after a rebuild:
1. Open **System Settings → Privacy & Security → Accessibility**, select **Pouch**, and click **−** to remove the stale entry *(or run `tccutil reset Accessibility com.pouch.Pouch`)*.
2. Relaunch Pouch and grant permission again (or sign with an **Apple Development** certificate in Xcode under **Signing & Capabilities** so the signature persists across rebuilds).
