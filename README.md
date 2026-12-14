<div align="center">

  <img src="./AirBattery/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" alt="AirBattery app icon" />

  <h1>AirBattery</h1>

  <p><b>Every battery you own, on the Mac you are using.</b></p>

  <p>
    iPhone, iPad, Apple Watch, AirPods and the Mac itself, with a menu bar icon,<br/>
    a Dock window and widgets that look native.
  </p>

  <p>
    <a href="https://github.com/wiggly-sheets/Air-Battery/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/wiggly-sheets/Air-Battery/ci.yml?branch=main&label=build" alt="Build status" /></a>
    <a href="https://github.com/wiggly-sheets/Air-Battery/blob/main/LICENSE"><img src="https://img.shields.io/github/license/wiggly-sheets/Air-Battery?color=blue" alt="License: AGPL-3.0" /></a>
    <a href="https://github.com/wiggly-sheets/Air-Battery/releases/latest"><img src="https://img.shields.io/github/v/release/wiggly-sheets/Air-Battery?label=latest&color=red" alt="Latest release" /></a>
    <a href="https://github.com/wiggly-sheets/Air-Battery/releases"><img src="https://img.shields.io/github/downloads/wiggly-sheets/Air-Battery/total?label=downloads&color=orange" alt="Total downloads" /></a>
  </p>

  <p>
    <a href="https://github.com/wiggly-sheets/Air-Battery/releases/latest"><b>Download</b></a>
    &nbsp;·&nbsp;
    <a href="#installation">Install guide</a>
    &nbsp;·&nbsp;
    <a href="#build-from-source">Build from source</a>
    &nbsp;·&nbsp;
    <a href="CHANGELOG.md">Changelog</a>
  </p>

</div>

---

AirBattery reads the battery level of devices around your Mac and shows it where you already look: the menu bar, the Dock, and widgets. It needs no configuration, and discovers devices through the Nearbility engine on its own.

> [!NOTE]
> This build is signed "Sign to Run Locally" under a free personal Apple Developer account and is not notarized. Auto-updates are disabled, so check this repository for new releases.

## Where this build comes from

