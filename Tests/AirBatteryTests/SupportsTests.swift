import Foundation
import Testing
@testable import AirBatteryCore

@Suite("String, Data and OptionSet helpers")
struct StringDataHelperTests {
    @Test("boolValue parses common Bool spellings", arguments: [
        ("true", true), ("YES", true), ("yes", true), ("1", true), ("9", true),
        ("t", true), ("y", true),
        ("false", false), ("NO", false), ("0", false), ("", false), ("hello", false),
    ])
    func boolValue(_ input: String, _ expected: Bool) {
        #expect(input.boolValue == expected)
    }

    @Test("hexEncodedString is lowercase by default and uppercase on request")
    func hexEncoding() {
        let data = Data([0x0f, 0xa0, 0xff])
        #expect(data.hexEncodedString() == "0fa0ff")
        #expect(data.hexEncodedString(options: .upperCase) == "0FA0FF")
        #expect(Data().hexEncodedString() == "")
    }

    @Test("ascii converts bytes to characters and drops NUL")
    func asciiConversion() {
        #expect(Data([0x41, 0x42, 0x43]).ascii() == "ABC")
        #expect(Data([0x41, 0x00, 0x42]).ascii() == "AB")
        #expect(Data().ascii() == "")
    }

    @Test("RectCorner combines like an OptionSet")
    func rectCorner() {
        let corners: RectCorner = [.topLeft, .bottomRight]
        #expect(corners.contains(.topLeft))
        #expect(corners.contains(.bottomRight))
        #expect(!corners.contains(.topRight))
        #expect(!corners.contains(.bottomLeft))
        #expect(RectCorner.allCorners.rawValue == 15)
    }
}

@Suite("Small pure helpers")
struct PureHelperTests {
    @Test("randomString returns the requested length from the alphanumeric set")
    func randomStringShape() {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        #expect(randomString(length: 0) == "")
        for length in [1, 8, 32] {
            let value = randomString(length: length)
            #expect(value.count == length)
            #expect(value.allSatisfy { allowed.contains($0) })
        }
    }

    @Test("findParentKey walks nested dictionaries and arrays")
    func findParentKeyNested() {
        #expect(findParentKey(forValue: "target", in: ["a": ["b": "target"]]) == "a")
        #expect(findParentKey(forValue: "target", in: ["a": ["b": ["c": "target"]]]) == "b")
        #expect(findParentKey(forValue: "target", in: ["arr": [["x": "target"]]]) == "arr")
        #expect(findParentKey(forValue: "missing", in: ["a": ["b": "target"]]) == nil)
    }

    @Test("getPowerColor thresholds", arguments: [
        (100, false, "my_green"),
        (21, false, "my_green"),
        (20, false, "my_yellow"),
        (11, false, "my_yellow"),
        (10, false, "my_red"),
        (0, false, "my_red"),
        (100, true, "my_orange"),
    ])
    func powerColor(_ level: Int, _ lowPower: Bool, _ expected: String) {
        var device = Device(deviceID: "d", deviceType: "mac", deviceName: "D",
                            batteryLevel: level, isCharging: 0, lastUpdate: 0)
        device.lowPower = lowPower
        #expect(getPowerColor(device) == expected)
    }

    @Test("getMonoNum converts digits and pads two spaces per missing digit")
    func monoNum() {
        let normal = getMonoNum(42)
        #expect(normal.count == 4)
        #expect(normal.hasPrefix("  "))
        #expect(!normal.contains("4"))
        #expect(!normal.contains("2"))
        let wide = getMonoNum(1234, count: 3)
        #expect(wide.count == 4)
        #expect(!wide.hasPrefix(" "))
        #expect(getMonoNum(42, count: 3, bold: true) != normal)
    }

