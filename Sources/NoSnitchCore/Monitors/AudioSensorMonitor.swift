import CoreAudio
import Foundation

public struct SensorSignal: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case started
        case stopped
    }

    public let category: PermissionCategory
    public let state: State
    public let pid: Int32?
    public let bundleID: String?
    public let deviceName: String?
    public let sessionToken: String?
    public let source: EventSource
    public let timestamp: Date

    public init(
        category: PermissionCategory,
        state: State,
        pid: Int32? = nil,
        bundleID: String? = nil,
        deviceName: String? = nil,
        sessionToken: String? = nil,
        source: EventSource,
        timestamp: Date = Date()
    ) {
        self.category = category
        self.state = state
        self.pid = pid
        self.bundleID = bundleID
        self.deviceName = deviceName
        self.sessionToken = sessionToken
        self.source = source
        self.timestamp = timestamp
    }
}

/// Event-driven CoreAudio microphone monitor optimized for Apple Silicon E-cores (.utility QoS).
/// Uses macOS 14.2+ CoreAudio ProcessObject API to identify the exact PID & Bundle ID capturing audio input.
public final class AudioSensorMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nosnitch.monitor.audio", qos: .utility)
    private let onSignal: @Sendable (SensorSignal) -> Void

    private var isStarted = false
    private var observedProcessObjects: Set<AudioObjectID> = []
    private var observedInputDevices: Set<AudioObjectID> = []
    private var activeProcessMap: [AudioObjectID: (pid: Int32, bundleID: String?)] = [:]
    private var activeFallbackDevices: Set<AudioObjectID> = []

    private var processListListener: AudioObjectPropertyListenerBlock?
    private var deviceListListener: AudioObjectPropertyListenerBlock?
    private var processRunningListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var deviceRunningListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]

    public init(onSignal: @escaping @Sendable (SensorSignal) -> Void) {
        self.onSignal = onSignal
    }

    deinit {
        stop()
    }

    public func start() {
        queue.async { [weak self] in
            guard let self, !self.isStarted else { return }
            self.isStarted = true
            self.registerSystemListeners()
            self.refreshProcesses()
            self.refreshInputDevices()
        }
    }

    public func stop() {
        queue.sync {
            guard self.isStarted else { return }
            self.isStarted = false
            self.unregisterAllListeners()
        }
    }

    // MARK: - Registration

    private func registerSystemListeners() {
        var procListAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let procBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshProcesses()
        }
        processListListener = procBlock
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &procListAddr,
            queue,
            procBlock
        )

        var devListAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshInputDevices()
        }
        deviceListListener = devBlock
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &devListAddr,
            queue,
            devBlock
        )
    }

    private func unregisterAllListeners() {
        if let procBlock = processListListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, procBlock)
            processListListener = nil
        }
        if let devBlock = deviceListListener {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, devBlock)
            deviceListListener = nil
        }
        for (objID, block) in processRunningListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(objID, &addr, queue, block)
        }
        processRunningListeners.removeAll()
        observedProcessObjects.removeAll()

        for (devID, block) in deviceRunningListeners {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(devID, &addr, queue, block)
        }
        deviceRunningListeners.removeAll()
        observedInputDevices.removeAll()
    }

    // MARK: - Process-Level Attribution (Exact PID & Bundle ID)

    private func refreshProcesses() {
        let currentObjects = Set(fetchProcessObjects())

        // Remove stale process objects and end any active sessions for them
        let removed = observedProcessObjects.subtracting(currentObjects)
        for objID in removed {
            if let block = processRunningListeners.removeValue(forKey: objID) {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyIsRunningInput,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(objID, &addr, queue, block)
            }
            if let info = activeProcessMap.removeValue(forKey: objID) {
                onSignal(SensorSignal(
                    category: .microphone,
                    state: .stopped,
                    pid: info.pid > 0 ? info.pid : nil,
                    bundleID: info.bundleID,
                    deviceName: nil,
                    sessionToken: "coreaudio.proc.\(objID)",
                    source: .coreAudio
                ))
            }
        }

        // Attach listeners to newly discovered process objects
        let added = currentObjects.subtracting(observedProcessObjects)
        for objID in added {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.evaluateProcessObject(objID)
            }
            if AudioObjectAddPropertyListenerBlock(objID, &addr, queue, block) == noErr {
                processRunningListeners[objID] = block
            }
            evaluateProcessObject(objID)
        }

        observedProcessObjects = currentObjects
    }

    private func evaluateProcessObject(_ objID: AudioObjectID) {
        let isRunningInput = fetchProcessIsRunningInput(objID)
        let wasActive = activeProcessMap[objID] != nil

        if isRunningInput && !wasActive {
            // Exact process-level attribution supersedes any device-level fallback session
            closeAllFallbackDevices()

            let pid = fetchProcessPID(objID)
            let bundleID = fetchProcessBundleID(objID)
            activeProcessMap[objID] = (pid: pid, bundleID: bundleID)
            onSignal(SensorSignal(
                category: .microphone,
                state: .started,
                pid: pid > 0 ? pid : nil,
                bundleID: bundleID,
                deviceName: activeInputDeviceName(),
                sessionToken: "coreaudio.proc.\(objID)",
                source: .coreAudio
            ))
        } else if !isRunningInput && wasActive {
            if let info = activeProcessMap.removeValue(forKey: objID) {
                onSignal(SensorSignal(
                    category: .microphone,
                    state: .stopped,
                    pid: info.pid > 0 ? info.pid : nil,
                    bundleID: info.bundleID,
                    deviceName: nil,
                    sessionToken: "coreaudio.proc.\(objID)",
                    source: .coreAudio
                ))
            }
        }
    }

    private func closeAllFallbackDevices() {
        guard !activeFallbackDevices.isEmpty else { return }
        let stale = activeFallbackDevices
        activeFallbackDevices.removeAll()
        for devID in stale {
            onSignal(SensorSignal(
                category: .microphone,
                state: .stopped,
                deviceName: fetchDeviceName(devID),
                sessionToken: "coreaudio.dev.\(devID)",
                source: .coreAudio
            ))
        }
    }

    // MARK: - Device-Level Fallback (Input-Only Devices; Duplex Headsets Use ProcessObject API)

    private func refreshInputDevices() {
        // Exclude duplex I/O devices (AirPods, USB headsets) from DeviceIsRunningSomewhere fallback,
        // because music/video output playback sets DeviceIsRunningSomewhere=1 even when the mic is off.
        let inputDevices = Set(fetchAllAudioDevices().filter { hasInputChannels($0) && !hasOutputChannels($0) })
        let removed = observedInputDevices.subtracting(inputDevices)
        for devID in removed {
            if let block = deviceRunningListeners.removeValue(forKey: devID) {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(devID, &addr, queue, block)
            }
            if activeFallbackDevices.remove(devID) != nil {
                onSignal(SensorSignal(
                    category: .microphone,
                    state: .stopped,
                    deviceName: fetchDeviceName(devID),
                    sessionToken: "coreaudio.dev.\(devID)",
                    source: .coreAudio
                ))
            }
        }

        let added = inputDevices.subtracting(observedInputDevices)
        for devID in added {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.evaluateInputDevice(devID)
            }
            if AudioObjectAddPropertyListenerBlock(devID, &addr, queue, block) == noErr {
                deviceRunningListeners[devID] = block
            }
            evaluateInputDevice(devID)
        }
        observedInputDevices = inputDevices
    }

    private func evaluateInputDevice(_ devID: AudioObjectID) {
        let running = isDeviceRunningSomewhere(devID)
        if running {
            // Re-scan process objects immediately so we capture exact PID attribution first
            refreshProcesses()
            if activeProcessMap.isEmpty && activeFallbackDevices.insert(devID).inserted {
                onSignal(SensorSignal(
                    category: .microphone,
                    state: .started,
                    deviceName: fetchDeviceName(devID),
                    sessionToken: "coreaudio.dev.\(devID)",
                    source: .coreAudio
                ))
            }
        } else {
            if activeFallbackDevices.remove(devID) != nil {
                onSignal(SensorSignal(
                    category: .microphone,
                    state: .stopped,
                    deviceName: fetchDeviceName(devID),
                    sessionToken: "coreaudio.dev.\(devID)",
                    source: .coreAudio
                ))
            }
        }
    }

    // MARK: - Low-Level CoreAudio Helpers

    private func fetchProcessObjects() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0
        else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return objects
    }

    private func fetchProcessIsRunningInput(_ objID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objID, &addr, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    private func fetchProcessPID(_ objID: AudioObjectID) -> Int32 {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objID, &addr, 0, nil, &size, &pid) == noErr else { return 0 }
        return pid
    }

    private func fetchProcessBundleID(_ objID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objID, &addr, 0, nil, &size, &cfStr) == noErr,
              let str = cfStr?.takeRetainedValue() as String?,
              !str.isEmpty
        else { return nil }
        return str
    }

    private func fetchAllAudioDevices() -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0
        else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var devices = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devices) == noErr else {
            return []
        }
        return devices
    }

    private func hasInputChannels(_ deviceID: AudioObjectID) -> Bool {
        hasChannels(deviceID, scope: kAudioDevicePropertyScopeInput)
    }

    private func hasOutputChannels(_ deviceID: AudioObjectID) -> Bool {
        hasChannels(deviceID, scope: kAudioDevicePropertyScopeOutput)
    }

    private func hasChannels(_ deviceID: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, buffer) == noErr else { return false }
        let abl = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        return abl.contains { $0.mNumberChannels > 0 }
    }

    private func isDeviceRunningSomewhere(_ deviceID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    private func fetchDeviceName(_ deviceID: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &cfStr) == noErr,
              let name = cfStr?.takeRetainedValue() as String?
        else { return nil }
        return name
    }

    private func activeInputDeviceName() -> String? {
        for dev in observedInputDevices where isDeviceRunningSomewhere(dev) {
            if let name = fetchDeviceName(dev) { return name }
        }
        return nil
    }
}
