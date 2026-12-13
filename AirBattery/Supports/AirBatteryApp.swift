//
//  AirBatteryApp.swift
//  AirBattery
//
//  Created by apple on 2023/9/4.
//
import AppKit
import SwiftUI
import WidgetKit
import UserNotifications
import IOBluetooth
import ServiceManagement

let fd = FileManager.default
let ud = UserDefaults.standard
var statusBarItem: NSStatusItem!
var pinnedItems = [NSStatusItem]()
var netcastService: MultipeerService = MultipeerService(serviceType: "airbattery-nc")
let ncFolder = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(AirBatteryModel.key)/Data/Documents/NearcastData")
let systemUUID = getMacDeviceUUID()
var dockWindow = AutoHideWindow()
var menuPopover = MenuBarPopoverWindow()
var popoverResizeHandler: (() -> Void)?
var pinnedRenderCache: [String: String] = [:]
let bleBattery = BLEBattery()
let btdBattery = BTDBattery()
var updateDelay = 1
var keepAliveActivity: NSObjectProtocol? = nil

@main
struct AirBatteryApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    init() {
        // Sparkle (auto-update framework) has been fully removed from this build - this is a
        // personal patched fork that gets rebuilt manually, so auto-updates were never usable
        // and the framework was just dead weight.
        registerNotificationCategory()
    }
    
    // The gear icon and the app menu both open the manual SettingsWindowController, so this
    // scene is only a fallback. It shows the same plain native settings view.
    var body: some Scene {
        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings...".local) {
                    openSettingPanel()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    //static let shared = AppDelegate()
    @AppStorage("showOn") var showOn = "sbar"
    @AppStorage("machineType") var machineType = "mac"
    @AppStorage("deviceName") var deviceName = "Mac"
    @AppStorage("ncGroupID") var ncGroupID = ""
    @AppStorage("nearCast") var nearCast = false
    @AppStorage("launchAtLogin") var launchAtLogin = false
    @AppStorage("batteryPercent") var batteryPercent = "outside"
    @AppStorage("alertSound") var alertSound = true
    @AppStorage("readBTHID") var readBTHID = true
    @AppStorage("readIDevice") var readIDevice = true
    @AppStorage("hideLevel") var hideLevel = 90
    @AppStorage("disappearTime") var disappearTime = 20
    @AppStorage("whitelistMode") var whitelistMode = false
    @AppStorage("iosBatteryStyle") var iosBatteryStyle = false
    @AppStorage("updateInterval") var updateInterval = 1
    @AppStorage("carouselMode") var carouselMode = true
    
    //Load legacy settings
    @AppStorage("alertLevel") var alertLevel = 10
    @AppStorage("fullyLevel") var fullyLevel = 100
    
    //var statusMenu: NSMenu = NSMenu()
    var menu: NSMenu = NSMenu()
    var cmdCommaMonitor: Any?
    var startTime = Date()
    let nc = NSWorkspace.shared.notificationCenter
    // deviceIsConnected(notification:fromDevice:) below used to dispatch its work onto
    // DispatchQueue.global(qos: .background) — the shared, concurrent, multi-threaded global
    // queue. IOBluetoothDevice fires that callback once per connect event, and if several
    // devices connect in quick succession (an accessory reconnecting/flapping is exactly this),
    // multiple copies of that closure run at the same time on different threads. They all read
    // and write SPBluetoothDataModel.shared.data (a plain, non-thread-safe class property) and
    // spawn NSTask processes concurrently with no synchronization, which is a data race that can
    // corrupt memory — matching a real crash report where three threads were all mid-way through
    // this same closure at once, one of them crashing while deallocating an object out from under
    // another thread still using it. Routing this work through a private *serial* queue instead
    // means overlapping connect events queue up and run one at a time instead of racing.
    let deviceConnectQueue = DispatchQueue(label: "com.lihaoyun6.AirBattery.deviceConnectQueue")
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        
        if response.actionIdentifier == "DELAY_30_MIN" {
            let deviceName = response.notification.request.content.userInfo["customInfo"] as? String ?? ""
            lowPowerNoteDelay[deviceName] = Date().timeIntervalSince1970 + 1800
        }
        completionHandler()
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Called when the user clicks the Dock icon
        if showOn == "sbar" || showOn == "none" {
            openSettingPanel()
            return false
        }
        if dockWindow.isVisible {
            dockWindow.orderOut(nil)
        } else {
            var allDevices = AirBatteryModel.getAll()
            let ibStatus = InternalBattery.status
            if ibStatus.hasBattery { allDevices.insert(ib2ab(ibStatus), at: 0) }
            let contentViewSwiftUI = popover(fromDock: true, allDevice: allDevices)
            let contentView = NSHostingView(rootView: contentViewSwiftUI)
            let hiddenRow = AirBatteryModel.getBlackList().count > 0 ? 1 : 0
            let allNearcast = getFiles(withExtension: "json", in: ncFolder)
            var ncCount = 0
            var ncDeviceCount = 0
            for jsonUrl in allNearcast {
                let count = AirBatteryModel.ncGetAll(url: jsonUrl).count
                if count != 0 {
                    ncCount += 7
                    ncDeviceCount += count
                }
            }
            let menuHeight = CGFloat((max(max(allDevices.count,1)+ncDeviceCount,1)+hiddenRow)*37+30+ncCount) + ((allDevices.count == 0 && ncDeviceCount == 0 && hiddenRow == 0) ? 100 : 0)
            let mouse = NSEvent.mouseLocation
            var menuX = mouse.x
            var menuY = mouse.y
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
                let visibleFrame = screen.visibleFrame
                var dockOrientation = "bottom"
                if let defaults = UserDefaults(suiteName: "com.apple.dock"), let orientation = defaults.string(forKey: "orientation") { dockOrientation = orientation }
                switch dockOrientation {
                case "bottom":
                    // Dock is at the bottom of the screen
                    //menuX = menuX + 186 > visibleFrame.maxX ? visibleFrame.maxX - 362 : menuX - 176
                    if menuX + 186 > visibleFrame.maxX {
                        menuX = visibleFrame.maxX - 362
                    } else if menuX - 166 < visibleFrame.minX {
                        menuX = visibleFrame.minX + 10
                    } else {
                        menuX = menuX - 176
                    }
                    menuY = max(menuY, visibleFrame.origin.y) + 20
                case "right":
                    // Dock is on the right side of the screen
                    menuX = menuX + 352 > visibleFrame.maxX ? visibleFrame.maxX - 372 : menuX + 10
                    menuY = max(menuY - menuHeight/2, visibleFrame.origin.y)
                case "left":
                    // Dock is on the left side of the screen
                    menuX = menuX + 352 > visibleFrame.maxX ? visibleFrame.maxX - 372 : menuX
                    menuX = menuX < visibleFrame.origin.x ? visibleFrame.origin.x + 20 : menuX + 10
                    menuY = max(menuY - menuHeight/2, visibleFrame.origin.y)
                default:
                    print("⚠️ Failed to get Dock orientation!")
                }
            }
            contentView.frame = NSRect(x: menuX, y: menuY, width: 352, height: menuHeight)
            dockWindow = AutoHideWindow(contentRect: contentView.frame, styleMask: [.fullSizeContentView], backing: .buffered, defer: false)
            dockWindow.title = "AirBattery Dock Window"
            dockWindow.level = .popUpMenu
            dockWindow.contentView = contentView
            dockWindow.isOpaque = false
            dockWindow.backgroundColor = NSColor.clear
            dockWindow.contentView?.wantsLayer = true
            dockWindow.contentView?.layer?.cornerRadius = 7
            dockWindow.contentView?.layer?.masksToBounds = true
            dockWindow.makeKeyAndOrderFront(nil)
            popoverResizeHandler = { [weak contentView] in
                guard let contentView else { return }
                var frame = contentView.frame
                let delta = contentView.fittingSize.height - frame.height
                if abs(delta) < 1 { return }
                frame.size.height += delta
                frame.origin.y = max(frame.origin.y, 0)
                contentView.frame = frame
                dockWindow.setFrame(frame, display: true)
            }
        }
        return true
    }
    
    func applicationWillFinishLaunching(_ notification: Notification) {
        SelfTest.runIfRequested()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            BatteryHistoryStore.shared.flush()
        }
        // default defaults (used if not set)
        ud.register(
            defaults: [
                "showOn": "sbar",
                "machineType": "mac",
                "deviceName": "Mac",
                "launchAtLogin": false,
                "deviceOnWidget": "",
                "updateInterval": 1,
                "widgetInterval": 0,
                "hideLevel": 90,
                "nearCast": false,
                "readBTHID": true,
                "whitelistMode": false,
                "neverRemindMe": [String]()
            ]
        )
        
        updateDelay = updateInterval
        // Use the cached machine type for the first render and refresh it off the main
        // thread. system_profiler can take seconds, and blocking launch here delayed the
        // menu bar. BatteryView re-reads the status once the real type is stored.
        machineType = ud.string(forKey: "machineType") ?? "mac"
        deviceName = getMacDeviceName()
        // One-shot migration of the Mac's pin state from the retired toggles: the newer
        // explicit macBatteryPinned wins over the old Dynamic Battery Icon toggle, and with
        // neither key the Mac starts pinned. macPinSeeded keeps a later unpin from being undone.
        // The Mac pin is stored as the "@MacInternalBattery" sentinel, not the Computer Name,
        // so a same-named peer Mac can never match it in refeshPinnedBar().
        if ud.object(forKey: "macPinSeeded") == nil {
            let pinned: Bool
            if ud.object(forKey: "macBatteryPinned") != nil {
                pinned = ud.bool(forKey: "macBatteryPinned")
            } else if ud.object(forKey: "intBattOnStatusBar") != nil {
                pinned = ud.bool(forKey: "intBattOnStatusBar")
            } else {
                pinned = true
            }
            var pinnedList = ud.stringArray(forKey: "pinnedList") ?? []
            if pinned {
                if !pinnedList.contains("@MacInternalBattery") { pinnedList.append("@MacInternalBattery") }
            } else {
                pinnedList.removeAll(where: { $0 == "@MacInternalBattery" })
            }
            ud.set(pinnedList, forKey: "pinnedList")
            ud.set(true, forKey: "macPinSeeded")
        }
        // Scrub name-based dev-build residue from pinnedList before macPinnedName deletion below.
        if let staleName = ud.string(forKey: "macPinnedName"), staleName != "@MacInternalBattery" {
            var pinnedList = ud.stringArray(forKey: "pinnedList") ?? []
            let before = pinnedList.count
            pinnedList.removeAll(where: { $0 == staleName })
            if pinnedList.count != before { ud.set(pinnedList, forKey: "pinnedList") }
        }
        ud.removeObject(forKey: "macBatteryPinned")
        ud.removeObject(forKey: "intBattOnStatusBar")
        ud.removeObject(forKey: "macPinnedName")
        InternalBattery.status = getPowerState()
        DispatchQueue.global(qos: .utility).async {
            let type = getMacDeviceType()
            // "mac" is the failure fallback. Do not let one profiler timeout overwrite a
            // good cached model and turn the internal battery off mid-session.
            guard type != "mac" else { return }
            DispatchQueue.main.async {
                self.machineType = type
                InternalBattery.status = getPowerState()
            }
        }
        
        if showOn == "dock" || showOn == "both" { NSApp.setActivationPolicy(.regular) }
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds, .withTimeZone]
        let settingsItem = NSMenuItem(title: "Settings...".local, action: #selector(openSetting), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = .command
        menu.addItem(settingsItem)
        menu.addItem(withTitle: "About AirBattery".local, action: #selector(openAbout), keyEquivalent: "")
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit AirBattery".local, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = .command
        menu.addItem(quitItem)
        
        //Handle legacy preferences
        if let alertList = (ud.object(forKey: "alertList") ?? []) as? [String] {
            let alerts: [btAlert] = alertList.map({
                btAlert(name: $0, full: fullyLevel == 100 ? 99 : fullyLevel, fullOn: true, fullSound: alertSound, low: alertLevel, lowOn: true, lowSound: alertSound)
            })
            ud.set([], forKey: "alertList")
            ud.set(object: alerts, forKey: "alertList")
        }
        
        if !fd.fileExists(atPath: ncFolder.path) {
            do {
                try fd.createDirectory(at: ncFolder, withIntermediateDirectories: true, attributes: nil)
                print("ℹ️ Folder created at: \(ncFolder.path)")
            } catch {
                print("⚠️ Failed to create folder: \(error)")
            }
        } else {
            let oldFiles = getFiles(withExtension: "json", in: ncFolder)
            for url in oldFiles { try? fd.removeItem(at: url) }
        }
        
        startTime = Date()
        nc.addObserver(self, selector: #selector(onDisplayWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceIsConnected(notification:fromDevice:)))
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:replyEvent:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        //if let window = NSApplication.shared.windows.first { window.close() }
        // Was hardcoded to "com.lihaoyun6.AirBatteryHelper" (the original developer's helper
        // identifier) - always false against this patched build's real helper
        // (com.callieskye.AirBatteryHelper), so the "Launch at Login" toggle in Settings could
        // never correctly reflect whether it was actually enabled.
        launchAtLogin = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.callieskye.AirBatteryHelper" }
        print("⚙️ Launch AirBattery at login = \(launchAtLogin)")
        print("⚙️ Icon mode = \(showOn)")
        if ncGroupID != "" { if nearCast { netcastService.resume() } }
        // Fetch the Bluetooth cache off the main thread: this call can take several
        // seconds (and up to 20 with the timeout), and blocking applicationWillFinishLaunching
        // with it kept the menu bar from appearing. Magic devices are scanned once it lands.
        let initialMagicScan = {
            DispatchQueue.main.async { MagicBattery.shared.scanDevices() }
        }
        DispatchQueue.global(qos: .utility).async {
            SPBluetoothDataModel.shared.refeshData(completion: { _ in initialMagicScan() }, error: initialMagicScan)
        }
        
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error { print("⚠️ Notification authorization denied: \(error.localizedDescription)") }
        }
        UNUserNotificationCenter.current().delegate = self
        
        bleBattery.startScan()
        btdBattery.startScan()
        IDeviceBattery.shared.startScan()

        // Fixes issue #78 (per-device battery alerts never arriving): batteryAlert() (in
        // BatteryAlertView.swift) is the function that actually checks each device's
        // configured low/full battery alert and fires the notification - but the only place
        // it was ever called from was ContentView.swift's ".onReceive(alertTimer)", a
        // SwiftUI view modifier that only runs while that view is actually part of the
        // rendered hierarchy. Same as issue #91's root cause: AirBatteryApp.swift's
        // togglePopover() builds a brand new NSHostingController every time the menu bar
        // popover opens and tears it down when it closes, so battery alerts effectively only
        // ever got checked during the moments the popover happened to be open - never while
        // someone just leaves the app running in the menu bar, which is the normal way to use
        // it. alertTimer itself (a global Timer.publish in Supports.swift) was ticking the
        // whole time regardless - nothing was listening to it outside the popover. Wiring a
        // real, view-independent timer here so alerts get checked on their own schedule.
        _ = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in batteryAlert() }
        batteryAlert()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            AirBatteryModel.writeData()
            _ = AirBatteryModel.singleDeviceName()
            WidgetCenter.shared.reloadAllTimelines()
        }
        
        //menu.delegate = self
        //statusMenu.delegate = self
        statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Re: issue #182 - the main status item never had an autosaveName, which is what
        // macOS (and third-party menu bar managers like Ice, built on the same mechanism)
        // use to remember an item's position/visibility across launches. Without it, every
        // relaunch this item has no persistent identity, which is exactly the kind of item
        // Ice's default behavior tends to push into its hidden section. This doesn't
        // guarantee Ice will behave differently (that's still ultimately Ice's own logic),
        // but it gives the system something real to persist instead of nothing.
        statusBarItem.autosaveName = "AirBatteryMainStatusItem"
        //statusBarItem.menu = statusMenu
        if let button = statusBarItem.button {
            button.target = self
            let ib = getPowerState()
            let iconView = NSHostingView(rootView: mainBatteryView())
            var initialWidth: CGFloat = 36
            if ib.hasBattery && (ud.stringArray(forKey: "pinnedList") ?? []).contains("@MacInternalBattery") {
                initialWidth = 42
                let logoPosition = ud.string(forKey: "menuBarLogoPosition") ?? "left"
                let labelStyle = ud.string(forKey: "menuBarLabelStyle") ?? "icon"
                if ud.bool(forKey: "showMacBookLogo"), labelStyle != "none" {
                    if labelStyle == "text" {
                        let name = ib2ab(ib).deviceName
                        let labelWidth = menuBarLabelWidth(name, fontSize: logoPosition == "left" || logoPosition == "right" ? 11 : 9)
                        if logoPosition == "left" || logoPosition == "right" {
                            initialWidth += labelWidth + 2
                        } else {
                            initialWidth = max(initialWidth, labelWidth + 4)
                        }
                    } else if logoPosition == "left" || logoPosition == "right" {
                        initialWidth += 19
                    }
                }
            }
            iconView.frame = NSRect(x: 0, y: 0, width: initialWidth, height: 21.5)
            button.image = NSImage()
            button.addSubview(iconView)
            // Deferred to the next run loop tick - setting the button's own frame right after
            // adding a subview to it was forcing a synchronous re-layout of the status bar
            // button while the system was still mid-layout on it during app launch, which is
            // what was triggering the "-layoutSubtreeIfNeeded on a view which is already being
            // laid out" warning right at startup.
            DispatchQueue.main.async {
                button.frame = iconView.frame
            }
            button.action = #selector(togglePopover(_ :))
        }
        statusBarItem.isVisible = !(showOn == "dock" || showOn == "none")
        NSApp.dockTile.contentView = NSHostingView(rootView: MultiBatteryView())
        NSApp.dockTile.display()
        if nearCast {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                netcastService.refeshAll()
            }
        }
    }
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        let opts: ProcessInfo.ActivityOptions = [.automaticTerminationDisabled, .suddenTerminationDisabled]
        keepAliveActivity = ProcessInfo.processInfo.beginActivity(options: opts, reason: "AirBattery menu bar monitoring")

        // This app has no main menu (no WindowGroup, manual Settings window), so the
        // SwiftUI .commands shortcut alone never fires. A local monitor is the reliable
        // path for Command-Comma while the app is active.
        cmdCommaMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, NSApp.modalWindow == nil {
                if event.charactersIgnoringModifiers == "," {
                    openSettingPanel()
                    return nil
                }
                if event.charactersIgnoringModifiers == "q" {
                    NSApp.terminate(nil)
                    return nil
                }
            }
            return event
        }

        if showOn == "dock" || showOn == "both" {
            let tipID = "ab.docktile-power.note"
            let never = ud.stringArray(forKey: "neverRemindMe") ?? []
            if !never.contains(tipID) {
                let alert = createAlert(title: "AirBattery Tips".local, message: "Displaying AirBattery on the Dock will consume more power, it is better to use Menu Bar mode or Widgets.".local, button1: "Don't remind me again", button2: "OK")
                if alert.runModal() == .alertFirstButtonReturn { ud.setValue(never + [tipID], forKey: "neverRemindMe") }
            }
        }
        
        if readBTHID {
            let tipID = "ab.third-party-device.note"
            let never = ud.stringArray(forKey: "neverRemindMe") ?? []
            if !never.contains(tipID) {
                let alert = createAlert(title: "AirBattery Tips".local, message: "If some of your devices shows battery level in the Bluetooth menu, but AirBattery doesn't find it. Try disconnecting and reconnecting it, and wait a few minutes.".local, button1: "Don't remind me again", button2: "OK")
                if alert.runModal() == .alertFirstButtonReturn { ud.setValue(never + [tipID], forKey: "neverRemindMe") }
            }
            // Bootstrap Enhanced HID scan incrementally with a short initial window
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                LogReader.shared.run(.bootstrap)
            }
        }

        // Addresses issue #136 and its duplicates (Apple Watch, and other users' "S10"-style
        // reports, not being detected even though every other device is) - this isn't
        // actually a bug. Per the project owner's own explanation on that issue: Watch battery
        // can only ever be read through the paired iPhone's WiFi-sync connection (the
        // "comptest" tool call in IDeviceBattery.swift), never through Bluetooth - so if
        // someone has iPhone detection set to Bluetooth-only, the Watch will never appear no
        // matter what, since AirBattery never even asks the phone about it in that mode. The
        // one-time fix is connecting the iPhone to the Mac by cable once, tapping "Trust This
        // Computer" on the phone, then unplugging - that establishes the WiFi-sync pairing
        // this needs. Surfacing that as an upfront tip (like the existing third-party-device
        // one above) instead of leaving people to stumble onto the GitHub issue to learn it.
        if readIDevice {
            let tipID = "ab.watch-wifi-sync.note"
            let never = ud.stringArray(forKey: "neverRemindMe") ?? []
            if !never.contains(tipID) {
                // Fixes issue #95 (Apple Pencil half): the Watch-visibility explanation below
                // was already covering the most common cause reported in that thread, but
                // several commenters in the same issue also couldn't see their Pencil's
                // battery even with the Watch fixed - because reading Pencil battery is a beta
                // toggle (readPencil, in Settings -> Nearbility) that's OFF by default and not
                // mentioned anywhere else in the UI, so it's easy to never discover. Folding a
                // mention of it into this same one-time tip instead of leaving people to find
                // it by luck or by filing another issue.
                let alert = createAlert(title: "AirBattery Tips".local, message: "To see your Apple Watch's battery, connect your iPhone to this Mac with a cable once and tap \"Trust This Computer\" on the phone, then you can unplug it. Watch battery can only be read through this WiFi-sync pairing, not Bluetooth, so it may not appear until this is done.\n\nTo see your Apple Pencil's battery, turn on \"Apple Pencil from your iPad\" in Settings > Nearbility - it's off by default.".local, button1: "Don't remind me again", button2: "OK")
                if alert.runModal() == .alertFirstButtonReturn { ud.setValue(never + [tipID], forKey: "neverRemindMe") }
            }
        }
    }
    
    func applicationDidResignActive(_ notification: Notification) {
        // Covers the case where the dropdown is front but not key (e.g. it never got key
        // status), so resignKey alone would not fire and the window would stay on screen.
        menuPopover.orderOut(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let act = keepAliveActivity { ProcessInfo.processInfo.endActivity(act) }

        _ = process(path: "/usr/bin/killall", arguments: ["idevicesyslog"], timeout: 2)
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    
    @objc func onDisplayWake() {
        if readBTHID {
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                LogReader.shared.run(.wake)
            }
        }
    }
    
    @objc func deviceIsConnected(notification: IOBluetoothUserNotification, fromDevice device: IOBluetoothDevice) {
        if readBTHID {
            let now = Date()
            if now.timeIntervalSince(startTime) >= 10 {
                if let name = device.name, let macAdd = device.addressString {
                    if AirBatteryModel.checkIfBlocked(name: name) { return }
                    //if let prefix = getFirstNCharacters(of: macAdd, count: 8) {
                        print("ℹ️ \(name) (\(macAdd)) connected")
                        deviceConnectQueue.async {
                            usleep(2500000)
                            if !device.isAppleDevice {
                                SPBluetoothDataModel.shared.refeshData { _ in
                                    LogReader.shared.run(.connect)
                                    MagicBattery.shared.getIOBTBattery()
                                    MagicBattery.shared.getOtherBTBattery()
                                }
                            } else {
                                if let device = AirBatteryModel.getByName(name) {
                                    if ["Trackpad", "Keyboard", "MMouse", "Mouse"].contains(device.deviceType) {
                                        SPBluetoothDataModel.shared.refeshData { _ in MagicBattery.shared.scanDevices() }
                                    }
                                } else {
                                    SPBluetoothDataModel.shared.refeshData { _ in MagicBattery.shared.scanDevices() }
                                }
                            }
                        }
                    //}
                }
            }
        }
    }
    
    
    @objc func togglePopover(_ sender: Any?) {
        if menuPopover.isVisible {
            menuPopover.orderOut(nil)
            return
        }
        let sourceButton = (sender as? NSStatusBarButton) ?? statusBarItem.button
        guard let button = sourceButton, let buttonWindow = button.window else { return }

        var allDevices = AirBatteryModel.getAll()
        let ibStatus = InternalBattery.status
        if ibStatus.hasBattery { allDevices = insertInternalBattery(into: allDevices, entry: ib2ab(ibStatus)) }

        // 10pt clear margin gives the SwiftUI card's shadow room; the card itself owns the
        // rounded background, so no NSPopover Liquid Glass chrome is involved.
        let hosting = NSHostingView(rootView: popover(fromDock: false, allDevice: allDevices).padding(10))
        var size = hosting.fittingSize
        if size.width < 1 { size.width = 372 }
        if size.height < 1 { size.height = 300 }
        hosting.frame = NSRect(origin: .zero, size: size)
        menuPopover.contentView = hosting
        menuPopover.setContentSize(size)

        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var origin = NSPoint(x: buttonRect.midX - size.width / 2,
                             y: buttonRect.minY - size.height - 2)
        if let screen = buttonWindow.screen {
            let visible = screen.visibleFrame
            origin.x = max(visible.minX + 8, min(origin.x, visible.maxX - size.width - 8))
            origin.y = max(visible.minY + 8, origin.y)
        }
        menuPopover.setFrameOrigin(origin)
        // A borderless window only becomes key when its app is active. Without this the
        // dropdown was shown but never key, so it never received resignKey and clicking
        // outside it (the desktop, another app) left it on screen. Activating first makes
        // MenuBarPopoverWindow.resignKey order it out like a native menu.
        NSApp.activate(ignoringOtherApps: true)
        menuPopover.makeKeyAndOrderFront(nil)
        popoverResizeHandler = { [weak hosting] in
            guard let hosting else { return }
            var newSize = hosting.fittingSize
            if newSize.width < 1 { newSize.width = 372 }
            if newSize.height < 1 { newSize.height = 300 }
            menuPopover.setContentSize(newSize)
            var origin = NSPoint(x: buttonRect.midX - newSize.width / 2, y: buttonRect.minY - newSize.height - 2)
            if let screen = buttonWindow.screen {
                let visible = screen.visibleFrame
                origin.x = max(visible.minX + 8, min(origin.x, visible.maxX - newSize.width - 8))
                origin.y = max(visible.minY + 8, origin.y)
            }
            menuPopover.setFrameOrigin(origin)
        }
    }
    
    @objc func handleURLEvent(_ event: NSAppleEventDescriptor, replyEvent: NSAppleEventDescriptor) {
        if let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
           let url = URL(string: urlString) {
            if url.scheme == "airbattery"{
                switch url.host {
                case "writedata" :
                    print("Writing data to disk...")
                    AirBatteryModel.writeData()
                case "reloadwingets" :
                    print("Reloading all widgets...")
                    AirBatteryModel.writeData()
                    WidgetCenter.shared.reloadAllTimelines()
                default: print("Unknow command!")
                }
            }
        }
    }
     
    @objc func openAbout() {
        openAboutPanel()
    }
    
    @objc func openSetting() {
        openSettingPanel()
    }
    
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        dockWindow.orderOut(nil)
        return menu
    }
}