    @Test("isGroudIDValid enforces length, prefix and charset", arguments: [
        ("nc-abc123ABC456def789xy", true),
        ("nc-" + String(repeating: "-", count: 20), true),
        ("xx-abc123ABC456def789xy", false),
        ("nc-abc123ABC456def789x", false),
        ("nc-abc123ABC456def789xyz", false),
        ("nc-abc123ABC456def789_", false),
        ("nc-abc 123ABC456def789x", false),
        ("", false),
    ])
    func groudID(_ id: String, _ expected: Bool) {
        #expect(isGroudIDValid(id: id) == expected)
    }

    @Test("substring enforces bounds")
    func substringBounds() {
        #expect(substring(from: "Hello, world", start: 7, length: 5) == "world")
        #expect(substring(from: "Hello, world", start: 0, length: 5) == "Hello")
        #expect(substring(from: "Hello, world", start: 0, length: 12) == "Hello, world")
        #expect(substring(from: "Hello, world", start: 7, length: 0) == nil)
        #expect(substring(from: "Hello, world", start: -1, length: 3) == nil)
        #expect(substring(from: "Hello, world", start: 7, length: 100) == nil)
        #expect(substring(from: "", start: 0, length: 1) == nil)
    }

    @Test("getFirstNCharacters returns a prefix only when long enough")
    func firstCharacters() {
        #expect(getFirstNCharacters(of: "abcdef", count: 3) == "abc")
        #expect(getFirstNCharacters(of: "abcdef", count: 6) == "abcdef")
        #expect(getFirstNCharacters(of: "abcdef", count: 7) == nil)
        #expect(getFirstNCharacters(of: "abcdef", count: 0) == "")
        #expect(getFirstNCharacters(of: "ééé", count: 2) == "éé")
    }

    @Test("getFiles filters a directory by extension")
    func filesByExtension() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("a".utf8).write(to: directory.appendingPathComponent("a.txt"))
        try Data("b".utf8).write(to: directory.appendingPathComponent("b.json"))
        try Data("c".utf8).write(to: directory.appendingPathComponent("c.txt"))
        let names = Set(getFiles(withExtension: "txt", in: directory).map { $0.lastPathComponent })
        #expect(names == ["a.txt", "c.txt"])
        #expect(getFiles(withExtension: "md", in: directory).isEmpty)
        #expect(getFiles(withExtension: "txt", in: directory.appendingPathComponent("missing")).isEmpty)
    }

    @Test("getHeadphoneModel maps known ids and defaults", arguments: [
        ("2002", "Airpods"), ("200e", "Airpods Pro"), ("200a", "Airpods Max"),
        ("201f", "Airpods Max"), ("200f", "Airpods 2"), ("2013", "Airpods 3"),
        ("201b", "Airpods 4"), ("2019", "Airpods 4"), ("2014", "Airpods Pro 2"),
        ("2024", "Airpods Pro 2"),
        ("2003", "PowerBeats 3"), ("200d", "PowerBeats 4"), ("200b", "PowerBeats Pro"),
        ("200c", "Beats Solo Pro"), ("2011", "Beats Studio Buds"), ("2010", "Beats Flex"),
        ("2005", "BeatsX"), ("2006", "Beats Solo 3"), ("2009", "Beats Studio 3"),
        ("2017", "Beats Studio Pro"), ("2012", "Beats Fit Pro"), ("2016", "Beats Studio Buds+"),
        ("9999", "Headphones"), ("201B", "Headphones"), ("", "Headphones"),
    ])
    func headphoneModel(_ id: String, _ expected: String) {
        #expect(getHeadphoneModel(id) == expected)
    }
}

@Suite("Encryption helpers")
struct EncryptionTests {
    // Needs at least 23 characters: 15-char salt plus 8 chars of key material.
    let password = "0123456789abcdefghijklmnopqrstuv"
    let otherPassword = "different-password-0123456789"

    @Test("generateSymmetricKey needs a long password and is deterministic")
    func symmetricKey() throws {
        #expect(generateSymmetricKey(password: "too short") == nil)
        let first = try #require(generateSymmetricKey(password: password))
        let second = try #require(generateSymmetricKey(password: password))
        let other = try #require(generateSymmetricKey(password: otherPassword))
        let firstBytes = first.withUnsafeBytes { Data($0) }
        #expect(firstBytes == second.withUnsafeBytes { Data($0) })
        #expect(firstBytes != other.withUnsafeBytes { Data($0) })
        #expect(firstBytes.count == 32)
    }

