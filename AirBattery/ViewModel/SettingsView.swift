//
//  SettingsView.swift
//  AirBattery
//
//  Created by apple on 2023/9/7.
//

import SwiftUI
import ServiceManagement
import WidgetKit
import AppKit

// Real macOS "liquid glass" sidebar material (the same NSVisualEffectView Finder/Notes/Mail
// use for their sidebars), wrapped for SwiftUI. blendingMode is .withinWindow on purpose, not
// .behindWindow - that blurs against the window's own solid background instead of the desktop
// behind it, so this gives the frosted-glass look without reintroducing the wallpaper
// bleed-through bug from earlier (that happened because the window itself was translucent;
// here the window stays fully opaque and only this material's own blur/tint is visible).
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .withinWindow
    // Every built-in material bakes in its own white/light tint on top of the blur, which is
    // why swapping materials alone plateaued - none of them get see-through enough on their
    // own. Dialing the whole view's alpha down lets more of whatever's actually behind the
    // window show through underneath that tint, on top of the blur still being real. 1.0 is
    // the old fully-opaque-material behavior; lower is more transparent.
    var alpha: CGFloat = 1.0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.alphaValue = alpha
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.alphaValue = alpha
    }
}

struct SettingsView: View {
    @State private var selectedItem: String? = "General"
    @AppStorage("showDebug") var showDebug: Bool = false

    // Plain sidebar + detail split instead of NavigationSplitView. The split view always
    // installs an NSToolbar for its sidebar toggle, even after the toggle is hidden, and
    // clearing that toolbar after layout caused it to flash in and out. A fixed HStack has
    // no toolbar at all and matches the native Settings look.
    var body: some View {
        HStack(spacing: 0) {
            List(selection: $selectedItem) {
                Label("General", systemImage: "gearshape").tag("General")
                Label("Menu Bar & Dock", systemImage: "menubar.rectangle").tag("Display")
                Label("Nearbility", systemImage: "dot.radiowaves.left.and.right").tag("Nearbility")
                Label("Nearcast", systemImage: "antenna.radiowaves.left.and.right").tag("Nearcast")
                Label("Widget", systemImage: "rectangle.grid.2x2").tag("Widget")
                Label("Blocklist", systemImage: "eye.slash").tag("Blocklist")
                if showDebug {
                    Label("Debug", systemImage: "hammer").tag("Debug")
                }
            }
            .listStyle(.sidebar)
            .padding(.top, 4)
            .frame(width: 175)
            Divider()
            // Only Menu Bar & Dock (DisplayView) gets wrapped in a ScrollView - it's the
            // one tab whose content is taller than the fixed 440pt window, and that was
            // rendering partially scrolled/cut off until nudged. Every other tab fits fine
            // as-is, so wrapping them too just introduced an unwanted, unnecessary scroll.
            Group {
                switch selectedItem {
                case "General": GeneralView()
                case "Display": ScrollView { DisplayView() }
                case "Nearbility": NearbilityView()
                case "Nearcast": NearcastView()
                case "Widget": WidgetView()
                case "Blocklist": BlacklistView()
                case "Debug": DebugView(selectedItem: $selectedItem)
                default: GeneralView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 600, minHeight: 440)
    }
}

struct GeneralView: View {
    @AppStorage("showOn") var showOn = "sbar"
    @AppStorage("launchAtLogin") var launchAtLogin = false
    @AppStorage("showDebug") var showDebug: Bool = false
    // New: low battery notifications, off by default. See checkLowBattery() in
    // AirBatteryModel.swift for where these are actually read and acted on.
    @AppStorage("lowBatteryAlert") var lowBatteryAlert = false
    @AppStorage("lowBatteryThreshold") var lowBatteryThreshold = 20
    @State private var debugCount: Int = 0
    @State private var cltInstalled: Bool = false
    // New: Mac battery health / cycle count display. InternalBattery.swift already computes
    // these (health, cycleCount) from the AppleSmartBattery IORegistry entry for the charge-
    // limit-inflation fix earlier - this just surfaces that existing data in the UI instead of
    // only using it internally. nil on a Mac with no battery (Mac mini/Studio/Pro/iMac), so
    // the whole section is hidden in that case rather than showing empty fields.
    @State private var macDeep: InternalBattery?

    func loadMacBattery() {
        macDeep = InternalBattery.deepStatus ?? InternalFinder().getInternalBattery()
    }

    @ViewBuilder
    func macRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            Text(value).font(.system(size: 13)).foregroundColor(.secondary)
        }.frame(height: 16)
    }
    
