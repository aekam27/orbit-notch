import AppKit

/// Menu construction and actions. Settings changes pass through Orbit so that observers,
/// pending alerts and the display remain in sync with the selected preference.
extension Orbit {
    private func item(_ menu: NSMenu, _ text: String, _ action: Selector? = nil) -> NSMenuItem {
        let button = NSMenuItem(title: text, action: action, keyEquivalent: "")
        button.target = self
        button.isEnabled = action != nil
        menu.addItem(button)
        return button
    }
    private func previewsMenu(_ menu: NSMenu) {
        let choices = NSMenu()
        let parent = item(menu, "Preview Animations")
        parent.isEnabled = true
        parent.submenu = choices
        let first = item(choices, "Play All", #selector(preview(_:)))
        first.tag = -1
        item(choices, "Charger In and Out", #selector(preview(_:))).tag = -2
        choices.addItem(.separator())
        for (i, scene) in Self.scenes.enumerated() {
            if i == 8 { choices.addItem(.separator()) }
            let b = item(choices, scene.0, #selector(preview(_:)))
            b.tag = i
        }
    }
    @objc private func preview(_ button: NSMenuItem) {
        let index = button.tag
        DispatchQueue.main.async { [weak self] in self?.playPreview(index: index) }
    }

    func options() {
        let menu = NSMenu()
        menu.addItem(loginItem())
        let appearance = item(menu, "Appearance")
        appearance.isEnabled = true
        appearance.submenu = themeChoices()
        previewsMenu(menu)
        if bluetoothDenied { _ = item(menu, "Bluetooth Privacy Settings…", #selector(bluetoothPrivacy)) }
        if audio.artwork.denied { _ = item(menu, "Music Automation Settings…", #selector(musicPrivacy)) }
        _ = item(menu, isOpen ? "Collapse" : "Show Controls", #selector(toggleDashboard))
        _ = item(menu, "File Shelf", #selector(showShelf))
        if !ui.shelf.urls.isEmpty { _ = item(menu, "Clear File Shelf", #selector(clearShelf)) }
        menu.addItem(.separator())
        for pref in Option.allCases {
            let button = item(menu, pref.title, #selector(preference(_:)))
            button.state = pref.enabled ? .on : .off
            button.representedObject = pref.rawValue
            if pref == .charging { chargingMenu(menu) }
            if pref == .liveWaves && ui.bands != nil {
                switch meterState {
                case .live:
                    _ = item(menu, "Receiving Apple Music audio")
                case .starting:
                    _ = item(menu, "Waiting for Music audio…")
                case .idle, .quiet, .unavailable:
                    _ = item(menu, "No Music signal")
                    _ = item(menu, "Retry Live Waves", #selector(retryMeter))
                    _ = item(menu, "System Audio Settings…", #selector(audioPrivacy))
                }
            }
        }
        menu.addItem(.separator())
        let quit = item(menu, "Quit Orbit", #selector(quitApp))
        quit.keyEquivalent = "q"
        popup(menu)
    }
    private func chargingMenu(_ menu: NSMenu) {
        let parent = item(menu, "Charging Lightning")
        let choices = NSMenu()
        parent.isEnabled = true
        parent.submenu = choices
        if ui.reducedMotion {
            _ = item(choices, "Paused by Reduce Motion")
        } else if !Option.charging.enabled {
            _ = item(choices, "Enable Show power changes for automatic effects")
        }
        for jack in ChargingPort.allCases {
            if jack == .disabled { choices.addItem(.separator()) }
            let choice = item(choices, jack.title, #selector(choosePort(_:)))
            choice.representedObject = jack.rawValue
            choice.state = ChargingPort.preference == jack ? .on : .off
        }
        choices.addItem(.separator())
        item(choices, "Preview Charger In", #selector(preview(_:))).tag = 1
        item(choices, "Preview Charger Out", #selector(preview(_:))).tag = 2
        item(choices, "Preview Both", #selector(preview(_:))).tag = -2
    }
    @objc private func choosePort(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let jack = ChargingPort(rawValue: raw) else { return }
        ChargingPort.preference = jack
        if jack == .disabled && effects.cue == nil { effects.stop() }
    }

    @objc private func retryMeter() {
        audio.refreshPlaying()
        syncMeter(force: true)
    }
    @objc private func audioPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func bluetoothPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func musicPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func toggleDashboard() {
        if isOpen { fold(manual: true) } else { expand(grace: 2) }
    }
    @objc private func clearShelf() { act(.clear) }
    @objc private func showShelf() { expand(shelf: true, grace: 2) }
    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func preference(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let pref = Option(rawValue: value) else { return }
        togglePreference(pref)
    }

    func appearanceMenu() { popup(themeChoices()) }

    private func themeChoices() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let current = ui.appearance
        let automatic = item(menu, "Automatic", #selector(selectLandscape(_:)))
        automatic.state = current.pinned == nil ? .on : .off
        let south = item(menu, "Southern Hemisphere", #selector(changeHemisphere))
        south.state = current.southern ? .on : .off
        let holidays = item(menu, "Holiday scenes", #selector(changeHolidays))
        holidays.state = current.holidays ? .on : .off
        menu.addItem(.separator())
        _ = item(menu, "Pin a scene")
        for scene in Landscape.allCases {
            if scene == .newYear || scene == .classic { menu.addItem(.separator()) }
            let b = item(menu, scene.rawValue, #selector(selectLandscape(_:)))
            b.representedObject = scene.rawValue
            b.image = NSImage(systemSymbolName: scene.symbol, accessibilityDescription: nil)
            b.state = current.pinned == scene ? .on : .off
        }
        return menu
    }

    @objc private func selectLandscape(_ sender: NSMenuItem) {
        ui.appearance.pinned = (sender.representedObject as? String).flatMap(Landscape.init(rawValue:))
        applyAppearance()
    }
    @objc private func changeHemisphere() {
        ui.appearance.southern.toggle()
        ui.appearance.pinned = nil
        applyAppearance()
    }
    @objc private func changeHolidays() {
        ui.appearance.holidays.toggle()
        ui.appearance.pinned = nil
        applyAppearance()
    }
    private func applyAppearance() {
        ui.appearance.write()
        effects.landscape = ui.landscape
        expand(grace: 2.5, page: .today)
    }

    func mediaHelp() {
        let menu = NSMenu()
        _ = item(menu, "System media keys need Accessibility access")
        _ = item(menu, "Use your keyboard, or allow Orbit to send media keys.")
        menu.addItem(.separator())
        _ = item(menu, "Request access…", #selector(requestMediaControl))
        _ = item(menu, "Open player", #selector(showPlayer))
        popup(menu)
    }
    @objc private func showPlayer() { act(.player) }
    @objc private func requestMediaControl() {
        if !CGRequestPostEventAccess() {
            if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
