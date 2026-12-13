# AirBattery design brief

## Archetype

AirBattery is a menu bar utility for macOS 14 and later. The app has three surfaces, and each surface follows the native pattern for that archetype:

1. A status item in the menu bar. Clicking the status item opens a popover panel (MenuBarPopoverWindow) anchored under the status item. The panel closes when the user clicks outside it or when focus moves to another window.
2. A Dock tile variant of the same popover (fromDock), shown when the user chooses to show AirBattery in the Dock.
3. A Settings window. Settings uses a manual NSWindow (SettingsWindowController) instead of the SwiftUI Settings scene. The reason is documented in ContentView.swift: for a no-WindowGroup LSUIElement app, Settings-scene command routing and window activation did not work reliably. The manual window keeps the documented behavior, and the standard Command-Comma shortcut now works through SwiftUI commands on the fallback Settings scene plus a matching NSMenuItem in the Dock menu.

A toolbar and a sidebar belong only to the Settings window. The popover is a panel, so it has no toolbar and no fake traffic-light buttons.

## Rules applied

- Popover top-bar buttons (About, Settings, Low Power, Refresh) are real buttons with tooltips (.help) and VoiceOver labels (.accessibilityLabel). They are keyboard-focusable.
- Every device-row action in the popover (set or edit battery alert, pin or unpin, copy name, copy ID, mute or unmute, hide) has a tooltip and a VoiceOver label. The same actions are available from a right-click context menu on each row, with Hide marked destructive. Nearcast rows expose the alert, pin, and copy actions the same way.
- Copying a device name, device ID, or Nearcast group ID no longer shows a modal confirmation alert. The copy happens immediately (optimistic UI). Validation alerts remain where input can be invalid, for example an invalid Nearcast group ID.
- Icon-only controls use SF Symbols, not custom image assets: bell.circle, bell.circle.fill, pin.circle, pin.circle.fill, eye.slash.circle, doc.on.clipboard.fill, sunglasses.fill. Settings sidebar items use Label(_:systemImage:) with gearshape, menubar.rectangle, dot.radiowaves.left.and.right, antenna.radiowaves.left.and.right, rectangle.grid.2x2, eye.slash, and hammer. Unused custom assets remain in the asset catalog and can be deleted in a later cleanup.
- No .light font weight anywhere. The Dock-tile percentage uses the system rounded bold font instead of a custom Helvetica font.
- The popover card uses an adaptive border (Color.primary at low opacity) instead of a fixed white gradient. Row hover corners use a 4pt radius, concentric with the surrounding card. PopoverBackground falls back to a solid window background color when Reduce Transparency is on. The popover has no animation, so Reduce Motion needs no gate.
- An empty popover (no discovered devices and no built-in battery) shows ContentUnavailableView with a battery symbol and a short description. When the Mac has a battery, the Mac row shows as before.
- Settings window title is "Settings". The window has a minimum size (600 by 440) and can grow taller; it no longer forces an exact size. The window sets no initial first responder, so no control is focused on open.
- The Settings Command-Comma shortcut is standard: SwiftUI commands replace the app-settings group with a "Settings..." item bound to Command-Comma, and the Dock menu item shows the same shortcut. The Dock menu also gains a separator and a "Quit AirBattery" item with Command-Q, so quitting stays reachable now that the fake close and quit traffic-light buttons are gone from the popover.
- Settings info buttons (SInfoButton) no longer open a modal sheet with an OK button. The tip text is the button tooltip (.help) and its VoiceOver label.
- The Appearance picker in Settings no longer uses a segmented control (segmented controls belong in toolbars and inspectors, not settings rows). The picker style is the default menu style.
- The blocklist remove control is a real button with a tooltip and a VoiceOver label, not a tap gesture on an image.
- The battery-alert editor uses default-design semibold title text (no rounded font), its Delete button uses the destructive button role, and its close button has a tooltip and a VoiceOver label.

## Intentional exceptions

- Dock tile colors (MultiBatteryView): the tile is artwork rendered over the Dock with its own light and dark background images. The fixed white and black strokes follow the user appearance choice through getDarkMode(), which honors the in-app Appearance picker. Semantic colors (.primary) would ignore that picker and change owner-requested behavior, so the palette stays. For the same reason the Appearance picker itself stays; only its segmented style was removed.
- Menu bar micro-labels (BatteryView): the above/below menu-bar labels use 9pt and 8pt text because the status item height is 21.5pt and the width calculations use those font sizes. Raising the sizes would clip text in the fixed-height status item. This is a space exception, not a general text size.
- Inside-fill percentage text (BatteryView): white text sits on the colored battery fill (or knocks out through destinationOut in the non-colorful style). White is an on-color label here, not a surface color.
- .blackWhite is an adaptive color asset (black in light appearance, white in dark appearance, verified in black_white.colorset), so it is kept.
- Battery-alert Delete is a one-click destructive button inside its own editor window, where Save, Delete, and Cancel are all visible choices. That context acts as the confirmation step. The button now uses the destructive role so its appearance and VoiceOver announcement match its effect.
- Manual device reordering in the popover (ManualDeviceReorder, onDrag/onDrop) is internal reordering only. Drag-out and ShareLink were left out because a battery list has no shareable payload.
- No @SceneStorage relaunch restore: a menu bar utility has no main window state worth restoring across launches.
- The first-change tip alert when switching showOn to Dock mode, and the Nearcast/BLE validation alerts, stay. They report a consequence or invalid input; they are not copy confirmations.

## Verification

- make build (Xcode Debug build).
- make test (Swift tests plus the changelog shape check).
- make selftest (installed app self-test, includes SF Symbol availability checks).
- Light and dark snapshots of the Settings window and the popover when Screen Recording permission for the terminal is available. Inactive-window captures do not count as reviewed.