import AppKit
import Combine
import SwiftUI

extension AppDelegate {
    /// Restores loudness normalization for displays that have it enabled; no-op before macOS 14.2.
    func startForkServices() {
        if #available(macOS 14.2, *) {
            LoudnessNormalizationService.shared.start()
        }
    }

    /// The Night Shift warmth slider; empty when CoreBrightness exposes no strength.
    /// Shown only while the setting is on and Night Shift is on.
    func nightShiftTemperatureBlocks(
        host: (String, AnyView) -> NSView
    ) -> [PanelBlock] {
        guard let temperature = CoreBrightnessService.shared.nightShiftTemperature else { return [] }
        let id = "nightShiftTemperature"
        return [PanelBlock(id: id, host: host(id, AnyView(NightShiftTemperatureView(temperature: temperature))),
                           isOpen: {
                               SettingsService.shared.showNightShiftTemperature
                                   && CoreBrightnessService.shared.nightShiftEnabled
                           })]
    }

    func wireForkServices(
        canvas: PanelCanvas,
        storeIn cancellables: inout Set<AnyCancellable>
    ) {
        startForkServices()
        SettingsService.shared.$showNightShiftTemperature
            .dropFirst()
            .sink { [weak canvas] _ in canvas?.requestApply() }
            .store(in: &cancellables)
        // Night Shift on/off shows or hides the warmth slider.
        CoreBrightnessService.shared.$nightShiftEnabled
            .removeDuplicates()
            .dropFirst()
            .sink { [weak canvas] _ in canvas?.requestApply() }
            .store(in: &cancellables)
    }
}
