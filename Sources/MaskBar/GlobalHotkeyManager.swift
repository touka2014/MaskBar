import AppKit
import Carbon.HIToolbox
import MaskBarCore

/// Registers global shortcuts using Carbon's EventHotKey API.
/// This requires neither Input Monitoring nor Accessibility permissions.
@MainActor
final class GlobalHotkeyManager {
    private static let signature: OSType = 0x4D534B42 // 'MSKB'
    private static let toggleID: UInt32 = 1
    private static let settingsID: UInt32 = 2

    struct Status: Equatable {
        let toggleRegistered: Bool
        let settingsRegistered: Bool
    }

    private var eventHandlerRef: EventHandlerRef?
    private var registered: [EventHotKeyRef] = []
    private var onToggle: (@MainActor () -> Void)?
    private var onOpenSettings: (@MainActor () -> Void)?

    init(onToggle: @escaping @MainActor () -> Void, onOpenSettings: @escaping @MainActor () -> Void) {
        self.onToggle = onToggle
        self.onOpenSettings = onOpenSettings
    }

    @discardableResult
    func update(enabled: Bool, toggleShortcut: HotkeyShortcut, settingsShortcut: HotkeyShortcut) -> Status {
        unregisterAll()
        if enabled { installHandlerIfNeeded() }
        guard enabled, eventHandlerRef != nil else { return .init(toggleRegistered: false, settingsRegistered: false) }
        return .init(toggleRegistered: register(toggleShortcut, id: Self.toggleID),
                     settingsRegistered: settingsShortcut != toggleShortcut && register(settingsShortcut, id: Self.settingsID))
    }

    func stop() {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        onToggle = nil
        onOpenSettings = nil
    }

    private func register(_ shortcut: HotkeyShortcut, id: UInt32) -> Bool {
        guard shortcut.isValid else { return false }
        var carbonModifiers: UInt32 = 0
        if shortcut.command { carbonModifiers |= UInt32(cmdKey) }
        if shortcut.option { carbonModifiers |= UInt32(optionKey) }
        if shortcut.control { carbonModifiers |= UInt32(controlKey) }
        if shortcut.shift { carbonModifiers |= UInt32(shiftKey) }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, carbonModifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        registered.append(ref)
        return true
    }

    private func unregisterAll() {
        for ref in registered { UnregisterEventHotKey(ref) }
        registered.removeAll(keepingCapacity: true)
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var pressedID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressedID
            )
            guard status == noErr, pressedID.signature == GlobalHotkeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                switch pressedID.id {
                case GlobalHotkeyManager.toggleID:
                    manager.onToggle?()
                case GlobalHotkeyManager.settingsID:
                    manager.onOpenSettings?()
                default:
                    break
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, userData, &eventHandlerRef)
    }
}
