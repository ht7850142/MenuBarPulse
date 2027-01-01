import Carbon.HIToolbox
import Foundation

/// 零权限全局快捷键控制器（基于 Carbon RegisterEventHotKey：⌃⌥H）
@MainActor
final class GlobalHotKey {
    private static let hotKeySignature: OSType = 0x4D42_5048 // "MBPH"
    private static let hotKeyIDValue: UInt32 = 1

    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var handlerRef: EventHandlerRef?
    private(set) var isEnabled: Bool = false

    var onTrigger: (() -> Void)?

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    /// 开启/关闭快捷键；返回 false 表示注册失败（通常是组合键已被其他应用占用）
    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard isEnabled != enabled else { return true }
        if enabled {
            isEnabled = register()
            return isEnabled
        }
        isEnabled = false
        unregister()
        return true
    }

    func invalidate() {
        isEnabled = false
        unregister()
    }

    private func register() -> Bool {
        unregister()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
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
                guard status == noErr,
                      hotKeyID.signature == GlobalHotKey.hotKeySignature,
                      hotKeyID.id == GlobalHotKey.hotKeyIDValue else {
                    return OSStatus(eventNotHandledErr)
                }

                let instance = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    instance.onTrigger?()
                }
                return noErr
            },
            1,
            &eventSpec,
            userData,
            &handlerRef
        )

        guard installStatus == noErr else { return false }

        let keyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIDValue)
        let regStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_H),
            UInt32(controlKey | optionKey),
            keyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if regStatus != noErr {
            unregister()
            return false
        }
        return true
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }
}
