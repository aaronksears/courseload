import Carbon
import Foundation

/// Shortcuts that work from any app while recording:
///   Control-Option-M  mark an important moment
///   Control-Option-P  pause or resume
@MainActor
final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?

    private enum ID: UInt32 { case mark = 1, pause = 2 }

    func register() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            Task { @MainActor in HotKeys.shared.pressed(id) }
            return noErr
        }, 1, &spec, nil, &handler)

        let mods = UInt32(controlKey | optionKey)
        add(UInt32(kVK_ANSI_M), mods, .mark)
        add(UInt32(kVK_ANSI_P), mods, .pause)
    }

    private func add(_ key: UInt32, _ mods: UInt32, _ id: ID) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x434C_4844), id: id.rawValue) // "CLHD"
        RegisterEventHotKey(key, mods, hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }

    private func pressed(_ id: UInt32) {
        let rec = AppModel.shared.recorder
        switch ID(rawValue: id) {
        case .mark:
            Task {
                if let t = await rec.mark() {
                    Notifier.post(title: "Marked as important", body: "At \(RecordingClock.format(t))", path: "/record")
                }
            }
        case .pause:
            if rec.state == .recording { rec.pause() } else if rec.state == .paused { rec.resume() }
        case .none:
            break
        }
    }
}

enum RecordingClock {
    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
