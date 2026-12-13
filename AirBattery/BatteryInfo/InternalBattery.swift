//
//  BatteryInfo.swift
//  AirBattery
//
//  Created by apple on 2023/9/7.
//

import Foundation
import IOKit.ps

struct iBattery: Equatable {
    var hasBattery: Bool
    var isCharging: Bool
    var isCharged: Bool
    var acPowered: Bool
    var timeLeft: String
    var batteryLevel: Int
    var lowPower: Bool = false
    // Deep fields populated by getPowerState() from the full InternalBattery read.
    // All defaulted so existing memberwise call sites keep compiling unchanged.
    var health: Double? = nil
    var cycleCount: Int? = nil
    var designCapacity: Int? = nil
    var rawMaxCapacity: Int? = nil
    var rawCurrentCapacity: Int? = nil
    var fullChargeCapacity: Int? = nil
    var remainingCapacity: Int? = nil
    var serial: String? = nil
    var adapterWatts: Int? = nil
    var systemLoadWatts: Double? = nil
    var watts: Double? = nil
    var voltage: Double? = nil
    var temperature: Double? = nil
    var manufacturer: String? = nil
    var manufactureDate: Date? = nil
}

class InternalBattery {
    private static let statusLock = NSLock()
    private static var _status: iBattery = getPowerState()
    // Written from the 1 Hz battery timer on main and read from background scan and
    // Nearcast threads. A plain static var let those reads race the write.
    static var status: iBattery {
        get {
            statusLock.lock()
            defer { statusLock.unlock() }
            return _status
        }
        set {
            statusLock.lock()
            _status = newValue
            statusLock.unlock()
        }
    }
    
    // Last full read, populated by getBatteryData() on every getInternalBattery() call.
    // Settings reads this instead of spawning a second IOKit pass on appear.
    private static let deepLock = NSLock()
    private static var _deepStatus: InternalBattery?
    static var deepStatus: InternalBattery? {
        get {
            deepLock.lock()
            defer { deepLock.unlock() }
            return _deepStatus
        }
        set {
            deepLock.lock()
            _deepStatus = newValue
            deepLock.unlock()
        }
    }

    var name: String?
    var timeToFull: Int?
    var timeToEmpty: Int?
    var manufacturer: String?
    var manufactureDate: Date?
    var currentCapacity: Int?
    var maxCapacity: Int?
    // Separate from maxCapacity above: maxCapacity is intentionally preferred from the
    // IOPowerSources percentage-based pair (see getBatteryData() below) to fix the
    // charge-limit-inflated-percentage bug, but that means it's NOT in the same units as
    // designCapacity (which is always raw mAh from the IORegistry). Dividing the two for the
    // health calculation was producing nonsense (e.g. reading ~2% instead of ~90%+) whenever
    // maxCapacity came from that percentage-based source. rawMaxCapacity is always the raw
    // IORegistry "MaxCapacity" value (mAh), matching designCapacity's units, so health's
    // ratio is actually comparable.
    var rawMaxCapacity: Int?
    var designCapacity: Int?
    var cycleCount: Int?
    var designCycleCount: Int?
    var acPowered: Bool?
    var isCharging: Bool?
    var isCharged: Bool?
    var amperage: Int?
    var voltage: Double?
    var watts: Double?
    var temperature: Double?
    var serial: String?
    var rawCurrentCapacity: Int?
    var nominalChargeCapacity: Int?
    var fullChargeCapacity: Int?
    var remainingCapacity: Int?
    var instantAmperage: Int?
    var adapterWatts: Int?
    var adapterDescription: String?
    var adapterVoltage: Int?
    var telemetryBatteryWatts: Double?
    var systemLoadWatts: Double?

    static func batteryHealthCondition(health: Double?) -> String? {
        guard let health else { return nil }
        if health >= 80 { return "Good" }
        if health >= 60 { return "Service Recommended" }
        return "Replace Soon"
    }

    static func parseAdapterWatts(_ dict: [String: Any]) -> Int? {
        guard let watts = (dict["Watts"] as? NSNumber)?.intValue, watts > 0 else { return nil }
        return watts
    }

    static func adapterWatts(from value: Any?) -> Int? {
        if let dict = value as? [String: Any] { return parseAdapterWatts(dict) }
        if let array = value as? [Any], let first = array.first as? [String: Any] { return parseAdapterWatts(first) }
        return nil
    }

    static func milliwattsToWatts(_ value: Double?) -> Double? {
        value.map { $0 / 1000.0 }
    }

    static func nestedInt(_ dict: [String: Any]?, _ key: String) -> Int? {
        guard let dict else { return nil }
        if let number = dict[key] as? NSNumber { return number.intValue }
        return dict[key] as? Int
    }

