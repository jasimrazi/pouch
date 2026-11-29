# Pouch

A native macOS menu bar clipboard history manager inspired by the Windows 11 clipboard flyout (`Win+V`).

## Features

- **Global Hotkey (`Cmd+Shift+V`)**: Opens a non-activating floating flyout near your mouse cursor without stealing focus from the active app.
- **Captures Text, Images, and Files**: Polls the system pasteboard every 0.5s, deduplicates repeated copies, ignores whitespace-only text, and caps images at ~20 MB.
- **Password Manager Privacy**: Skips items marked with `org.nspasteboard.ConcealedType` or `org.nspasteboard.TransientType` (enabled by default).
- **Persistent History & Pins**: Stores up to 25 unpinned items by default (configurable 10–100) in `~/Library/Application Support/Pouch/`. Pinned items stay on top and are never evicted.
- **Full Keyboard Navigation**:
  - `Up` / `Down`: Move selection
  - `Return`: Paste selected item
  - `Esc`: Close popup
  - `Delete` / `Backspace`: Remove selected item (or edit active search)
  - `Cmd+P`: Pin / unpin selected item
  - Type any text: Filter history live
- **App Exclusion List**: Disable the global hotkey in specific apps (by bundle ID, such as `com.google.Chrome`, `com.tinyspeck.slackmacgap`, or `notion.id`) so `Cmd+Shift+V` passes through as "Paste as Plain Text".

## Requirements

- macOS 14.0+ (Sonoma or later)
- Xcode 15+ (Swift 5.9+)

## Building and Running

1. Open `Pouch.xcodeproj` in Xcode.
2. Wait for Swift Package Manager to resolve the `KeyboardShortcuts` dependency.
3. Select the **Pouch** scheme and press **Cmd+R** to build and run.

Pouch runs as a menu-bar-only app (`LSUIElement = YES`) with no Dock icon. Look for the clipboard icon in your menu bar.

You can also run the unit test suite from Xcode (**Cmd+U**) or via Terminal:

```bash
xcodebuild test -project Pouch.xcodeproj -scheme Pouch -destination 'platform=macOS'
```

## Granting Accessibility Permission

To automatically paste the selected item into the active app using synthetic `Cmd+V` key events, Pouch requires **Accessibility** permission:

1. On first launch, macOS will prompt you to grant Accessibility access to Pouch.
2. If you dismissed the prompt or need to enable it later, open **System Settings → Privacy & Security → Accessibility** (or click **Open Accessibility Settings...** in Pouch's Settings window) and enable **Pouch**.
3. Without Accessibility permission, clicking or pressing Return on an item still copies it to the clipboard and shows a `"Copied. Press Cmd+V to paste"` notice so you can paste manually.

### Note on Rebuilding in Xcode

macOS tracks Accessibility permissions against an app's code signature (CDHash when ad-hoc signed). Each time you rebuild Pouch in Xcode, its signature changes, and macOS may silently stop honoring the previous Accessibility entry even if the toggle still looks enabled.

If auto-paste stops working after a rebuild:
1. Open **System Settings → Privacy & Security → Accessibility**.
2. Select **Pouch**, click the **−** button to remove the stale entry (or toggle it off and back on, or re-add the newly built `Pouch.app`).
3. Quit and relaunch Pouch if needed.
