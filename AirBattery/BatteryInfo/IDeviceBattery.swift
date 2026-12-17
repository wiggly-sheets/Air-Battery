//
//  AirBatteryModel.swift
//  AirBattery
//
//  Created by apple on 2024/2/6.
//
import SwiftUI
import Foundation

class IDeviceBattery {
    static var shared: IDeviceBattery = IDeviceBattery()
    
    var scanTimer: Timer?
    private let scanLock = NSLock()
    private var scanRunning = false
    private var scanQueued = false
    private var lastPolled: [String: Double] = [:]
    @AppStorage("readPencil") var readPencil = false
    @AppStorage("readIDevice") var readIDevice = true
    @AppStorage("updateInterval") var updateInterval = 1
    @AppStorage("ideviceRefreshIPhone") var refreshIPhone = 1
    @AppStorage("ideviceRefreshIPad") var refreshIPad = 1
    @AppStorage("ideviceRefreshWatch") var refreshWatch = 1

    /// Per-type poll interval in seconds. The per-type minutes can only extend the
    /// global update interval, never shorten it, so defaults match the old behavior.
    func refreshIntervalSeconds(for type: String) -> Double {
        let minutes: Int
        switch type {
        case "iPad": minutes = refreshIPad
        case "Watch": minutes = refreshWatch
        default: minutes = refreshIPhone
        }
        return Double(max(minutes, updateInterval)) * 60
    }

