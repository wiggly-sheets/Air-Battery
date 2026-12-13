//
//  BTTool.swift
//  AirBattery
//
//  Created by apple on 2024/10/17.
//

import Foundation
import IOBluetooth

class BTTool {
    
    static func connect(mac: String) -> Bool {
        if let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice],
           let device = devices.first(where: { $0.addressString == mac.replacingOccurrences(of: ":", with: "-").lowercased() }){
            device.openConnection()
            var attempts = 0
            while (attempts < 10 && !device.isConnected()) {
                usleep(500000)
                attempts += 1
            }
            return device.isConnected()
        }
        return false
    }
}
