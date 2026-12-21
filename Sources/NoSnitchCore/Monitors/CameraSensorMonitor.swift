import CoreMediaIO
import Foundation

/// Event-driven CoreMediaIO camera monitor running on .utility QoS (Apple Silicon E-cores).
public final class CameraSensorMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nosnitch.monitor.camera", qos: .utility)
    private let onSignal: @Sendable (SensorSignal) -> Void

    private var isStarted = false
    private var observedDevices: Set<CMIODeviceID> = []
    private var activeDevices: [CMIODeviceID: String] = [:]
    private var deviceListListener: CMIOObjectPropertyListenerBlock?
    private var deviceRunningListeners: [CMIODeviceID: CMIOObjectPropertyListenerBlock] = [:]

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
            self.registerSystemListener()
            self.refreshDevices()
        }
    }

    public func stop() {
        queue.sync {
            guard self.isStarted else { return }
            self.isStarted = false
            self.unregisterAllListeners()
        }
    }

    private func registerSystemListener() {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshDevices()
        }
        deviceListListener = block
        CMIOObjectAddPropertyListenerBlock(
            CMIOObjectID(kCMIOObjectSystemObject),
            &addr,
            queue,
            block
        )
    }

    private func unregisterAllListeners() {
        if let block = deviceListListener {
            var addr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &addr, queue, block)
            deviceListListener = nil
        }

        for (devID, block) in deviceRunningListeners {
            var addr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
            )
            CMIOObjectRemovePropertyListenerBlock(devID, &addr, queue, block)
        }
        deviceRunningListeners.removeAll()
        observedDevices.removeAll()
        activeDevices.removeAll()
    }

    private func refreshDevices() {
        let current = Set(fetchCameraDevices())

        let removed = observedDevices.subtracting(current)
        for devID in removed {
            if let block = deviceRunningListeners.removeValue(forKey: devID) {
                var addr = CMIOObjectPropertyAddress(
                    mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
                )
                CMIOObjectRemovePropertyListenerBlock(devID, &addr, queue, block)
            }
            if let name = activeDevices.removeValue(forKey: devID) {
                onSignal(SensorSignal(
                    category: .camera,
                    state: .stopped,
                    deviceName: name,
                    sessionToken: "cmio.dev.\(devID)",
                    source: .coreMediaIO
                ))
            }
        }

        let added = current.subtracting(observedDevices)
        for devID in added {
            var addr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
            )
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.evaluateDevice(devID)
            }
            if CMIOObjectAddPropertyListenerBlock(devID, &addr, queue, block) == noErr {
                deviceRunningListeners[devID] = block
            }
            evaluateDevice(devID)
        }

        observedDevices = current
    }

    private func evaluateDevice(_ devID: CMIODeviceID) {
        let running = isDeviceRunningSomewhere(devID)
        let wasActive = activeDevices[devID] != nil

        if running && !wasActive {
            let name = fetchDeviceName(devID) ?? "摄像头"
            activeDevices[devID] = name
            onSignal(SensorSignal(
                category: .camera,
                state: .started,
                deviceName: name,
                sessionToken: "cmio.dev.\(devID)",
                source: .coreMediaIO
            ))
        } else if !running && wasActive {
            let name = activeDevices.removeValue(forKey: devID)
            onSignal(SensorSignal(
                category: .camera,
                state: .stopped,
                deviceName: name,
                sessionToken: "cmio.dev.\(devID)",
                source: .coreMediaIO
            ))
        }
    }

    private func fetchCameraDevices() -> [CMIODeviceID] {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0
        else { return [] }

        let count = Int(size) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == noErr else {
            return []
        }
        return devices
    }

    private func isDeviceRunningSomewhere(_ devID: CMIODeviceID) -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
        )
        var running: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        guard CMIOObjectGetPropertyData(devID, &addr, 0, nil, size, &used, &running) == noErr else {
            return false
        }
        return running != 0
    }

    private func fetchDeviceName(_ devID: CMIODeviceID) -> String? {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOObjectPropertyName),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var cfStr: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard CMIOObjectGetPropertyData(devID, &addr, 0, nil, size, &used, &cfStr) == noErr,
              let str = cfStr?.takeRetainedValue() as String?,
              !str.isEmpty
        else { return nil }
        return str
    }
}