    func startScan() {
        // Fixes issue #91 (iPad battery not showing, especially after restarting the app):
        // this internal timer was commented out, leaving scanDevices() to run exactly ONCE -
        // right here at launch - for the entire life of the app. The only other place that
        // ever calls it again is ContentView.swift's ".onReceive(dockTimer) { IDeviceBattery.
        // shared.scanDevices() }", but that view is only alive while the menu bar popover is
        // actually open (AirBatteryApp.swift's togglePopover() builds a brand new
        // NSHostingController every time it's shown, and tears it down when it closes) - so an
        // iPad/iPhone/Watch's battery only ever refreshed at launch or during the moments the
        // popover happened to be open. Unlike Magic mice/keyboards (which also get pushed
        // updates from Bluetooth connect/disconnect notifications elsewhere), iDevices connect
        // over WiFi-sync/USB and have no equivalent event-driven trigger, so this was their
        // only path to ever updating - explaining why simply reopening the popover, or
        // physically reconnecting the iPad, was the only thing that ever refreshed it. Restored
        // a real repeating timer, matching the same interval pattern already used by
        // BTDBattery.swift/BLEBattery.swift, so this refreshes on its own regardless of
        // whether the popover is open.
        // Presence checks run often so an intermittent Wi-Fi sync endpoint is caught;
        // full battery reads stay on the per-type refreshIntervalSeconds schedule.
        let interval = TimeInterval(30)
        scanTimer = Timer.scheduledTimer(timeInterval: interval, target: self, selector: #selector(scanDevices), userInfo: nil, repeats: true)
        print("ℹ️ Start scanning iDevice devices...")
        scanDevices()
    }
    
    @objc func scanDevices() {
        // A full pass can take longer than the 5-second dock timer that also calls this.
        // Coalesce instead of stacking threads and helper processes: one pass runs at a
        // time, and any request that arrives meanwhile starts one more pass afterwards.
        scanLock.lock()
        if scanRunning {
            scanQueued = true
            scanLock.unlock()
            return
        }
        scanRunning = true
        scanLock.unlock()

        Thread.detachNewThread {
            while true {
                if self.readIDevice { self.getIDeviceBattery() }

                self.scanLock.lock()
                let rerun = self.scanQueued
                self.scanQueued = false
                if !rerun {
                    self.scanRunning = false
                    self.scanLock.unlock()
                    break
                }
                self.scanLock.unlock()
            }
        }
    }
    
    func getPencil(d: Device, type: String = "") {
        if d.deviceType == "iPad" && readPencil {
            Thread.detachNewThread {
                if let result = process(path: "/bin/bash", arguments: ["\(Bundle.main.resourcePath!)/logReader.sh", "\(Bundle.main.resourcePath!)/libimobiledevice/bin/idevicesyslog", type, d.deviceID], timeout: 11 * self.updateInterval) {
                    if let json = try? JSONSerialization.jsonObject(with: Data(result.utf8), options: []) as? [String: Any] {
                        if let level = json["level"] as? Int, let model = json["model"] as? String, let vendor = json["vendor"] as? String {
                            let status = (json["status"] as? Int) ?? 0
                            print("ℹ️ Pencil of \(d.deviceName): \(result)")
                            AirBatteryModel.updateDevice(Device(deviceID: "Pencil_"+d.deviceID, deviceType: vendor == "Apple" ? "ApplePencil" : "Pencil", deviceName: vendor == "Apple" ? "Apple Pencil".local : "Pencil".local, deviceModel: model, batteryLevel: level, isCharging: status, parentName: d.deviceName, lastUpdate: Date().timeIntervalSince1970))
                        }
                    }
                }
            }
        }
    }
    
    private func pollIDevice(_ id: String, connectType: String, now: Double) {
        if let d = AirBatteryModel.getByID(id),
           !idevicePollDue(lastUpdate: lastPolled[id] ?? 0, now: now, intervalSeconds: refreshIntervalSeconds(for: d.deviceType)) {
            return
        }
        if writeBatteryInfo(id, connectType) {
            lastPolled[id] = now
            if let updated = AirBatteryModel.getByID(id) { getPencil(d: updated, type: connectType) }
        }
    }

    func getIDeviceBattery() {
        let now = Date().timeIntervalSince1970
        if let result = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/idevice_id", arguments: ["-n"], timeout: 10) {
            for id in result.components(separatedBy: .newlines).filter({ !$0.isEmpty }) {
                pollIDevice(id, connectType: "-n", now: now)
            }
        }
        if let result = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/idevice_id", arguments: ["-l"], timeout: 5) {
            for id in result.components(separatedBy: .newlines).filter({ !$0.isEmpty }) {
                pollIDevice(id, connectType: "", now: now)
            }
        }
    }
    
    @discardableResult
    func writeBatteryInfo(_ id: String, _ connectType: String) -> Bool {
        //print("ℹ️ Getting Battery Info for \(id)")
        let lastUpdate = Date().timeIntervalSince1970
        let source: DeviceUpdateSource = connectType == "" ? .usb : .network
        if connectType == "" { _ = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/wificonnection", arguments: ["-u", id, "true"], timeout: 5) }
        guard let deviceInfo = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/ideviceinfo", arguments: [connectType, "-u", id], timeout: 15) else { return false }
        let i = deviceInfo.components(separatedBy: .newlines)
        guard let deviceName = i.filter({ $0.contains("DeviceName") }).first?.components(separatedBy: ": ").last,
              let model = i.filter({ $0.contains("ProductType") }).first?.components(separatedBy: ": ").last,
              let type = i.filter({ $0.contains("DeviceClass") }).first?.components(separatedBy: ": ").last,
              let batteryInfo = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/ideviceinfo", arguments: [connectType, "-u", id, "-q", "com.apple.mobile.battery"], timeout: 15) else { return false }
        let b = batteryInfo.components(separatedBy: .newlines)
        guard
            let levelStr = b.filter({ $0.contains("BatteryCurrentCapacity") }).first?.components(separatedBy: ": ").last?.trimmingCharacters(in: .whitespacesAndNewlines),
            let chargingStr = b.filter({ $0.contains("BatteryIsCharging") }).first?.components(separatedBy: ": ").last?.trimmingCharacters(in: .whitespacesAndNewlines),
            let level = Int(levelStr),
            let charging = Bool(chargingStr)
        else {
            print("⚠️ Failed to parse battery info for \(deviceName), skipping this update")
            return false
        }
        let externalConnected = batteryFlag("ExternalConnected", in: b)
        let fullyCharged = batteryFlag("FullyCharged", in: b)
        let status = ideviceChargingStatus(isCharging: charging, externalConnected: externalConnected, fullyCharged: fullyCharged)
        AirBatteryModel.updateDevice(Device(deviceID: id, deviceType: type, deviceName: deviceName, deviceModel: model, batteryLevel: level, isCharging: status, isCharged: fullyCharged, acPowered: externalConnected || fullyCharged, lastUpdate: lastUpdate), source: source)
        if let watchInfo = process(path: "\(Bundle.main.resourcePath!)/libimobiledevice/bin/comptest", arguments: [id], timeout: 15) {
            let w = watchInfo.components(separatedBy: .newlines)
            if let watchID = w.filter({ $0.contains("Checking watch") }).first?.components(separatedBy: " ").last,
               let watchName = w.filter({ $0.contains("DeviceName") }).first?.components(separatedBy: ": ").last,
               let watchModel = w.filter({ $0.contains("ProductType") }).first?.components(separatedBy: ": ").last,
               let watchLevelStr = w.filter({ $0.contains("BatteryCurrentCapacity") }).first?.components(separatedBy: ": ").last?.trimmingCharacters(in: .whitespacesAndNewlines),
               let watchChargingStr = w.filter({ $0.contains("BatteryIsCharging") }).first?.components(separatedBy: ": ").last?.trimmingCharacters(in: .whitespacesAndNewlines) {
                if let watchLevel = Int(watchLevelStr), let watchCharging = Bool(watchChargingStr) {
                    let watchExternal = batteryFlag("ExternalConnected", in: w)
                    let watchFull = batteryFlag("FullyCharged", in: w)
                    let watchStatus = ideviceChargingStatus(isCharging: watchCharging, externalConnected: watchExternal, fullyCharged: watchFull)
                    AirBatteryModel.updateDevice(Device(deviceID: watchID, deviceType: "Watch", deviceName: watchName, deviceModel: watchModel, batteryLevel: watchLevel, isCharging: watchStatus, isCharged: watchFull, acPowered: watchExternal || watchFull, parentName: deviceName, lastUpdate: lastUpdate), source: source)
                } else {
                    print("⚠️ Failed to parse Watch battery info for \(watchName), skipping this update")
                }
            }
        }
        return true
    }

    private func batteryFlag(_ key: String, in lines: [String]) -> Bool {
        guard let value = lines.first(where: { $0.contains(key) })?.components(separatedBy: ": ").last?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return Bool(value) ?? false
    }
}