class NNSWindow: NSWindow {
    override var canBecomeKey: Bool {
        return true
    }
}

class AutoHideWindow: NSWindow {
    override var canBecomeKey: Bool {
        return true
    }
    
    override func resignKey() {
        super.resignKey()
        self.orderOut(nil)
    }
}

// Replaces NSPopover for the menu bar dropdown: NSPopover's Liquid Glass chrome has a fixed
// 20pt corner radius on macOS 26 that cannot be changed through public API. The SwiftUI card
// already draws its own smaller rounded background, so use a plain transparent window for it.
final class MenuBarPopoverWindow: NSWindow {
    var isShown: Bool { isVisible }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeKey: Bool { true }

    // Native menus close on any click outside them. The window cannot rely on resignKey
    // alone for that: a borderless status item window may never become key, so no resignKey
    // is ever sent. A global mouse monitor sees clicks in other apps and the desktop
    // regardless, and it does not see clicks inside this app, so the status item's own
    // toggle still works.
    private var outsideClickMonitor: Any?

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.orderOut(nil)
            }
        }
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    override func performClose(_ sender: Any?) {
        orderOut(nil)
    }
}

extension NSImage {
    func resized(to maxSize: NSSize) -> NSImage {
        let aspectWidth = maxSize.width / self.size.width
        let aspectHeight = maxSize.height / self.size.height
        let aspectRatio = min(aspectWidth, aspectHeight)
        
        let newSize = NSSize(width: self.size.width * aspectRatio, height: self.size.height * aspectRatio)
        
        let newImage = NSImage(size: newSize)
        newImage.lockFocus()
        self.draw(in: NSRect(origin: .zero, size: newSize),
                  from: NSRect(origin: .zero, size: self.size),
                  operation: .sourceOver,
                  fraction: 1.0)
        newImage.unlockFocus()
        
        return newImage
    }
}

