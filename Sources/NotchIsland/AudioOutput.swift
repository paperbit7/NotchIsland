import AudioToolbox
import CoreAudio
import Foundation

/// 시스템 출력 장치와 음량.
final class AudioOutput: ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: AudioDeviceID
        let name: String
        let symbol: String
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var current: AudioDeviceID = 0
    @Published private(set) var volume: Double = 0
    @Published private(set) var canSetVolume = false

    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var watched: AudioDeviceID = 0
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readVolume() }

    init() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = address(selector)
            AudioObjectAddPropertyListenerBlock(system, &a, .main) { [weak self] _, _ in self?.refresh() }
        }
        refresh()
    }

    func select(_ device: Device) {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = device.id
        AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        refresh()
    }

    func setVolume(_ v: Double) {
        guard canSetVolume else { return }
        volume = min(max(v, 0), 1)
        var a = volumeAddress
        var f = Float32(volume)
        AudioObjectSetPropertyData(current, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &f)
    }

    // MARK: 읽기

    private var volumeAddress: AudioObjectPropertyAddress {
        address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    }

    private func address(_ s: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T>(_ id: AudioObjectID, _ addr: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = addr, value = initial, size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }

    private func refresh() {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids)

        devices = ids.compactMap { id in
            let usable = read(id, address(kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioDevicePropertyScopeOutput), UInt32(0))
            guard usable == 1, let name = deviceName(id) else { return nil }
            let transport = read(id, address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
            return Device(id: id, name: name, symbol: symbol(transport, name))
        }
        current = read(system, address(kAudioHardwarePropertyDefaultOutputDevice), AudioDeviceID(0)) ?? 0

        if watched != current {
            var v = volumeAddress
            if watched != 0 { AudioObjectRemovePropertyListenerBlock(watched, &v, .main, volumeListener) }
            AudioObjectAddPropertyListenerBlock(current, &v, .main, volumeListener)
            watched = current
        }
        readVolume()
    }

    private func readVolume() {
        var a = volumeAddress
        var settable = DarwinBoolean(false)
        AudioObjectIsPropertySettable(current, &a, &settable)
        canSetVolume = settable.boolValue
        volume = Double(read(current, a, Float32(0)) ?? 0)
    }

    private func deviceName(_ id: AudioDeviceID) -> String? {
        var a = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private func symbol(_ transport: UInt32, _ name: String) -> String {
        if name.localizedCaseInsensitiveContains("airpods") { return "airpods" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return "hifispeaker"
        }
    }
}