This repository is a fork of [Callie's patch](https://github.com/callieskye/Air-Battery), which is itself a patched fork of the original [AirBattery](https://github.com/lihaoyun6/AirBattery) by lihaoyun6. The history is kept intact, so the split below is exactly what each layer adds.

### Taken from Callie's patch

Everything below was already in the fork this one started from, and is not our work:

- The crash that could quit the app or keep it from launching, especially after waking from sleep
- Duplicate rows for the same Bluetooth accessory
- iPhone, iPad and Apple Watch batteries only refreshing while the dropdown was open
- Low-battery and fully-charged notifications silently never arriving
- AirPods Pro 2 and other BLE-only accessories disappearing on macOS Sequoia
- The hover row for pinned devices collapsing to a one-character column
- A pinned menu bar device keeping the generic Bluetooth placeholder after its type resolved
- "Battery Level (Low to High)" sorting a device by the level of the device reporting it
- The Settings sidebar being resizable when the window is a fixed size
- Per-device alert muting, the Low Power Mode toggle, "always show earbuds separately", Copy Device ID, a white widget background, the pinned battery bar, and the sort-order picker
- The move from macOS 11 to macOS 14, with `NavigationSplitView`, the two-value `onChange`, and current IOKit constants

### Added by this fork

- **Menu bar time remaining and time to full** for the built-in Mac battery, each with its own toggle, plus left, right, top and bottom placement and a compact `2h15m` or long `2 hours 15 minutes` format
- **Percentage-only menu bar style** that hides the battery outline
- **Custom menu bar dropdown** instead of the system popover chrome, with a smaller corner radius and a Liquid Glass background on macOS 26 and later
- **A native Settings window** with no toolbar flash, and a status item that no longer trips an AppKit layout warning at launch
- **A Low Power Mode toggle that works**, running `pmset` through a narrowly scoped `sudoers` rule so a second toggle no longer asks for a password
- **Orange battery indicator** in Low Power Mode
- **Dropdown closes on a click outside it**, the way a native menu does
- **Signed and packaged releases**: one disk image per architecture, `checksums.txt`, a GitHub Actions release workflow, and a Homebrew cask

## Installation

### System requirements

- macOS 14.0 or later on Apple silicon or Intel

### Homebrew

```bash
brew tap wiggly-sheets/homebrew-tap
brew trust wiggly-sheets/homebrew-tap
brew install --cask air-battery
```

### Direct download

Grab `AirBattery-<version>-arm64.dmg` or `AirBattery-<version>-x86_64.dmg` from [Releases](https://github.com/wiggly-sheets/Air-Battery/releases), and check it against `checksums.txt`.

### Uninstall

The optional Low Power Mode toggle installs one rule outside the app bundle. Remove it with:

```bash
sudo rm /etc/sudoers.d/airbattery
```

## Updating

`brew upgrade --cask air-battery` installs the latest release over the old one. A manual install is
a swap: download the new disk image, drag AirBattery to Applications and choose **Replace**. Settings
live in `UserDefaults` outside the app, so they survive the update. The scoped sudoers rule stays in
place, so Low Power Mode keeps working after an update.

## Usage

- AirBattery starts on both the Dock and the menu bar, or only one of them, as configured
- It finds every device the **Nearbility Engine** supports without manual setup
- Click the Dock icon, the menu bar icon, or a widget to read the batteries
- **Nearcast** shows the batteries of other Macs and their peripherals on the same network
- The menu bar icon can be a live battery gauge, a percentage, or a percentage alone
- Devices can be hidden from the Dock and menu bar lists, and unhidden at any time
- Pinned devices can show a battery bar instead of a plain percentage (Settings → Display)
- Devices sort by name or by battery level (Settings → Display → Sorting)
- The Mac's own battery can show time remaining, time to full, or both, in any edge of the icon (Settings → Display → Menu Bar)
- AirPods-style devices can always show Case, Left and Right separately (Settings → Nearbility)

## Q&A

**1. Why is my iPhone / iPad / Apple Watch not showing up?**
> Make sure the device has trusted this Mac ***(and has connected over a data cable at least once while AirBattery was running to pair)***, then keep it on the same network as the Mac.

**2. Does my Apple Watch need to be pre-connected?**
> No. When AirBattery finds a paired iPhone over Wi-Fi or USB it reads the battery of the Watch paired with it. An iPhone found over Bluetooth cannot report the Watch.

**3. Why do some device names have a ⚠️ symbol?**
> The device has not updated its battery information for more than ten minutes, so it may be offline or powered off.

**4. My iPhone is not on Wi-Fi. Can I still get its battery?**
> Enable **`iPhone / iPad(Cellular) over BT`** in the settings and keep Bluetooth on the device. Cellular iPhone and iPad only.

**5. Why does AirBattery need Bluetooth permission?**
> Bluetooth is how the app captures packets from nearby devices and parses their battery data. On macOS Sequoia and later the permission must be declared explicitly, or BLE-only accessories such as AirPods Pro 2 are not detected at all.

**6. I'm not getting low-battery notifications for a device.**
> Check that an alert is configured for the device and that it is not muted with the speaker icon next to it in the device list.

**7. Can I stop the AirPods case, left and right from merging into one row?**
> Yes. Turn on "Always show earbuds separately" in Settings → Nearbility to show all three as separate rows whatever their levels are.

**8. Why did the dropdown close when I clicked somewhere else?**
> That is deliberate since 1.6.8. It behaves like a native menu.

## Build from source

Requirements: Xcode 27 or later and the macOS 27 SDK for release builds.

```bash
make build                          # Debug app in Xcode's DerivedData
make test                           # changelog check
make app                            # arm64 and x86_64 Release bundles
make release-artifacts VERSION=1.6.9 # both disk images and checksums.txt
make verify VERSION=1.6.9           # version, architecture, bundles, signature
make release VERSION=1.6.9          # bump, test, build, verify, commit, tag
make install                        # host-architecture app into ~/Applications
make project                        # regenerate the Xcode project from project.yml (XcodeGen)
```

`AirBattery.xcodeproj` is generated from `project.yml` with XcodeGen. The generated project is committed, so normal builds need no extra tool. Edit the spec, run `make project`, and commit both. XcodeGen is required only to regenerate: `brew install xcodegen`.

`make release` never pushes. Push the branch and the tag yourself; the tag is what starts the release workflow.

## Releases

Each tag `vX.Y.Z` builds an arm64 and an x86_64 disk image, writes `checksums.txt`, and takes its notes from the matching `CHANGELOG.md` section. Signing stays ad-hoc.

## Credits and license

- Original app: [lihaoyun6/AirBattery](https://github.com/lihaoyun6/AirBattery)
- Patched fork this build came from: [callieskye/Air-Battery](https://github.com/callieskye/Air-Battery)
- License: [AGPL-3.0](LICENSE)
