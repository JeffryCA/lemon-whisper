import Carbon
import Foundation
import AppKit

extension Notification.Name {
    static let toggleRecordingHotKey = Notification.Name("toggleRecordingHotKey")
    static let rewriteHotKey = Notification.Name("rewriteHotKey")
    static let cancelRecordingHotKey = Notification.Name("cancelRecordingHotKey")
}

private func hotKeyHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                            nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr else { return OSStatus(eventNotHandledErr) }
    let action: Notification.Name
    switch key.signature {
    case HotKeyManager.toggleSignature: action = .toggleRecordingHotKey
    case HotKeyManager.rewriteSignature: action = .rewriteHotKey
    case HotKeyManager.cancelSignature: action = .cancelRecordingHotKey
    default: return OSStatus(eventNotHandledErr)
    }
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: action, object: nil)
    }
    return noErr
}

enum HotKeyManager {
    static let toggleSignature: OSType = 32
    static let rewriteSignature: OSType = 34
    static let cancelSignature: OSType = 33
    private static var globalFlagsMonitor: Any?
    private static var localFlagsMonitor: Any?
    private static var detector = ModifierTapDetector()
    private static var activeGestures: [RecordingShortcut.DoubleTap] = []
    private static var handlerInstalled = false

    static func registerHotKeys(
        into hotKeyRefs: inout [EventHotKeyRef],
        shortcuts: [RecordingShortcut], signature: OSType
    ) {
        installEventHandlerOnce()
        unregisterToggleRecordingHotKeys(&hotKeyRefs)

        if signature == cancelSignature {
            activeGestures = shortcuts.compactMap(\.doubleTap)
            detector = ModifierTapDetector()
        }
        for (index, shortcut) in shortcuts.enumerated() where shortcut.doubleTap == nil {
            let toggleHotKeyID = EventHotKeyID(signature: signature, id: UInt32(index + 1))
            var hotKeyRef: EventHotKeyRef?
            debugLog("⌨️ Registering global hotkey with keyCode=\(shortcut.keyCode) modifiers=\(shortcut.carbonModifiers)")

            let registerStatus = RegisterEventHotKey(
                shortcut.keyCode,
                shortcut.carbonModifiers,
                toggleHotKeyID,
                GetEventDispatcherTarget(),
                0,
                &hotKeyRef
            )

            if registerStatus == noErr, let hotKeyRef {
                hotKeyRefs.append(hotKeyRef)
                debugLog("✅ Registered global hotkey \(shortcut.displayString)")
            } else {
                debugLog("❌ Failed to register global hotkey \(shortcut.displayString) (status: \(registerStatus))")
            }
        }

        installCancelRecordingMonitorIfNeeded()
    }

    private static func unregisterToggleRecordingHotKeys(_ hotKeyRefs: inout [EventHotKeyRef]) {
        for existingRef in hotKeyRefs {
            UnregisterEventHotKey(existingRef)
        }
        hotKeyRefs.removeAll()
    }

    private static func installEventHandlerOnce() {
        guard !handlerInstalled else { return }
        handlerInstalled = true

        let installStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            hotKeyHandler,
            1,
            [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))],
            nil,
            nil
        )

        if installStatus == noErr {
            debugLog("✅ Installed global hotkey event handler")
        } else {
            debugLog("❌ Failed to install hotkey handler (status: \(installStatus))")
        }
    }

    private static func installCancelRecordingMonitorIfNeeded() {
        guard globalFlagsMonitor == nil, localFlagsMonitor == nil else { return }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handleFlagsChanged(event)
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handleFlagsChanged(event)
            return event
        }
    }

    private static func handleFlagsChanged(_ event: NSEvent) {
        guard !activeGestures.isEmpty, let gesture = detector.consume(event), activeGestures.contains(gesture) else { return }
        NotificationCenter.default.post(name: .cancelRecordingHotKey, object: nil)
    }
}

/// Count two standalone press/release cycles. A chord or another key interrupts the gesture.
struct ModifierTapDetector {
    private var pressed: RecordingShortcut.DoubleTap?
    private var previous: (gesture: RecordingShortcut.DoubleTap, time: TimeInterval)?

    mutating func consume(_ event: NSEvent) -> RecordingShortcut.DoubleTap? {
        let gesture: RecordingShortcut.DoubleTap
        switch (event.type, Int(event.keyCode)) {
        case (.flagsChanged, kVK_Control), (.flagsChanged, kVK_RightControl): gesture = .control
        case (.flagsChanged, kVK_Option), (.flagsChanged, kVK_RightOption): gesture = .option
        default: self = Self(); return nil
        }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        if flags == (gesture == .control ? .control : .option) {
            pressed = gesture
        } else if flags.isEmpty, pressed == gesture {
            pressed = nil
            if let previous, previous.gesture == gesture, event.timestamp - previous.time <= 0.35 {
                self.previous = nil
                return gesture
            }
            previous = (gesture, event.timestamp)
        } else {
            self = Self()
        }
        return nil
    }
}