    @Test("encrypt and decrypt round-trip, and wrong input fails")
    func roundTrip() throws {
        let plaintext = "AirBattery secret"
        let encrypted = try #require(encryptString(plaintext, password: password))
        #expect(encrypted != plaintext)
        #expect(decryptString(encrypted, password: password) == plaintext)
        #expect(decryptString(encrypted, password: otherPassword) == nil)
        #expect(decryptString("not base64!", password: password) == nil)
        #expect(decryptString(encrypted, password: "short") == nil)
        #expect(encryptString(plaintext, password: "short") == nil)
    }

    @Test("tampered ciphertext does not decrypt")
    func tamperedCiphertext() throws {
        let encrypted = try #require(encryptString("hello", password: password))
        var bytes = try #require(Data(base64Encoded: encrypted))
        bytes[bytes.count - 1] ^= 0xff
        #expect(decryptString(bytes.base64EncodedString(), password: password) == nil)
    }
}

@Suite("Device icon selection")
struct DeviceIconTests {
    private func icon(_ type: String, name: String = "Device", model: String? = nil) -> String {
        getDeviceIcon(Device(deviceID: "id", deviceType: type, deviceName: name,
                             deviceModel: model, batteryLevel: 50, isCharging: 0, lastUpdate: 0))
    }

    @Test("simple device types map to their symbol", arguments: [
        ("blank", "blank"), ("virtual", "square.dashed"), ("general_bt", "bluetooth.fill"),
        ("iPod", "ipodtouch"), ("Watch", "applewatch"), ("RealityDevice", "visionpro"),
        ("Trackpad", "trackpad.fill"), ("Keyboard", "keyboard.fill"),
        ("MMouse", "magicmouse.fill"), ("Mouse", "computermouse.fill"),
        ("Gamepad", "gamecontroller.fill"), ("Headphones", "headphones"),
        ("Headset", "headphones"), ("Speaker", "hifispeaker.fill"),
        ("Remote", "appletvremote.gen1"), ("Pencil", "pencil"),
        ("MobilePhone", "iphone.gen1"), ("unknown", "questionmark.circle.fill"),
    ])
    func simpleIcons(_ type: String, _ expected: String) {
        #expect(icon(type) == expected)
    }

    @Test("Mac types use the model tables")
    func macIcons() {
        #expect(icon("mac") == "display")
        #expect(icon("applevirtualmachine1") == "display")
        #expect(icon("macmini") == "macmini.fill")
        #expect(icon("macstudio") == "macstudio.fill")
        #expect(icon("imac") == "desktopcomputer")
        #expect(icon("imacpro") == "desktopcomputer")
        #expect(icon("macpro") == (macProList[macID] ?? "macpro.gen3.fill"))
        for type in ["macbook", "macbookpro", "macbookair", "macbookneo"] {
            #expect(icon(type) == (macBookList[macID] ?? "macbook"))
        }
    }

    @Test("iPhone generation comes from the model id")
    func iphoneIcons() {
        #expect(icon("iPhone", model: "iPhone12,8") == "iphone.gen1")
        #expect(icon("iPhone", model: "iPhone14,6") == "iphone.gen1")
        #expect(icon("iPhone", model: "iPhone13,2") == "iphone.gen2")
        #expect(icon("iPhone", model: "iPhone15,2") == "iphone")
        #expect(icon("iPhone", model: nil) == "iphone")
    }

    @Test("AirPods case icons follow name and model")
    func airpodCaseIcons() {
        #expect(icon("ap_case", name: "AirPods Max", model: "Airpods Pro") == "airpodsmax")
        #expect(icon("ap_case", model: "Airpods") == "airpods1.case.fill")
        #expect(icon("ap_case", model: "Airpods Pro") == "airpodspro.case.fill")
        #expect(icon("ap_case", model: "Airpods 4") == "airpods4.case.fill")
        #expect(icon("ap_case", model: "Beats Flex") == "beats.earphones")
        #expect(icon("ap_case", model: "unknown") == "airpodspro.case.fill")
        #expect(icon("ap_case", model: nil) == "airpodspro.case.fill")
    }

