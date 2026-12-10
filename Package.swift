// swift-tools-version:5.9
import PackageDescription

// Unit-test surface for the app's Foundation-only logic. The app itself still
// builds through AirBattery.xcodeproj; this package only exists so `swift test`
// can exercise the logic without launching the UI.
let package = Package(
    name: "AirBattery",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "AirBatteryCore",
            path: "AirBattery",
            exclude: [
                "Assets.xcassets",
                "Base.lproj",
                "Info.plist",
                "AirBattery.entitlements",
                "Preview Content",
                "en.lproj",
                "zh-Hans.lproj",
                "zh-Hant.lproj",
                "libimobiledevice",
                "ViewModel",
                "BatteryInfo/BLEBattery.swift",
                "BatteryInfo/BTDBattery.swift",
                "BatteryInfo/IDeviceBattery.swift",
                "BatteryInfo/MagicBattery.swift",
                "Supports/AirBatteryApp.swift",
                "Supports/AppleScript.swift",
                "Supports/BTTool.swift",
                "Supports/CommandLineTool.swift",
                "Supports/GroupForm.swift",
                "Supports/InfoButton.swift",
                "Supports/Multipeer.swift",
                "Supports/WindowAccessor.swift",
                "Supports/Scriptable.sdef",
                "Supports/logReader.sh",
            ],
            sources: [
                "Supports/Supports.swift",
                "Supports/SPMTestGlobals.swift",
                "BatteryInfo/AirBatteryModel.swift",
                "BatteryInfo/InternalBattery.swift",
            ]
        ),
        .testTarget(
            name: "AirBatteryTests",
            dependencies: ["AirBatteryCore"],
            path: "Tests/AirBatteryTests"
        ),
    ]
)