    var body: some View {
        SForm {
            SGroupBox(label: "Startup") {
                SToggle("Launch at Login", isOn: $launchAtLogin)
                    .onAppear {
                        // Fetch once when the General tab first appears, not inside the
                        // conditional battery-health panel below - that panel only renders
                        // once these values are non-nil, so it can never trigger its own
                        // first fetch.
                        loadMacBattery()
                    }
                    .onChange(of: launchAtLogin) { _, newValue in
                        // Was calling the legacy SMLoginItemSetEnabled directly, hardcoded to
                        // the original developer's helper identifier ("com.lihaoyun6.AirBatteryHelper")
                        // - on this patched build, the actual embedded helper is signed as
                        // "com.callieskye.AirBatteryHelper", so every toggle here was asking
                        // macOS to enable/disable a login item under the WRONG identity. That's
                        // exactly the kind of mismatch that produces a Launch Constraint
                        // Violation crash (confirmed via an actual crash report showing
                        // AirBatteryHelper killed with "Code Signature Invalid" under a stale
                        // com.lihaoyun6.AirBatteryHelper registration). ensureLoginItem() (in
                        // AirBatteryApp.swift) already does this correctly - it uses the modern
                        // SMAppService API on macOS 13+ (which is what this app targets) and
                        // only falls back to the legacy API with the correct identifier on
                        // older macOS - so route through that instead of calling the legacy
                        // API directly here.
                        ensureLoginItem(enabled: newValue)
                    }
                Divider().opacity(0.5)
                SPicker("Show AirBattery", selection: $showOn) {
                    Text("Dock").tag("dock")
                    Text("Menu Bar").tag("sbar")
                    Text("Both").tag("both")
                    Text("None").tag("none")
                }.onChange(of: showOn) { _, newValue in
                    switch newValue {
                    case "sbar":
                        statusBarItem.isVisible = true
                        for i in pinnedItems { i.isVisible = true }
                        NSApp.setActivationPolicy(.accessory)
                    case "both":
                        statusBarItem.isVisible = true
                        for i in pinnedItems { i.isVisible = true }
                        NSApp.setActivationPolicy(.regular)
                    case "dock":
                        statusBarItem.isVisible = false
                        for i in pinnedItems { i.isVisible = false }
                        NSApp.setActivationPolicy(.regular)
                    default:
                        statusBarItem.isVisible = false
                        for i in pinnedItems { i.isVisible = false }
                        NSApp.setActivationPolicy(.accessory)
                    }
                    if newValue == "dock" || newValue == "both" {
                        _ = createAlert(title: "AirBattery Tips".local, message: "Displaying AirBattery on the Dock will consume more power, it is better to use Menu Bar mode or Widgets.".local, button1: "OK").runModal()
                    }
                }
            }
            SGroupBox(label: "Notifications") {
                SToggle("Low Battery Alerts", isOn: $lowBatteryAlert, tips: "Get a notification when a device's battery drops below the threshold below, as long as it isn't charging.")
                if lowBatteryAlert {
                    Divider().opacity(0.5)
                    SSteper("Alert Threshold (%)", value: $lowBatteryThreshold, min: 5, max: 50)
                }
            }
            if let b = macDeep, let health = b.health {
                SGroupBox(label: "This Mac's Battery") {
                    macRow("Condition", InternalBattery.batteryHealthCondition(health: health) ?? "—")
                    Divider().opacity(0.5)
                    macRow("Battery Health", "\(Int(health.rounded()))%")
                    if let cycles = b.cycleCount {
                        Divider().opacity(0.5)
                        macRow("Cycle Count", "\(cycles)")
                    }
                    if let charge = b.rawCurrentCapacity ?? b.remainingCapacity {
                        Divider().opacity(0.5)
                        macRow("Charge", "\(charge) mAh")
                    }
                    if let full = b.fullChargeCapacity {
                        Divider().opacity(0.5)
                        macRow("Full Charge", "\(full) mAh")
                    }
                    if let design = b.designCapacity {
                        Divider().opacity(0.5)
                        macRow("Design Capacity", "\(design) mAh")
                    }
                    if let watts = b.adapterWatts {
                        Divider().opacity(0.5)
                        macRow("Adapter", "\(watts) W" + (b.adapterDescription.map { " — \($0)" } ?? ""))
                    }
                    if let volts = b.voltage {
                        Divider().opacity(0.5)
                        macRow("Voltage", String(format: "%.2f V", volts))
                    }
                    if let temp = b.temperature {
                        Divider().opacity(0.5)
                        macRow("Temperature", String(format: "%.1f °C", temp))
                    }
                    if let mfg = b.manufactureDate {
                        Divider().opacity(0.5)
                        macRow("Manufacture Date", mfg.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let serial = b.serial {
                        Divider().opacity(0.5)
                        HStack {
                            Text("Serial Number").font(.system(size: 13))
                            Spacer()
                            Text(serial.count > 8 ? "\(serial.prefix(4))…\(serial.suffix(4))" : serial).font(.system(size: 13)).foregroundColor(.secondary)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(serial, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .buttonStyle(PlainButtonStyle())
                            .help("Copy Serial Number")
                            .accessibilityLabel("Copy serial number \(serial)")
                        }.frame(height: 16)
                    }
                }
            }
            SGroupBox {
                SButton("Command Line Tool", buttonTitle: cltInstalled ? "Uninstall" : "Install",
                        tips: "After installation, you can run \"airbattery\" in yor terminal to list all devices.") {
                    if cltInstalled {
                        CommandLineTool.uninstall { updateCTL() }
                    } else {
                        CommandLineTool.install { updateCTL() }
                    }
                }.onAppear { cltInstalled = CommandLineTool.isInstalled() }
            }.padding(.top, -20)
            // Removed the "Update" section (auto-check/auto-download toggles and the "Check
            // for Updates…" button) - Sparkle's feed URL was already stripped out of Info.plist
            // earlier so it can never reach the official app's update feed and silently
            // overwrite this patched build, which means these controls could never actually do
            // anything useful and would just be confusing to have sitting in the UI. Kept the
            // version number display below.
            VStack(spacing: 8) {
                if let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                    Text("AirBattery v\(appVersion)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .onTapGesture {
                            debugCount += 1
                            if debugCount > 9 {
                                debugCount = 0
                                showDebug.toggle()
                            }
                        }
                }
            }
        }
    }
    func updateCTL() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            cltInstalled = CommandLineTool.isInstalled()
        }
    }
}