public extension UserDefaults {
    func set<T: Codable>(object: T, forKey: String) {
        if let jsonData = try? JSONEncoder().encode(object) {
            set(jsonData, forKey: forKey)
        }
    }
    
    func get<T: Codable>(objectType: T.Type, forKey: String) -> T? {
        guard let result = value(forKey: forKey) as? Data else {
            return nil
        }

        return try? JSONDecoder().decode(objectType, from: result)
    }
}

// Pinned menu bar devices use the same renderer as the main menu bar battery. menuBarBatteryView
// (BatteryView.swift) combines the device logo and battery in the configured position, rendered
// to a single NSImage via SwiftUI's ImageRenderer and set as the button image. Falls back to
// the plain text title only if rendering fails.
// @MainActor: ImageRenderer (used below) is main-thread-only in newer SDKs, and this function
// touches NSStatusBarButton UI directly, which was always supposed to be main-thread-only too -
// this just makes that requirement explicit instead of implicit.
@MainActor
func setPinnedButtonBatteryDisplay(_ button: NSStatusBarButton, device: Device) {
    // ImageRenderer requires macOS 13+, always true now that the minimum deployment target is 14.0.
    // ImageRenderer does not inherit the status bar's appearance, so pick it explicitly;
    // otherwise the percentage text renders black on a dark menu bar.
    let scheme: ColorScheme = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    let highlighted = ud.string(forKey: "highlightedDevice") == device.deviceName
    let cacheKey = [device.deviceName, "\(device.batteryLevel)", "\(device.isCharging)", "\(device.isCharged)", "\(device.acPowered)", "\(device.lowPower)", "\(highlighted)", "\(scheme == .dark)", "\(ud.bool(forKey: "colorfulBattery"))", "\(ud.bool(forKey: "iosBatteryStyle"))", ud.string(forKey: "batteryPercent") ?? "", "\(ud.object(forKey: "hideLevel") as? Int ?? 90)", ud.string(forKey: "menuBarLabelStyle") ?? "", ud.string(forKey: "menuBarLogoPosition") ?? ""].joined(separator: "|")
    if pinnedRenderCache[device.deviceName] == cacheKey { return }
    pinnedRenderCache[device.deviceName] = cacheKey
    let content = menuBarBatteryView(item: device, showLabel: true, forceColorful: highlighted)
        .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: content)
    renderer.scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    if let barImage = renderer.nsImage {
        button.image = barImage
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.attributedTitle = NSAttributedString(string: "")
        button.setAccessibilityLabel(device.deviceName)
        return
    }
    if let iconImage = NSImage(named: getDeviceIcon(device)) {
        let image = iconImage.resized(to: NSSize(width: 17, height: 17))
        image.isTemplate = true
        button.image = image
    }
    button.imagePosition = .imageLeft
    button.imageScaling = .scaleProportionallyDown
    button.title = "\(device.batteryLevel)\(device.isCharging != 0  ? "⚡︎" : "%")"
}