    @Test("AirPods earbud icons per side follow their model tables")
    func airpodEarbudIcons() {
        let models: [(String, String, String, String)] = [
            // model, right, left, all
            ("Airpods", "airpod.right", "airpod.left", "airpods"),
            ("Airpods Pro", "airpodpro.right", "airpodpro.left", "airpodspro"),
            ("Airpods Max", "airpodsmax", "airpodsmax", "airpodsmax"),
            ("Airpods 2", "airpod.right", "airpod.left", "airpods"),
            ("Airpods 3", "airpod3.right", "airpod3.left", "airpods3"),
            ("Airpods 4", "airpod4.right", "airpod4.left", "airpods4"),
            ("Airpods Pro 2", "airpodpro.right", "airpodpro.left", "airpodspro"),
            ("PowerBeats 3", "beats.powerbeats3.right", "beats.powerbeats3.left", "beats.powerbeats3"),
            ("PowerBeats 4", "beats.powerbeats4.right", "beats.powerbeats4.left", "beats.powerbeats4"),
            ("PowerBeats Pro", "beats.powerbeatspro.right", "beats.powerbeatspro.left", "beats.powerbeatspro"),
            ("Beats Solo Pro", "beats.headphones", "beats.headphones", "beats.headphones"),
            ("Beats Studio Buds", "beats.studiobud.right", "beats.studiobud.left", "beats.studiobud"),
            ("Beats Flex", "beats.earphones", "beats.earphones", "beats.earphones"),
            ("BeatsX", "beats.earphones", "beats.earphones", "beats.earphones"),
            ("Beats Solo 3", "beats.headphones", "beats.headphones", "beats.headphones"),
            ("Beats Studio 3", "beats.headphones", "beats.headphones", "beats.headphones"),
            ("Beats Studio Pro", "beats.headphones", "beats.headphones", "beats.headphones"),
            ("Beats Fit Pro", "beats.fitpro.right", "beats.fitpro.left", "beats.fitpro"),
            ("Beats Studio Buds+", "beats.studiobud.right", "beats.studiobud.left", "beats.studiobud"),
        ]
        for (model, right, left, all) in models {
            #expect(icon("ap_pod_right", model: model) == right, "\(model) right")
            #expect(icon("ap_pod_left", model: model) == left, "\(model) left")
            #expect(icon("ap_pod_all", model: model) == all, "\(model) all")
        }
        let fallbacks = [("ap_pod_right", "airpodpro.right"),
                         ("ap_pod_left", "airpodpro.left"),
                         ("ap_pod_all", "airpodspro")]
        for (type, fallback) in fallbacks {
            #expect(icon(type, name: "AirPods Max 2", model: "Airpods") == "airpodsmax")
            #expect(icon(type, model: "unknown") == fallback)
            #expect(icon(type, model: nil) == fallback)
        }
    }
}

@Suite("Process runner")
struct ProcessRunnerTests {
    @Test("process returns trimmed stdout")
    func output() {
        #expect(process(path: "/bin/echo", arguments: ["hello"]) == "hello")
        #expect(process(path: "/bin/echo", arguments: ["a", "b"]) == "a b")
        #expect(process(path: "/bin/sh", arguments: ["-c", "echo x; echo y"]) == "x\ny")
    }

    @Test("process returns nil for empty output or a bad executable")
    func emptyAndBadPath() {
        #expect(process(path: "/usr/bin/true", arguments: []) == nil)
        #expect(process(path: "/definitely/not/a/binary", arguments: []) == nil)
    }

    @Test("process stops a command at its timeout and keeps partial output")
    func timeout() {
        let start = Date()
        let output = process(path: "/bin/sh", arguments: ["-c", "printf hi; sleep 5"], timeout: 1)
        #expect(output == "hi")
        #expect(Date().timeIntervalSince(start) < 4)
    }
}