struct NearbilityView: View {
    @AppStorage("ideviceOverBLE") var ideviceOverBLE = false
    @AppStorage("readBTDevice") var readBTDevice = true
    @AppStorage("readBLEDevice") var readBLEDevice = false
    @AppStorage("readPencil") var readPencil = false
    @AppStorage("readIDevice") var readIDevice = true
    @AppStorage("ideviceRefreshIPhone") var ideviceRefreshIPhone = 1
    @AppStorage("ideviceRefreshIPad") var ideviceRefreshIPad = 1
    @AppStorage("ideviceRefreshWatch") var ideviceRefreshWatch = 1
    @AppStorage("readBTHID") var readBTHID = true
    @AppStorage("updateInterval") var updateInterval = 1
    @AppStorage("twsMerge") var twsMerge = 5
    @AppStorage("neverMergeTws") var neverMergeTws = false

    var body: some View {
        SForm {
            SGroupBox(label: "Scanner") {
                SToggle("Discover iOS devices via Network", isOn: $readIDevice, tips: "Scan your iPhone / iPad / Apple Watch / VisionPro and other iDevices in your local network.")
                Divider().opacity(0.5)
                SPicker("iPhone Refresh", selection: $ideviceRefreshIPhone) {
                    Text("Every 1 min").tag(1)
                    Text("Every 5 min").tag(5)
                    Text("Every 15 min").tag(15)
                    Text("Every 30 min").tag(30)
                }
                Divider().opacity(0.5)
                SPicker("iPad Refresh", selection: $ideviceRefreshIPad) {
                    Text("Every 1 min").tag(1)
                    Text("Every 5 min").tag(5)
                    Text("Every 15 min").tag(15)
                    Text("Every 30 min").tag(30)
                }
                Divider().opacity(0.5)
                SPicker("Apple Watch Refresh", selection: $ideviceRefreshWatch) {
                    Text("Every 1 min").tag(1)
                    Text("Every 5 min").tag(5)
                    Text("Every 15 min").tag(15)
                    Text("Every 30 min").tag(30)
                }
                Divider().opacity(0.5)
                SToggle("Discover iOS devices via Bluetooth", isOn: $ideviceOverBLE, tips: "Scan your iPhone and iPad (Cellular) via Bluetooth.")
                Divider().opacity(0.5)
                SToggle("Discover BT and BLE devices", isOn: $readBTDevice, tips: "Get the battery usage of some Bluetooth peripherals like mouse, keyboard, headphone or etc.\n\nIf some of your device is not shown, try enabling \"Discover more BT devices\" or \"Discover more BLE devices\"")
                Divider().opacity(0.5)
                SToggle("Discover more BT devices", isOn: $readBTHID, tips: "Get the battery usage of more third-party Bluetooth devices\n\nBattery data will be updated when devices are reconnected to the Mac or the Mac wakes up.")
                Divider().opacity(0.5)
                SToggle("Discover more BLE devices", isOn: $readBLEDevice, tips: "Try to get the battery usage of any Bluetooth device that AirBattery can find\n\nWARNING: This is a BETA feature and may cause unexpected errors!")
                    .foregroundColor(.orange)
                    .onChange(of: readBLEDevice) { _, newValue in
                        if newValue {
                            _ = createAlert(title: "AirBattery Tips".local, message: "If you see a bluetooth pairing request from any device that isn't yours, add it to your blocklist!".local, button1: "OK").runModal()
                        }
                    }
                Divider().opacity(0.5)
                SToggle("Apple Pencil from your iPad", isOn: $readPencil, tips: "Read the battery status of the connected Apple Pencil through your iPad\n(It may take 10 minutes or longer to discover the Pencil for the first time)\n\nWARNING: This is a BETA feature and may drain your iPad's battery faster!")
                    .foregroundColor(.orange)
            }
            SGroupBox(label: "Others") {
                VStack(spacing: 2) {
                    SSteper("Refresh Interval (min)", value: $updateInterval, min: 1, max: 99)
                    if updateDelay != updateInterval {
                        HStack {
                            Text("Relaunch AirBattery to apply this change")
                                .font(.footnote)
                                .foregroundColor(.red)
                            Spacer()
                        }
                    }
                }
                Divider().opacity(0.5)
                SToggle("Always show earbuds separately", isOn: $neverMergeTws, tips: "Always show the left and right earbuds as separate devices, instead of merging them into one entry when their battery levels are close.")
                if !neverMergeTws {
                    Divider().opacity(0.5)
                    SSteper("Earbud Merging Threshold", value: $twsMerge, min: 1, max: 99, tips: "If the difference in battery usage between the left and right earbuds is less than this value, AirBattery will show them as one device.")
                }
            }
        }
    }
}

