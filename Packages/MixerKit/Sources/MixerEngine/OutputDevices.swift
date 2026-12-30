import AudioToolbox
import CoreAudio
import Foundation

public struct OutputDevice: Identifiable, Equatable, Sendable {
    public let id: UInt32
    public let uid: String
    public let name: String
}

enum OutputDevices {
    static func defaultID() -> AudioObjectID? {
        guard let id = HAL.value(HAL.system, kAudioHardwarePropertyDefaultOutputDevice,
                                 initial: AudioObjectID(kAudioObjectUnknown)),
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func all() -> [OutputDevice] {
        HAL.objects(HAL.system, kAudioHardwarePropertyDevices).compactMap { id in
            guard !HAL.objects(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                  let uid = HAL.string(id, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix("com.volumemixer.aggregate."),
                  let name = HAL.string(id, kAudioObjectPropertyName) else { return nil }
            return OutputDevice(id: id, uid: uid, name: name)
        }
    }

    static func select(_ id: AudioObjectID) {
        HAL.set(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, to: id)
    }

    /// nil when the device has no software volume (many HDMI displays).
    static func volume(of id: AudioObjectID) -> Double? {
        HAL.value(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                  kAudioObjectPropertyScopeOutput, initial: Float32(0)).map { Double($0) }
    }

    static func setVolume(_ volume: Double, of id: AudioObjectID) {
        HAL.set(id, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                kAudioObjectPropertyScopeOutput, to: Float32(min(max(volume, 0), 1)))
    }

    static func isMuted(_ id: AudioObjectID) -> Bool? {
        HAL.value(id, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, initial: UInt32(0)).map { $0 != 0 }
    }

    static func setMuted(_ muted: Bool, of id: AudioObjectID) {
        HAL.set(id, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, to: UInt32(muted ? 1 : 0))
    }
}