@MainActor
func refeshPinnedBar(unpin: String? = nil) {
    var pinnedList = ud.stringArray(forKey: "pinnedList") ?? []
    if let unpin = unpin { pinnedList.removeAll(where: { $0 == unpin }) }
    if !pinnedList.contains(where: { $0 != "@MacInternalBattery" }) && pinnedItems.isEmpty { return }
    var allDevices = AirBatteryModel.getAll()
    let ncFiles = getFiles(withExtension: "json", in: ncFolder)
    for ncFile in ncFiles { allDevices += AirBatteryModel.ncGetAll(url: ncFile) }
    // Exclude sentinel name so sentinel-named peer/BT device never matches local Mac pin.
    let pinnedDevices = allDevices.filter({ $0.deviceName != "@MacInternalBattery" && pinnedList.contains($0.deviceName) })
    let manualOrder = ud.string(forKey: "deviceSortOrder") == "manual"
    let currentNames = pinnedItems.compactMap({ $0.button?.toolTip })
    let desiredNames: [String]
    if manualOrder {
        desiredNames = pinnedDevices.map({ $0.deviceName })
    } else {
        // Outside manual mode the pinned icons keep their pin order; sorting only affects
        // the dropdown. Newly pinned devices go to the left, as they did before.
        let pinnedNames = Set(pinnedDevices.map({ $0.deviceName }))
        let kept = currentNames.filter({ pinnedNames.contains($0) })
        desiredNames = Array(pinnedDevices.map({ $0.deviceName }).filter({ !kept.contains($0) }).reversed()) + kept
    }
    let desiredDevices = desiredNames.compactMap { name in pinnedDevices.first(where: { $0.deviceName == name }) }

    if currentNames != desiredNames {
        pinnedRenderCache.removeAll()
        for item in pinnedItems { NSStatusBar.system.removeStatusItem(item) }
        pinnedItems.removeAll()
        // New status items appear left of existing ones, so create them right-to-left.
        for device in desiredDevices.reversed() {
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            // Re: issue #182 - a stable autosaveName gives the system (and Ice, etc.) a
            // persistent identity for the item. Manual order relies on creation order instead:
            // a remembered position would override it after relaunch.
            if !manualOrder { statusItem.autosaveName = "AirBatteryPinned.\(device.deviceName)" }
            if let button = statusItem.button {
                setPinnedButtonBatteryDisplay(button, device: device)
                button.toolTip = device.deviceName
                button.target = NSApp.delegate as? AppDelegate
                button.action = #selector(AppDelegate.togglePopover(_:))
            }
            pinnedItems.insert(statusItem, at: 0)
        }
        return
    }

    for device in pinnedDevices {
        guard let button = pinnedItems.first(where: { $0.button?.toolTip == device.deviceName })?.button else { continue }
        setPinnedButtonBatteryDisplay(button, device: device)
    }
}
@discardableResult
func ensureLoginItem(enabled: Bool) -> Bool {
    // SMAppService requires macOS 13+, always true now that the minimum deployment target is
    // 14.0 - the legacy SMLoginItemSetEnabled fallback (for macOS <13) is no longer reachable
    // and has been removed.
    do {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        return true
    } catch {
        NSLog("[AirBattery] SMAppService register/unregister failed: \(error.localizedDescription)")
        return false
    }
}