    var charge: Double? {
        get {
            if let current = self.currentCapacity,
               let max = self.maxCapacity, max > 0 {
                return (Double(current) / Double(max)) * 100.0
            }
            return nil
        }
    }

    var health: Double? {
        get {
            // Uses rawMaxCapacity (raw mAh), not maxCapacity (which can be percentage-based -
            // see the comment on rawMaxCapacity's declaration above) so this ratio is actually
            // comparing like units to designCapacity.
            if let design = self.designCapacity, design > 0,
               let current = self.rawMaxCapacity {
                return (Double(current) / Double(design)) * 100.0
            }
            return nil
        }
    }

    var timeLeft: String {
        get {
            if let isCharging = self.isCharging {
                if let isCharged = self.isCharged { if isCharged { return "∞" } }
                if let minutes = isCharging ? self.timeToFull : self.timeToEmpty {
                    if minutes <= 0 { return "…" }
                    return String(format: "%.2d:%.2d", minutes / 60, minutes % 60)
                }
            }
            return "…"
        }
    }

    var timeRemaining: Int? {
        get {
            if let isCharging = self.isCharging {
                return isCharging ? self.timeToFull : self.timeToEmpty
            }
            return nil
        }
    }
}

class InternalFinder {
    private var serviceInternal: io_connect_t = 0 // io_object_t
    private var internalChecked: Bool = false
    private var hasInternalBattery: Bool = false

    public init() { }

    public var batteryPresent: Bool {
        get {
            if !self.internalChecked {
                let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
                let sources = snapshot.flatMap { IOPSCopyPowerSourcesList($0)?.takeRetainedValue() as? [CFTypeRef] }

                self.hasInternalBattery = (sources?.count ?? 0) > 0
                self.internalChecked = true
            }

            return self.hasInternalBattery
        }
    }

    fileprivate func open() {
        // Minimum deployment target is now macOS 14.0, so the pre-macOS-12 fallback is dead code.
        self.serviceInternal = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    }

    fileprivate func close() {
        // Fixes issue #207 (kernel logs a pair of EXC_GUARD mach port violations every
        // second AirBattery runs). Root cause: open() above gets serviceInternal from
        // IOServiceGetMatchingService(), a plain registry lookup that returns an io_object_t -
        // it was never opened via IOServiceOpen(), so there is no user-client connection to
        // close. IOServiceClose() expects a handle obtained through IOServiceOpen(); calling
        // it on a handle that never went through that path is exactly the kind of "guard
        // mismatch" the kernel's EXC_GUARD mechanism flags (type=0x1 GUARD_TYPE_MACH_PORT,
        // flavor=0x200 kGUARD_EXC_INCORRECT_GUARD). This ran once per second via mainTimer
        // (Timer.publish(every: 1...) in Supports.swift, consumed by mainBatteryView's
        // .onReceive(mainTimer) -> getPowerState() -> getInternalBattery() -> open()/close()
        // on every tick) - matching the reporter's exact 1 Hz timing, and explaining why none
        // of the five read-toggle settings (readBTHID/readIDevice/readPencil/readBLEDevice/
        // readBTDevice) changed anything: this path is entirely separate from all of them.
        // The correct teardown for a plain IOServiceGetMatchingService() handle is just
        // IOObjectRelease() - no IOServiceClose() call needed or correct here.
        IOObjectRelease(self.serviceInternal)

        self.serviceInternal = 0
    }

    func getInternalBattery() -> InternalBattery? {
        self.open()

        if self.serviceInternal == 0 {
            return nil
        }

        let battery = self.getBatteryData()

        self.close()

        return battery
    }

    fileprivate func getBatteryData() -> InternalBattery {
        let battery = InternalBattery()

        // Any of these IOKit calls can return NULL. Treat that as "no data" instead of
        // crashing the scan on a machine or moment where the power-source snapshot is empty.
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return battery
        }

