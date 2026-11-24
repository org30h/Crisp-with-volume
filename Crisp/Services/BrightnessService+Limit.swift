import Foundation

// MARK: - Maximum brightness

extension BrightnessService {
    private static let limitPrefix = "crisp.brightnessLimit.uuid."

    /// Per-display maximum brightness (percent of the monitor's hardware range, external
    /// displays only), keyed by display UUID. Absent means no limit. display.brightness
    /// stays on a 0-100 "user" scale meaning percent of the allowed range: hardwarePercent
    /// maps it down where a value leaves for the hardware, userPercent maps a hardware
    /// readback back up. The view observes this service so its tooltip and menu follow.
    @MainActor private static var limits: [String: Double] = {
        var found: [String: Double] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() where key.hasPrefix(limitPrefix) {
            if let limit = VolumeLimit.clamped(value as? Double) {
                found[String(key.dropFirst(limitPrefix.count))] = limit
            }
        }
        return found
    }()

    @MainActor
    func brightnessLimit(for display: DisplayInfo) -> Double? {
        guard !Self.limits.isEmpty, !display.isBuiltin else { return nil }
        return Self.limits[display.displayUUID]
    }

    /// Hardware percent for a user-scale value (0...100) about to be written.
    @MainActor
    func hardwarePercent(_ user: Double, for display: DisplayInfo) -> Double {
        VolumeLimit.hardware(fromUser: user, limit: brightnessLimit(for: display))
    }

    /// User-scale value for a hardware percent read from a native panel (macOS-driven
    /// brightness, no raw DDC steps to compare). A reading above the limit means the
    /// monitor's own buttons went past it: write the limit back once and show 100.
    @MainActor
    func userPercent(fromNative hardware: Double, for display: DisplayInfo) -> Double {
        guard let limit = brightnessLimit(for: display) else { return hardware }
        if hardware > limit + 0.5 {
            Task { @MainActor in await self.setBrightness(100, for: display, isAutoAdjust: true) }
            return 100
        }
        return VolumeLimit.user(fromHardware: hardware, limit: limit)
    }

    /// Sets or removes (nil) the limit. A hardware level at or below the new limit is
    /// kept, with no write. A level above it is lowered to the limit. Extra Brightness
    /// and a limit exclude each other: a limit turns it off first, and turning it on
    /// clears the limit (BrightnessBoostService.setEnabled).
    @MainActor
    func setBrightnessLimit(_ limit: Double?, for display: DisplayInfo) async {
        guard !display.isBuiltin else { return }
        let new = VolumeLimit.clamped(limit)
        if new != nil {
            if BrightnessBoostService.shared.isEnabled(for: display) {
                await BrightnessBoostService.shared.setEnabled(false, for: display)
            }
            // The disable collapses brightness and range over ~0.35s; wait it out so the
            // level below is a hardware level (at most 100).
            var waits = 0
            while display.maxBrightness > 100.0, waits < 30 {
                try? await Task.sleep(nanoseconds: 50_000_000)
                waits += 1
            }
        }
        cancelAnimation(for: display.displayID)
        let hardware = hardwarePercent(min(display.brightness, 100.0), for: display)
        let key = Self.limitPrefix + display.displayUUID
        objectWillChange.send()
        if let new {
            Self.limits[display.displayUUID] = new
            UserDefaults.standard.set(new, forKey: key)
        } else {
            Self.limits.removeValue(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        if let new, hardware > new {
            await setBrightness(100, for: display)
        } else {
            display.brightness = VolumeLimit.user(fromHardware: hardware, limit: new)
        }
    }
}
