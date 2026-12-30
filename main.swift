import AppKit
import CoreAudio

// MARK: - CoreAudio helpers

let systemObject = AudioObjectID(kAudioObjectSystemObject)

func address(_ selector: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func readUInt32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var addr = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr ? value : nil
}

func readName(_ id: AudioObjectID) -> String? {
    var addr = address(kAudioObjectPropertyName)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
}

struct Mic {
    let id: AudioObjectID
    let name: String
    let transport: UInt32

    var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
}

/// All real input devices (aggregate and hidden devices are skipped).
func listMics() -> [Mic] {
    var addr = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(systemObject, &addr, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(systemObject, &addr, 0, nil, &size, &ids) == noErr else { return [] }
    ids = Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))

    return ids.compactMap { id in
        var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
        var streamSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0,
              readUInt32(id, kAudioDevicePropertyIsHidden) != 1,
              let name = readName(id) else { return nil }
        let transport = readUInt32(id, kAudioDevicePropertyTransportType) ?? 0
        guard transport != kAudioDeviceTransportTypeAggregate,
              transport != kAudioDeviceTransportTypeAutoAggregate else { return nil }
        return Mic(id: id, name: name, transport: transport)
    }
}

func currentInputID() -> AudioObjectID? {
    readUInt32(systemObject, kAudioHardwarePropertyDefaultInputDevice)
}

@discardableResult
func setInput(_ mic: Mic) -> Bool {
    var addr = address(kAudioHardwarePropertyDefaultInputDevice)
    var id = mic.id
    let status = AudioObjectSetPropertyData(systemObject, &addr, 0, nil,
                                            UInt32(MemoryLayout<AudioObjectID>.size), &id)
    if status != noErr { NSLog("Could not switch input to %@ (error %d)", mic.name, status) }
    return status == noErr
}

// MARK: - Menu bar app

final class SoundFixer: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferredKey = "preferredMicName"
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var paused = false
    private var preferredWasPresent = false
    private var enforceUntil = Date.distantPast
    private var pending: DispatchWorkItem?

    // Stored by name: a USB device's UID can change with the port it is plugged into.
    private var preferredName: String? {
        get { UserDefaults.standard.string(forKey: preferredKey) }
        set { UserDefaults.standard.set(newValue, forKey: preferredKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        if preferredName == nil {
            let current = currentInputID()
            preferredName = listMics().first { $0.id == current && !$0.isBluetooth }?.name
        }

        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var addr = address(selector)
            let status = AudioObjectAddPropertyListenerBlock(systemObject, &addr, .main) { [weak self] _, _ in
                self?.scheduleCheck()
            }
            if status != noErr { NSLog("Could not watch audio changes (error %d)", status) }
        }
        check()
    }

    /// Audio changes arrive in bursts, so wait briefly for them to settle.
    private func scheduleCheck() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.check() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func check() {
        let mics = listMics()
        let preferred = mics.first { $0.name == preferredName && !$0.isBluetooth }

        // When the preferred mic comes back, macOS may still be shuffling inputs: hold it for a few seconds.
        if preferred != nil && !preferredWasPresent { enforceUntil = Date().addingTimeInterval(5) }
        preferredWasPresent = preferred != nil

        guard !paused else { return }
        let currentID = currentInputID()
        let current = mics.first { $0.id == currentID }

        if let preferred, Date() < enforceUntil, current?.id != preferred.id {
            switchTo(preferred, from: current)
        } else if let current, current.isBluetooth,
                  let target = preferred ?? mics.first(where: { $0.isBuiltIn }) {
            switchTo(target, from: current)
        }
    }

    private func switchTo(_ mic: Mic, from old: Mic?) {
        if setInput(mic) { NSLog("Input switched: %@ -> %@", old?.name ?? "none", mic.name) }
    }

    private func updateIcon() {
        let name = paused ? "mic.slash" : "mic.badge.plus"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "macos-sound-fixer")
            ?? NSImage(systemSymbolName: "mic", accessibilityDescription: "macos-sound-fixer")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = paused ? "Sound fixer: paused" : "Sound fixer: active"
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let mics = listMics()
        let currentID = currentInputID()

        add(menu, "Current input: \(mics.first { $0.id == currentID }?.name ?? "none")")
        menu.addItem(.separator())
        add(menu, "Preferred mic")
        let choices = mics.filter { !$0.isBluetooth }
        for mic in choices {
            let item = add(menu, mic.name, #selector(choosePreferred(_:)))
            item.representedObject = mic.name
            item.state = mic.name == preferredName ? .on : .off
            item.indentationLevel = 1
        }
        if let preferredName, !choices.contains(where: { $0.name == preferredName }) {
            let item = add(menu, "\(preferredName) (not connected)")
            item.state = .on
            item.indentationLevel = 1
        }
        menu.addItem(.separator())
        add(menu, "Pause (allow AirPods mic)", #selector(togglePause)).state = paused ? .on : .off
        add(menu, "Quit", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = action != nil
        menu.addItem(item)
        return item
    }

    @objc private func choosePreferred(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        preferredName = name
        preferredWasPresent = true
        enforceUntil = .distantPast
        if let mic = listMics().first(where: { $0.name == name && !$0.isBluetooth }) { setInput(mic) }
    }

    @objc private func togglePause() {
        paused.toggle()
        updateIcon()
        check()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

// MARK: - Entry point

let arguments = CommandLine.arguments
if arguments.contains("--status") {
    let current = currentInputID()
    for mic in listMics() {
        print("\(mic.id == current ? "*" : " ") \(mic.name)\(mic.isBluetooth ? " [Bluetooth]" : "")")
    }
    exit(0)
}
if let flag = arguments.firstIndex(of: "--set-input"), flag + 1 < arguments.count {
    guard let mic = listMics().first(where: { $0.name == arguments[flag + 1] }) else {
        print("No such microphone")
        exit(1)
    }
    exit(setInput(mic) ? 0 : 1)
}

// Only one copy should run, whether started at login or opened by hand.
if let bundleID = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
       .contains(where: { $0.processIdentifier != getpid() }) {
    exit(0)
}

let app = NSApplication.shared
let fixer = SoundFixer()
app.delegate = fixer
app.setActivationPolicy(.accessory)
app.run()