        for ps in sources {
            // Fetch the information for a given power source out of our snapshot.
            // A source that is not a dictionary is skipped instead of crashing the read.
            guard let description = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue(),
                  let info = description as? [String: Any] else { continue }

            // Pull out the name and capacity
            battery.name = info[kIOPSNameKey] as? String

            battery.timeToEmpty = (info[kIOPSTimeToEmptyKey] as? NSNumber)?.intValue
            battery.timeToFull = (info[kIOPSTimeToFullChargeKey] as? NSNumber)?.intValue
            if let t = battery.timeToEmpty, t < 0 || t == 65535 { battery.timeToEmpty = nil }
            if let t = battery.timeToFull, t < 0 || t == 65535 { battery.timeToFull = nil }

            // Prefer the capacity pair from this power-source description over the raw
            // AppleSmartBattery registry properties fetched below. This is the same pair
            // macOS itself uses to compute the percentage shown in the menu bar and System
            // Settings. The raw registry "CurrentCapacity"/"MaxCapacity" keys fetched further
            // down can diverge from that when a battery charge limit (e.g. an 80% cap) is
            // configured, since on some macOS versions "MaxCapacity" there reflects the
            // user's configured ceiling rather than the battery's true full capacity — dividing
            // by that shrunken "max" inflates the computed percentage above what's actually
            // charged (e.g. reading as 84-89% while the OS itself, and the configured limit,
            // says 80%). Falling back to the raw registry values only if this pair is missing.
            if let ic = (info[kIOPSCurrentCapacityKey] as? NSNumber)?.intValue { battery.currentCapacity = ic }
            if let im = (info[kIOPSMaxCapacityKey] as? NSNumber)?.intValue { battery.maxCapacity = im }
        }

        // Capacities (fallback only — see preferred source above)
        if battery.currentCapacity == nil { battery.currentCapacity = self.getIntValue("CurrentCapacity" as CFString) }
        if battery.maxCapacity == nil { battery.maxCapacity = self.getIntValue("MaxCapacity" as CFString) }
        // DesignCapacity is unrelated to the charge-limit issue above (used only for the
        // separate battery *health* calculation), so it still comes from the raw registry.
        battery.designCapacity = self.getIntValue("DesignCapacity" as CFString)
        // First attempt at this fix used "MaxCapacity" here, assuming the raw registry key
        // was mAh-based like it apparently used to be. Confirmed via `ioreg -c
        // AppleSmartBattery -r` on an actual Apple Silicon Mac that this is now WRONG:
        // "MaxCapacity" reads 100 there too (a percentage), at every level, not just the
        // IOPowerSources pair. The real mAh figure on Apple Silicon lives under
        // "AppleRawMaxCapacity" instead (confirmed alongside "DesignCapacity" in the same
        // registry dump - both clearly mAh-scale numbers in the thousands). Falling back to
        // "MaxCapacity" only if AppleRawMaxCapacity isn't present, for older Intel Macs where
        // that key may not exist but "MaxCapacity" was allegedly still mAh-based.
        battery.rawMaxCapacity = self.getIntValue("AppleRawMaxCapacity" as CFString) ?? self.getIntValue("MaxCapacity" as CFString)

        // Battery Cycles
        // Fixes issue #152 (cycle count/health show as null on some M2 MacBook Air units,
        // while the exact same code works fine on Intel and M1 Macs). This is a known Apple
        // Silicon quirk: on some machines/macOS-firmware combinations, Apple moved a chunk of
        // the AppleSmartBattery properties - including CycleCount - out of the flat top-level
        // registry keys this class reads via getIntValue(), into a nested "BatteryData"
        // dictionary property instead. Reading "CycleCount" directly then returns nil, even
        // though the value is still present just one level deeper. Falling back to look inside
        // that nested dictionary if the flat top-level key comes back empty - this can only
        // help (machines where the flat key already works are untouched, since the fallback
        // only runs when the primary lookup returns nil).
        battery.cycleCount = self.getIntValue("CycleCount" as CFString) ?? self.getNestedIntValue("BatteryData" as CFString, "CycleCount")
        battery.designCycleCount = self.getIntValue("DesignCycleCount9C" as CFString) ?? self.getNestedIntValue("BatteryData" as CFString, "DesignCycleCount9C")

        // Plug
        battery.acPowered = self.getBoolValue("ExternalConnected" as CFString)
        battery.isCharging = self.getBoolValue("IsCharging" as CFString)
        battery.isCharged = self.getBoolValue("FullyCharged" as CFString)

        // Power
        battery.amperage = self.getIntValue("Amperage" as CFString)
        battery.voltage = self.getVoltage()

        // Various
        battery.temperature = self.getTemperature()

        // Manufaction
        battery.manufacturer = self.getStringValue("Manufacturer" as CFString)
        battery.manufactureDate = self.getManufactureDate()

