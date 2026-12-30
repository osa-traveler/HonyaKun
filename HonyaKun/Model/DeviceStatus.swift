import UIKit

/// Conditions that could end a long recording early.
enum RecordingRisk: Hashable, Sendable {
    case lowStorage, lowBattery

    var message: String {
        switch self {
        case .lowStorage: String(localized: "Storage is low. Audio may stop being saved during a long recording.")
        case .lowBattery: String(localized: "The battery is low. Connect a charger before a long recording.")
        }
    }

    /// `battery` is 0...1, or negative when unknown, as UIKit reports it.
    static func find(freeBytes: Int64?, battery: Float, isCharging: Bool, keepsAudio: Bool) -> [RecordingRisk] {
        var risks: [RecordingRisk] = []
        if keepsAudio, let freeBytes, freeBytes < 1_000_000_000 { risks.append(.lowStorage) }
        if !isCharging, battery >= 0, battery < 0.3 { risks.append(.lowBattery) }
        return risks
    }

    @MainActor static func current(keepsAudio: Bool) -> [RecordingRisk] {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return find(freeBytes: values?.volumeAvailableCapacityForImportantUsage, battery: device.batteryLevel,
                    isCharging: device.batteryState == .charging || device.batteryState == .full, keepsAudio: keepsAudio)
    }
}

/// Tells recordings from different devices apart without storing the owner's name.
struct RecordingDevice: Codable, Sendable, Equatable {
    var id: UUID
    var kind: String

    @MainActor static var current: RecordingDevice {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey: "deviceID").flatMap(UUID.init) ?? UUID()
        defaults.set(id.uuidString, forKey: "deviceID")
        return RecordingDevice(id: id, kind: UIDevice.current.model)
    }
}