struct NearcastView: View {
    @AppStorage("nearCast") var nearCast = false
    @AppStorage("ncGroupID") var ncGroupID = ""
    @State var debug: Bool = false
    
    var body: some View {
        SForm {
            SGroupBox(label: "Nearcast") {
                SToggle("Enable Nearcast", isOn: $nearCast)
                    .onChange(of: nearCast) { _, newValue in
                        if newValue {
                            if ncGroupID != "" && isGroudIDValid(id: ncGroupID) {
                                netcastService.resume()
                            } else {
                                DispatchQueue.main.async { nearCast = false; ncGroupID = "" }
                                _ = createAlert(
                                    title: "Invalid group ID".local,
                                    message: "Please create or enter a valid Group ID before use!",
                                    button1: "OK".local
                                ).runModal()
                            }
                        } else {
                            netcastService.stop()
                        }
                    }
                Divider().opacity(0.5)
                HStack(spacing: 4) {
                    SField("Group ID", text: $ncGroupID).disabled(nearCast)
                    Button(action: {
                        ncGroupID = "nc-" + randomString(length: 20)
                    }, label: {
                        if ncGroupID != "" {
                            Image(systemName: "arrow.clockwise.circle")
                                .font(.system(size: 15))
                        } else {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 15))
                        }
                    })
                    .buttonStyle(.plain)
                    .help((ncGroupID != "" ? "Regenerate Group ID" : "Generate Group ID").local)
                    .accessibilityLabel((ncGroupID != "" ? "Regenerate Group ID" : "Generate Group ID").local)
                    .disabled(nearCast)
                    Button(action: {
                        if ncGroupID != "" && isGroudIDValid(id: ncGroupID) {
                            copyToClipboard(ncGroupID)
                        } else {
                            DispatchQueue.main.async { ncGroupID = "" }
                            _ = createAlert(
                                title: "Invalid group ID".local,
                                message: "Please create or enter a valid Group ID before use!",
                                button1: "OK".local
                            ).runModal()
                        }
                    }, label: {
                        Image(systemName: "doc.on.clipboard.fill")
                            .resizable().scaledToFit()
                            .frame(width: 15, height: 15)
                    }).buttonStyle(.plain)
                    .help("Copy Group ID".local)
                    .accessibilityLabel("Copy Group ID".local)
                }.frame(height: 16)
                Divider().opacity(0.5)
                VStack(spacing: 2) {
                    Text("Nearcast will broadcast your battery data within the local network.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Your data has been encrypted using the group id, don't share it with others.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            SGroupBox(label: "Peer Info") {
                HStack {
                    Text("Local ID")
                    Spacer()
                    Text(netcastService.transceiver.localPeerId ?? "")
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}

struct DisplayView: View {
    @AppStorage("appearance") var appearance = "auto"
    @AppStorage("showThisMac") var showThisMac = "icon"
    @AppStorage("carouselMode") var carouselMode = true
    @AppStorage("colorfulBattery") var colorfulBattery = false
    @AppStorage("iosBatteryStyle") var iosBatteryStyle = false
    @AppStorage("batteryPercent") var batteryPercent = "outside"
    @AppStorage("batteryTimeLeft") var batteryTimeLeft = false
    @AppStorage("batteryTimeToFull") var batteryTimeToFull = false
    @AppStorage("batteryTimePosition") var batteryTimePosition = "right"
    @AppStorage("batteryTimeFormat") var batteryTimeFormat = "compact"
    @AppStorage("hideLevel") var hideLevel = 90
    @AppStorage("showMacBookLogo") var showMacBookLogo = false
    @AppStorage("menuBarLogoPosition") var menuBarLogoPosition = "left"
    @AppStorage("menuBarLabelStyle") var menuBarLabelStyle = "icon"
    @AppStorage("disappearTime") var disappearTime = 20
    @AppStorage("showActionAlerts") var showActionAlerts = true
    @AppStorage("showActionPin") var showActionPin = true
    @AppStorage("showActionCopyName") var showActionCopyName = true
    @AppStorage("showActionCopyID") var showActionCopyID = true
    @AppStorage("showActionMute") var showActionMute = true
    @AppStorage("showActionHide") var showActionHide = true
    @AppStorage("deviceSortOrder") var deviceSortOrder = "default"
    @AppStorage("highlightedDevice") var highlightedDevice = ""
    @State private var pinnedNames: [String] = []
    @State private var levelList = [95, 90, 80, 70, 60, 50, 40, 30, 20, 10]
    
    var body: some View {
        SForm {
            SGroupBox(label: "Menu Bar") {
                SToggle("Colorful Battery Icon", isOn: $colorfulBattery)
                Divider().opacity(0.5)
                SPicker("Highlighted Device", selection: $highlightedDevice) {
                    Text("None").tag("")
                    ForEach(pinnedNames, id: \.self) { name in
                        Text(name == "@MacInternalBattery" ? (ud.string(forKey: "deviceName") ?? "This Mac") : name).tag(name)
                    }
                }
                .onAppear {
                    pinnedNames = ud.stringArray(forKey: "pinnedList") ?? []
                    if !highlightedDevice.isEmpty && !pinnedNames.contains(highlightedDevice) { highlightedDevice = "" }
                }
                .onChange(of: highlightedDevice) { _, _ in refeshPinnedBar() }
                Divider().opacity(0.5)
                SPicker("Battery Icon Style", selection: $iosBatteryStyle) {
                    Text("macOS").tag(false)
                    Text("iOS").tag(true)
                }
                Divider().opacity(0.5)
                SPicker("Show Percentage", selection: $batteryPercent) {
                    Text("Hidden").tag("hide")
                    Text("Inside").tag("inside")
                    Text("Outside").tag("outside")
                    Text("Percentage Only").tag("only")
                }
                Divider().opacity(0.5)
                SToggle("Show Time Remaining", isOn: $batteryTimeLeft, tips: "Show the estimated time left on battery when your Mac is running on battery power.")
                Divider().opacity(0.5)
                SToggle("Show Time to Full", isOn: $batteryTimeToFull, tips: "Show the estimated time until fully charged when your Mac is plugged in.")
                Divider().opacity(0.5)
                SPicker("Time Position", selection: $batteryTimePosition) {
                    Text("Left").tag("left")
                    Text("Right").tag("right")
                    Text("Top").tag("top")
                    Text("Bottom").tag("bottom")
                }.disabled(!batteryTimeLeft && !batteryTimeToFull)
                Divider().opacity(0.5)
                SPicker("Time Format", selection: $batteryTimeFormat) {
                    Text("2h15m").tag("compact")
                    Text("2 hours 15 minutes").tag("long")
                }.disabled(!batteryTimeLeft && !batteryTimeToFull)
                Divider().opacity(0.5)
                // "Never" was tagged UInt32.max while disappearTime itself is a plain Int -
                // SwiftUI's Picker compares tag values as type-erased AnyHashable, so a UInt32
                // and an Int never compare equal even at the same numeric value. Picking
                // "Never" would show the checkmark move (the Picker's own display state), but
                // the actual $disappearTime binding silently never got the new value - it
                // stayed at whatever it was before, which is why the row still read
                // "after 20min" underneath. -1 matches the sentinel convention already used
                // elsewhere in this app (e.g. widgetInterval == -1 for "System Default").
                SPicker("Remove Offline Device", selection: $disappearTime) {
                    Text("Never").tag(-1)
                    Text("after 20min").tag(20)
                    Text("after 40min").tag(40)
                    Text("after 60min").tag(60)
                }
                Divider().opacity(0.5)
                SPicker("Hide percentage when above", selection: $hideLevel) {
                    Text("Never").tag(100)
                    ForEach(levelList, id: \.self) { number in
                        Text("\(number)%").tag(number)
                    }
                    if !levelList.contains(hideLevel) && hideLevel != 100 {
                        Text("\(hideLevel)%").tag(hideLevel)
                    }
                }.disabled(batteryPercent == "hide" || batteryPercent == "only")
            }
            SGroupBox(label: "Menu Bar Label") {
                SToggle("Show MacBook Label", isOn: $showMacBookLogo, tips: "Show the MacBook's icon or name in the main menu bar battery. Pinned devices use the same label style.")
                Divider().opacity(0.5)
                SPicker("Label Style", selection: $menuBarLabelStyle, tips: "Show a device icon, the device name, or no label. Long names truncate in the middle; hover the menu bar item for the full name. With no label, only the battery and percentage remain.") {
                    Text("Icon").tag("icon")
                    Text("Text").tag("text")
                    Text("None").tag("none")
                }
                Divider().opacity(0.5)
                SPicker("Label Position", selection: $menuBarLogoPosition, tips: "Place the device icon or name above, below, left or right of the battery icon in the menu bar.") {
                    Text("Left").tag("left")
                    Text("Right").tag("right")
                    Text("Above").tag("above")
                    Text("Below").tag("below")
                }.disabled(menuBarLabelStyle == "none")
            }
            SGroupBox(label: "Device Actions") {
                SToggle("Show Alert Action", isOn: $showActionAlerts, tips: "Show the bell button that enables low-battery alerts for a device.")
                Divider().opacity(0.5)
                SToggle("Show Pin Action", isOn: $showActionPin, tips: "Show the pin button that adds a device to the menu bar.")
                Divider().opacity(0.5)
                SToggle("Show Copy Name Action", isOn: $showActionCopyName, tips: "Show the button that copies a device's name.")
                Divider().opacity(0.5)
                SToggle("Show Copy Device ID Action", isOn: $showActionCopyID, tips: "Show the button that copies a device's identifier.")
                Divider().opacity(0.5)
                SToggle("Show Mute Action", isOn: $showActionMute, tips: "Show the speaker button that mutes low-battery alerts for a device.")
                Divider().opacity(0.5)
                SToggle("Show Hide Action", isOn: $showActionHide, tips: "Show the button that hides a device from the menu.")
            }
            SGroupBox(label: "Sorting") {
                SPicker("Sort Devices By", selection: $deviceSortOrder, tips: "Choose how devices are ordered in the list. Name and battery sorts keep a device's sub-devices (like an AirPods case and its earbuds) grouped together. Manual lets you drag every row independently; its order is kept when you switch to another sort and back.") {
                    Text("Default").tag("default")
                    Text("Name (A-Z)").tag("name")
                    Text("Battery Level (Low to High)").tag("level_asc")
                    Text("Battery Level (High to Low)").tag("level_desc")
                    Text("Manual").tag("manual")
                }
                .onChange(of: deviceSortOrder) { _, _ in refeshPinnedBar() }
            }
            SGroupBox(label: "Dock") {
                    SPicker("Appearance", selection: $appearance) {
                        Text("Automatic").tag("auto")
                        Text("Light").tag("false")
                        Text("Dark").tag("true")
                    }
                    Divider().opacity(0.5)
                    SPicker("Built-in Battery Style", selection: $showThisMac, tips: "Show or hide this Mac's built-in battery in the Dock icon") {
                        Text("Hidden").tag("hidden")
                        Text("Device Icon").tag("icon")
                        Text("Percent").tag("percent")
                    }
                    Divider().opacity(0.5)
                    SToggle("Carousel Mode", isOn: $carouselMode, tips: "Cycle through all found devices in the Dock icon")
            }
        }
    }
}

struct WidgetView: View {
    //@AppStorage("showMacOnWidget") var showMacOnWidget = true
    @AppStorage("revListOnWidget") var revListOnWidget = false
    @AppStorage("deviceOnWidget") var deviceOnWidget = ""
    @AppStorage("widgetInterval") var widgetInterval = 0
    @AppStorage("deviceName") var deviceName = "Mac"
    // Fixes issue #119 (feature request). This mirrors AirBatteryModel's file-based flag (a
    // plain @AppStorage bool here wouldn't be visible to the sandboxed widget process - see
    // the comment on getWhiteWidgetBackground() for why), initialized from that file on
    // appear so the toggle reflects the real current setting.
    @State private var whiteWidgetBackground = AirBatteryModel.getWhiteWidgetBackground()

    @State var devices = [String]()

    var body: some View {
        SForm {
            SGroupBox(label: "Widget") {
                SToggle("White Widget Background", isOn: $whiteWidgetBackground, tips: "Use a plain white background for widgets instead of the default.")
                    .onChange(of: whiteWidgetBackground) { _, newValue in
                        AirBatteryModel.setWhiteWidgetBackground(newValue)
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                Divider().opacity(0.5)
                SToggle("Reverse Device List", isOn: $revListOnWidget)
                Divider().opacity(0.5)
                SPicker("Refresh Interval", selection: $widgetInterval) {
                    Text("System Default").tag(-1)
                    Text("Same as Nearbility").tag(0)
                }
                Divider().opacity(0.5)
                SButton("Reload All Widgets", buttonTitle: "Reload") {
                    AirBatteryModel.writeData()
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
        .onAppear { devices = AirBatteryModel.getAll(noFilter: true).filter({ $0.hasBattery }).map({ $0.deviceName }) }
    }
}

struct BlacklistView: View {
    @AppStorage("whitelistMode") var whitelistMode = false
    @State private var blockedItems = [String]()
    @State private var temp = ""
    @State private var showSheet = false
    @State private var editingIndex: Int?
    
    var body: some View {
        SForm(noSpacer: true) {
            SGroupBox(label: "Blocklist") {
                    SToggle("Allowlist Mode", isOn: $whitelistMode)
                    Divider().opacity(0.5)
                    HStack {
                        Spacer()
                        Text(whitelistMode ? "Only the following devices will be showed" : "The following devices will be ignored")
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    ZStack(alignment: Alignment(horizontal: .trailing, vertical: .bottom)) {
                        List {
                            ForEach(0..<blockedItems.count, id: \.self) { index in
                                HStack {
                                    Button(action: { if editingIndex == nil { blockedItems.remove(at: index) } }) {
                                        Image(systemName: "minus.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundColor(.red)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Remove from Blocklist".local)
                                    .accessibilityLabel(String(format: "Remove %@ from blocklist".local, blockedItems[index]))
                                    Text(blockedItems[index])
                                }
                            }
                        }
                        Button(action: {
                            showSheet = true
                        }) {
                            Image(systemName: "plus.square.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Add Device to Blocklist".local)
                        .accessibilityLabel("Add device to blocklist".local)
                        .sheet(isPresented: $showSheet){
                            VStack {
                                TextField("Enter Device Name".local, text: $temp).frame(width: 300)
                                HStack(spacing: 20) {
                                    Button {
                                        if temp == "" { return }
                                        if !blockedItems.contains(temp) { blockedItems.append(temp) }
                                        temp = ""
                                        showSheet = false
                                    } label: {
                                        Text("Add to List").frame(width: 80)
                                    }.keyboardShortcut(.defaultAction)
                                    Button {
                                        showSheet = false
                                    } label: {
                                        Text("Cancel").frame(width: 80)
                                    }
                                }.padding(.top, 10)
                            }.padding()
                        }
                    }
            }
            .onAppear { blockedItems = (ud.object(forKey: "blockedDevices") as? [String]) ?? [String]() }
            .onChange(of: blockedItems) { _, b in ud.setValue(b, forKey: "blockedDevices") }
        }
    }
}

struct DebugView: View {
    @AppStorage("test_debug") var test_debug = false
    @AppStorage("test_hasib") var test_hasib = false
    @AppStorage("test_acpower") var test_ac = false
    @AppStorage("test_full") var test_full = false
    @AppStorage("test_iblevel") var test_iblevel = 100
    @AppStorage("showDebug") var showDebug: Bool = false
    
    @State private var deviceID: String = ""
    @State private var deviceType: String = ""
    @State private var deviceName: String = ""
    @State private var deviceModel: String = ""
    @State private var parentName: String = ""
    @State private var batteryLevel: Int = 0
    @State private var lowPower: Bool = false
    @State private var isCharging: Bool = false
    @State private var fullCharged: Bool = false
    @State private var isPresented: Bool = false
    
    @Binding var selectedItem: String?
    
    var body: some View {
        SForm(noSpacer: true) {
            SGroupBox {
                SToggle("Debug Mode", isOn: $test_debug)
                Divider().opacity(0.5)
                SButton("Data Folder", buttonTitle: "Open") {
                    NSWorkspace.shared.open(ncFolder.deletingLastPathComponent())
                }
            }
            SGroupBox(label: "Built-in Battery") {
                SToggle("Built-in Battery", isOn: $test_hasib)
                Divider().opacity(0.5)
                SToggle("AC Powered", isOn: $test_ac)
                Divider().opacity(0.5)
                SToggle("Paused", isOn: $test_full)
                Divider().opacity(0.5)
                SSteper("Level", value: $test_iblevel, min: 1)
            }
            SGroupBox(label: "Remote Battery") {
                HStack {
                    Text("Create Item")
                    Spacer()
                    Button(action: {
                        isPresented = true
                    }, label: {
                        Image(systemName: "plus.circle.fill")
                    })
                    .buttonStyle(.plain)
                    .sheet(isPresented: $isPresented) {
                        VStack {
                            SGroupBox(label: "Remote Battery") {
                                SField("Device ID", text: $deviceID)
                                Divider().opacity(0.5)
                                SField("Device Name", text: $deviceName)
                                Divider().opacity(0.5)
                                SField("Device Type", text: $deviceType)
                                Divider().opacity(0.5)
                                SField("Device Model", text: $deviceModel)
                                Divider().opacity(0.5)
                                HStack {
                                    SField("Parent Name", text: $parentName)
                                    Button(action: {
                                        parentName = getMacDeviceName()
                                    }, label: {
                                        let ib = ib2ab(InternalBattery.status)
                                        Image(getDeviceIcon(ib))
                                            .resizable().scaledToFit()
                                            .frame(width: 16, height: 16)
                                    }).buttonStyle(.plain)
                                }
                                Divider().opacity(0.5)
                                SSteper("Level", value: $batteryLevel)
                                Divider().opacity(0.5)
                                SToggle("Charging", isOn: $isCharging)
                                Divider().opacity(0.5)
                                SToggle("Paused", isOn: $fullCharged)
                                Divider().opacity(0.5)
                                SToggle("Low Power", isOn: $lowPower)
                            }
                            HStack {
                                Spacer()
                                Button(action: {
                                    isPresented = false
                                }, label: {
                                    Text("Cancle").frame(width: 50)
                                })
                                Button(action: {
                                    let device = Device(deviceID: deviceID, deviceType: deviceType, deviceName: deviceName, batteryLevel: batteryLevel, isCharging: isCharging ? 1 : (fullCharged ? 5 : 0), lowPower: lowPower, parentName: parentName,lastUpdate: Date().timeIntervalSince1970)
                                    AirBatteryModel.updateDevice(device)
                                    isPresented = false
                                }, label: {
                                    Text("Add").frame(width: 50)
                                }).keyboardShortcut(.defaultAction)
                            }
                        }
                        .padding()
                        .onAppear {
                            deviceID = randomString(length: 10)
                            deviceType = "virtual"
                            deviceName = "Virtual Device"
                            deviceModel = ""
                            parentName = ""
                            batteryLevel = 100
                            lowPower = false
                            isCharging = false
                            fullCharged = false
                        }
                    }
                }
            }
            Button("Hide Debug Menu", action: {
                test_debug = false
                showDebug = false
                selectedItem = "General"
            })
            .padding(.top, -6)
        }
    }
}