        // Deep fields for Settings detail rows. Every key is optional-chained: Apple Silicon
        // lacks Temperature/Manufacturer/ManufactureDate, Intel may lack the telemetry and
        // nested BatteryData shapes. Nil simply hides the row.
        battery.serial = self.getStringValue("Serial" as CFString)
        let batteryData = self.getDictValue("BatteryData" as CFString)
        battery.rawCurrentCapacity = InternalBattery.nestedInt(batteryData, "AppleRawCurrentCapacity") ?? self.getIntValue("AppleRawCurrentCapacity" as CFString)
        battery.nominalChargeCapacity = InternalBattery.nestedInt(batteryData, "NominalChargeCapacity")
        battery.remainingCapacity = InternalBattery.nestedInt(batteryData, "RemainingCapacity")
        battery.fullChargeCapacity = InternalBattery.nestedInt(batteryData, "FullChargeCapacity") ?? battery.rawMaxCapacity
        battery.instantAmperage = self.getIntValue("InstantAmperage" as CFString)
        if let adapterDetails = self.getDictValue("AdapterDetails" as CFString) {
            battery.adapterWatts = InternalBattery.parseAdapterWatts(adapterDetails)
            battery.adapterDescription = adapterDetails["Description"] as? String
            battery.adapterVoltage = InternalBattery.nestedInt(adapterDetails, "AdapterVoltage")
        }
        if battery.adapterWatts == nil {
            battery.adapterWatts = InternalBattery.adapterWatts(from: self.getAnyValue("AppleRawAdapterDetails" as CFString))
        }
        if battery.adapterWatts == nil, let adapterInfo = self.getIntValue("AdapterInfo" as CFString), adapterInfo > 0 {
            battery.adapterWatts = adapterInfo
        }
        if let telemetry = self.getDictValue("PowerTelemetryData" as CFString) {
            battery.systemLoadWatts = InternalBattery.milliwattsToWatts((telemetry["SystemLoad"] as? NSNumber)?.doubleValue)
            battery.telemetryBatteryWatts = InternalBattery.milliwattsToWatts((telemetry["BatteryPower"] as? NSNumber)?.doubleValue)
        }

        if let amperage = battery.amperage,
           let volts = battery.voltage, let isCharging = battery.isCharging {
            let factor: CGFloat = isCharging ? 1 : -1
            let watts: CGFloat = (CGFloat(amperage) * CGFloat(volts)) / 1000.0 * factor

            battery.watts = Double(watts)
        }

        InternalBattery.deepStatus = battery
        return battery
    }

    fileprivate func getIntValue(_ identifier: CFString) -> Int? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, identifier, kCFAllocatorDefault, 0) {
            return (value.takeRetainedValue() as? NSNumber)?.intValue
        }

        return nil
    }

    // Support for issue #152: some AppleSmartBattery properties on certain Apple Silicon
    // Macs live inside a nested dictionary property (e.g. "BatteryData") instead of as a flat
    // top-level key. Looks up a dictionary-typed property by name, then pulls an Int out of it
    // by key.
    fileprivate func getNestedIntValue(_ dictIdentifier: CFString, _ key: String) -> Int? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, dictIdentifier, kCFAllocatorDefault, 0) {
            if let dict = value.takeRetainedValue() as? [String: Any] {
                return dict[key] as? Int
            }
        }

        return nil
    }

    fileprivate func getDictValue(_ identifier: CFString) -> [String: Any]? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, identifier, kCFAllocatorDefault, 0) {
            return value.takeRetainedValue() as? [String: Any]
        }
        return nil
    }

    fileprivate func getAnyValue(_ identifier: CFString) -> Any? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, identifier, kCFAllocatorDefault, 0) {
            return value.takeRetainedValue()
        }
        return nil
    }

    fileprivate func getStringValue(_ identifier: CFString) -> String? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, identifier, kCFAllocatorDefault, 0) {
            return value.takeRetainedValue() as? String
        }

        return nil
    }

    fileprivate func getBoolValue(_ forIdentifier: CFString) -> Bool? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, forIdentifier, kCFAllocatorDefault, 0) {
            return (value.takeRetainedValue() as? NSNumber)?.boolValue
        }

        return nil
    }

    fileprivate func getTemperature() -> Double? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, "Temperature" as CFString, kCFAllocatorDefault, 0) {
            if let number = value.takeRetainedValue() as? NSNumber { return number.doubleValue / 100.0 }
        }

        return nil
    }

    fileprivate func getDoubleValue(_ identifier: CFString) -> Double? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, identifier, kCFAllocatorDefault, 0) {
            return (value.takeRetainedValue() as? NSNumber)?.doubleValue
        }

        return nil
    }

    fileprivate func getVoltage() -> Double? {
        if let value = getDoubleValue("Voltage" as CFString) {
            return value / 1000.0
        }

        return nil
    }

    fileprivate func getManufactureDate() -> Date? {
        if let value = IORegistryEntryCreateCFProperty(self.serviceInternal, "ManufactureDate" as CFString, kCFAllocatorDefault, 0) {
            guard let number = value.takeRetainedValue() as? NSNumber else { return nil }
            let date = number.intValue

            let day = date & 31
            let month = (date >> 5) & 15
            let year = ((date >> 9) & 127) + 1980

            var components = DateComponents()
            components.calendar = Calendar.current
            components.day = day
            components.month = month
            components.year = year

            return components.date
        }

        return nil
    }
}

