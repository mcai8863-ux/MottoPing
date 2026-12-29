import Carbon
import Foundation

final class GlobalHotKeyController {
    private enum Shortcut: UInt32 {
        case showSettings = 1
        case previousMotto = 2
        case nextMotto = 3
    }

    private var hotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private let onShowSettings: () -> Void
    private let onPreviousMotto: () -> Void
    private let onNextMotto: () -> Void

    init(
        onShowSettings: @escaping () -> Void,
        onPreviousMotto: @escaping () -> Void,
        onNextMotto: @escaping () -> Void
    ) {
        self.onShowSettings = onShowSettings
        self.onPreviousMotto = onPreviousMotto
        self.onNextMotto = onNextMotto
    }

    deinit {
        unregister()
    }

    func registerShortcuts() {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let controller = Unmanaged<GlobalHotKeyController>
                    .fromOpaque(userData)
                    .takeUnretainedValue()
                DispatchQueue.main.async {
                    controller.perform(shortcutID: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )

        register(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(optionKey), shortcut: .showSettings)
        register(keyCode: UInt32(kVK_PageUp), modifiers: 0, shortcut: .previousMotto)
        register(keyCode: UInt32(kVK_PageDown), modifiers: 0, shortcut: .nextMotto)
    }

    private func register(keyCode: UInt32, modifiers: UInt32, shortcut: Shortcut) {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: fourCharCode("MTPG"), id: shortcut.rawValue)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let hotKeyRef {
            hotKeyRefs.append(hotKeyRef)
        }
    }

    private func perform(shortcutID: UInt32) {
        guard let shortcut = Shortcut(rawValue: shortcutID) else { return }
        switch shortcut {
        case .showSettings:
            onShowSettings()
        case .previousMotto:
            onPreviousMotto()
        case .nextMotto:
            onNextMotto()
        }
    }

    private func unregister() {
        for hotKeyRef in hotKeyRefs {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRefs.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func fourCharCode(_ string: String) -> OSType {
        var result: OSType = 0
        for scalar in string.unicodeScalars.prefix(4) {
            result = (result << 8) + OSType(scalar.value)
        }
        return result
    }
}