@Suite("Device list slicing")
struct SliceListTests {
    private func devices(_ count: Int) -> [Device] {
        (0..<count).map {
            Device(deviceID: String($0), deviceType: "general_bt", deviceName: "D\($0)",
                   batteryLevel: $0, isCharging: 0, lastUpdate: 0)
        }
    }

    @Test("sliceList returns full pages, pads the last one and drops pages past the end")
    func pages() {
        let five = devices(5)
        #expect(sliceList(data: five, length: 2, count: 2).map { $0.deviceID } == ["2", "3"])
        let padded = sliceList(data: five, length: 2, count: 3)
        #expect(padded.count == 2)
        #expect(padded[0].deviceID == "4")
        #expect(padded[1].deviceID == "")
        #expect(padded[1].deviceType == "blank")
        #expect(!padded[1].hasBattery)
        #expect(sliceList(data: five, length: 2, count: 4).isEmpty)
        #expect(sliceList(data: five, length: 2, count: 0).isEmpty)
        #expect(sliceList(data: [], length: 2, count: 0).isEmpty)
    }
}

@Suite("Rounded corners shape")
struct RoundedCornersShapeTests {
    @Test("path covers the given rect")
    func pathBounds() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 40)
        let path = RoundedCornersShape(radius: 8, corners: .allCorners).path(in: rect)
        #expect(!path.isEmpty)
        let bounds = path.boundingRect
        #expect(abs(bounds.minX - rect.minX) < 0.001)
        #expect(abs(bounds.minY - rect.minY) < 0.001)
        #expect(abs(bounds.maxX - rect.maxX) < 0.001)
        #expect(abs(bounds.maxY - rect.maxY) < 0.001)
    }

    @Test("a corner subset still draws a path")
    func cornerSubset() {
        let rect = CGRect(x: 0, y: 0, width: 50, height: 50)
        #expect(!RoundedCornersShape(radius: 10, corners: [.topLeft, .bottomRight]).path(in: rect).isEmpty)
    }
}

@Suite("Internal battery to device bridge")
struct IB2ABTests {
    @Test("ib2ab maps the internal battery onto the sentinel Mac device")
    func mapping() {
        let defaults = UserDefaults.standard
        let keys = ["machineType", "deviceName"]
        var saved: [String: Any] = [:]
        for key in keys {
            if let old = defaults.object(forKey: key) { saved[key] = old }
            defaults.removeObject(forKey: key)
        }
        defer {
            for key in keys { defaults.removeObject(forKey: key) }
            for (key, value) in saved { defaults.set(value, forKey: key) }
        }
        defaults.set("macbookpro", forKey: "machineType")
        defaults.set("TestMac", forKey: "deviceName")
        var ib = iBattery(hasBattery: true, isCharging: true, isCharged: false,
                          acPowered: true, timeLeft: "1:00", batteryLevel: 42)
        ib.lowPower = true
        let device = ib2ab(ib)
        #expect(device.deviceID == "@MacInternalBattery")
        #expect(device.deviceType == "macbookpro")
        #expect(device.deviceName == "TestMac")
        #expect(device.deviceModel == macID)
        #expect(device.batteryLevel == 42)
        #expect(device.isCharging == 1)
        #expect(!device.isCharged)
        #expect(device.acPowered)
        #expect(device.lowPower)
        #expect(device.hasBattery)
        defaults.removeObject(forKey: "deviceName")
        #expect(ib2ab(ib).deviceName == "Mac")
    }
}

@Suite("Internal battery deep fields")
struct InternalBatteryDeepTests {
    @Test("condition bands from health percent", arguments: [
        (100.0, "Good"), (80.0, "Good"), (79.9, "Service Recommended"),
        (60.0, "Service Recommended"), (59.9, "Replace Soon"), (0.0, "Replace Soon"),
    ])
    func condition(_ health: Double, _ expected: String) {
        #expect(InternalBattery.batteryHealthCondition(health: health) == expected)
    }

