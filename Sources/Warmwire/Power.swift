import AppKit
import IOKit.ps

extension GarlandController {
    /// Подписка на питание. Вызывается один раз из init.
    func observePower() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<GarlandController>.fromOpaque(ctx).takeUnretainedValue().powerChanged()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.powerChanged()
        }
    }

    static func isHot(_ s: ProcessInfo.ThermalState) -> Bool { s == .serious || s == .critical }

    /// Экономный режим: работа от батареи, «Энергосбережение» macOS или сильный нагрев.
    static func computeEco() -> Bool {
        if isHot(ProcessInfo.processInfo.thermalState) { return true }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var onBattery = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
            onBattery = type == kIOPSBatteryPowerValue
        }
        return lowPower || onBattery
    }

    func powerChanged() {
        let e = GarlandController.computeEco()
        if e != eco { eco = e; appliedKey = ""; sync() }
        // батарея ниже 20% — предложить спокойный режим (один раз)
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                   let cap = d[kIOPSCurrentCapacityKey] as? Int, let state = d[kIOPSPowerSourceStateKey] as? String,
                   state == kIOPSBatteryPowerValue, cap < 20 {
                    DispatchQueue.main.async { self.onBatteryLow?() }
                }
            }
        }
    }
}