// In-app self-test for the parts unit tests cannot reach: real hardware reads and
// AppKit/UserNotifications side effects. Run the app binary with --selftest. It never
// touches user data (named pasteboard, temp file) and exits 0 or 1.
enum SelfTest {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    static func runIfRequested() {
        guard CommandLine.arguments.contains("--selftest") else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        var failures = 0

        func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            if !condition() { throw Failure(description: message) }
        }
        func check(_ name: String, _ body: () throws -> Void) {
            do {
                try body()
                print("PASS \(name)")
            } catch {
                failures += 1
                print("FAIL \(name): \(error)")
            }
        }

        check("power source read") {
            let status = InternalBattery.status
            try expect((0...100).contains(status.batteryLevel), "battery level \(status.batteryLevel) is outside 0...100")
        }

        check("pasteboard round-trip") {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.callieskye.AirBattery.selftest"))
            pasteboard.clearContents()
            let value = "selftest-\(UUID().uuidString)"
            try expect(pasteboard.setString(value, forType: .string), "could not write to the pasteboard")
            try expect(pasteboard.string(forType: .string) == value, "pasteboard read-back mismatch")
            pasteboard.clearContents()
        }

        check("menu bar symbols exist") {
            for symbol in ["bolt.square.fill", "pin.fill", "pin.circle.fill", "questionmark.circle.fill", "battery.100.bolt"] {
                try expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "missing SF Symbol \(symbol)")
            }
        }

        check("widget data path") {
            let url = AirBatteryModel.getJsonURL()
            try expect(url.isFileURL && url.lastPathComponent == "data.json", "unexpected widget data path \(url.path)")
            try expect(url.path.contains(AirBatteryModel.key), "widget data path misses container \(AirBatteryModel.key)")
        }

        check("widget data round-trip in temp directory") {
            let url = fd.temporaryDirectory.appendingPathComponent("airbattery-selftest-\(UUID().uuidString).json")
            defer { try? fd.removeItem(at: url) }
            let device = Device(deviceID: "selftest", deviceType: "Mac", deviceName: "Selftest", batteryLevel: 50, isCharging: 0, lastUpdate: 0)
            try JSONEncoder().encode([device]).write(to: url)
            let list = AirBatteryModel.readData(url: url)
            try expect(list.count == 1 && list.first?.deviceName == "Selftest", "read back \(list.count) device(s)")
        }

        check("notification settings reachable") {
            let semaphore = DispatchSemaphore(value: 0)
            UNUserNotificationCenter.current().getNotificationSettings { _ in semaphore.signal() }
            try expect(semaphore.wait(timeout: .now() + 5) == .success, "no reply within 5 s")
        }

        print(failures == 0 ? "SELFTEST PASSED" : "SELFTEST FAILED (\(failures) failure(s))")
        exit(failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
    }
}
