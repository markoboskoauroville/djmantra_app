// AudioOut.swift: which device DJ Mantra plays into (the Mac's default, or a named one such as "BlackHole 2ch").
import AVFoundation
import CoreAudio

enum AudioOut {
    static func devices() -> [(id: AudioDeviceID, name: String)] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [(id: AudioDeviceID, name: String)] = []
        for id in ids {
            var sAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var sSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &sAddr, 0, nil, &sSize) == noErr, sSize > 0 else { continue }
            var nAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nAddr, 0, nil, &nSize, &name) == noErr, let n = name?.takeRetainedValue() else { continue }
            out.append((id, n as String))
        }
        return out
    }

    /// name "" or "default" = the Mac's default output. Returns the name now in use, or nil when it is not found.
    static func use(_ name: String) -> String? {
        let en = DJEngine.shared.engine
        var id: AudioDeviceID = 0
        var label = name
        if name.isEmpty || name.lowercased() == "default" {
            var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return nil }
            label = devices().first { $0.id == id }?.name ?? "default"
            UserDefaults.standard.removeObject(forKey: "audioOut")
        } else {
            guard let d = devices().first(where: { $0.name.lowercased() == name.lowercased() }) ?? devices().first(where: { $0.name.lowercased().contains(name.lowercased()) }) else { return nil }
            id = d.id; label = d.name
            UserDefaults.standard.set(label, forKey: "audioOut")
        }
        guard let unit = en.outputNode.audioUnit else { return nil }
        let wasRunning = en.isRunning
        if wasRunning { en.stop() }
        let err = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        try? en.start()
        return err == noErr ? label : nil
    }

    static var current: String { UserDefaults.standard.string(forKey: "audioOut") ?? "default" }
}
