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
        ("2024", "Airpods Pro 2"), ("2010", "Beats Flex"), ("2016", "Beats Studio Buds+"),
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
}