    @Test("condition is nil without health")
    func conditionNil() {
        #expect(InternalBattery.batteryHealthCondition(health: nil) == nil)
    }

    @Test("adapter watts parse from dict, array, and reject zero")
    func adapterWatts() {
        #expect(InternalBattery.parseAdapterWatts(["Watts": 67]) == 67)
        #expect(InternalBattery.parseAdapterWatts(["Watts": 0]) == nil)
        #expect(InternalBattery.parseAdapterWatts(["Other": 1]) == nil)
        #expect(InternalBattery.adapterWatts(from: [["Watts": 45]]) == 45)
        #expect(InternalBattery.adapterWatts(from: nil) == nil)
    }

    @Test("milliwatts convert to watts")
    func milliwatts() {
        #expect(InternalBattery.milliwattsToWatts(21566) == 21.566)
        #expect(InternalBattery.milliwattsToWatts(nil) == nil)
    }

    @Test("charge and health are nil instead of dividing by zero")
    func divideByZero() {
        let battery = InternalBattery()
        battery.currentCapacity = 100
        battery.maxCapacity = 0
        #expect(battery.charge == nil)
        battery.designCapacity = 0
        battery.rawMaxCapacity = 100
        #expect(battery.health == nil)
    }

    @Test("iBattery deep fields default to nil")
    func iBatteryDefaults() {
        let ib = iBattery(hasBattery: true, isCharging: false, isCharged: false, acPowered: true, timeLeft: "", batteryLevel: 50)
        #expect(ib.health == nil)
        #expect(ib.serial == nil)
        var changed = ib
        changed.batteryLevel = 51
        #expect(ib != changed)
    }
}

@Suite struct IDevicePollTests {
    @Test("iDevice poll due boundaries")
    func pollDue() {
        #expect(idevicePollDue(lastUpdate: 100, now: 160, intervalSeconds: 60))
        #expect(!idevicePollDue(lastUpdate: 100, now: 159, intervalSeconds: 60))
        #expect(idevicePollDue(lastUpdate: 100, now: 100, intervalSeconds: 0))
        #expect(!idevicePollDue(lastUpdate: 100, now: 1000, intervalSeconds: 901))
    }

    @Test("iDevice charging states include plugged-not-charging")
    func chargingStatus() {
        #expect(ideviceChargingStatus(isCharging: true, externalConnected: true, fullyCharged: false) == 1)
        #expect(ideviceChargingStatus(isCharging: false, externalConnected: true, fullyCharged: false) == 5)
        #expect(ideviceChargingStatus(isCharging: true, externalConnected: true, fullyCharged: true) == 5)
        #expect(ideviceChargingStatus(isCharging: false, externalConnected: false, fullyCharged: false) == 0)
    }

    @Test("logReader unknown status keeps existing charging state")
    func unknownStatus() {
        #expect(logReaderChargingStatus("+", existing: 0) == 1)
        #expect(logReaderChargingStatus("-", existing: 1) == 0)
        #expect(logReaderChargingStatus("?", existing: 1) == 1)
        #expect(logReaderChargingStatus("", existing: 0) == 0)
    }

    @Test("BLE charging latch holds across plateaus and clears on drop")
    func chargingLatch() {
        var latch = BLEChargingLatch()
        let t = 1_000.0
        var charging = latch.update(name: "Phone", level: 50, now: t)
        #expect(!charging)
        charging = latch.update(name: "Phone", level: 51, now: t + 60)
        #expect(charging)
        charging = latch.update(name: "Phone", level: 51, now: t + 60 + 24 * 60)
        #expect(charging)
        charging = latch.update(name: "Phone", level: 51, now: t + 60 + 25 * 60 + 1)
        #expect(!charging)
        charging = latch.update(name: "Phone", level: 60, now: t + 1600)
        #expect(charging)
        charging = latch.update(name: "Phone", level: 59, now: t + 1660)
        #expect(!charging)
    }
}
