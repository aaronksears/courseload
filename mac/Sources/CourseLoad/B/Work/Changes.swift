import SwiftUI

/// Changes to assignments made in design B. Each can be taken back with Undo in the Edit menu.
@MainActor
enum Changes {
    static func save(_ a: Assignment, _ patch: Patch?, _ name: String, _ undo: UndoManager?) {
        guard let patch else { return }
        let back = WeekPlan.undo(patch, on: a)
        register(a.id, back, patch, name, undo)
        Task {
            let ok = await Store.shared.update(a.id, patch)
            if ok, patch["status"] as? String == "done" { splash(a) }
        }
    }
    private static func register(_ id: String, _ back: Patch, _ again: Patch, _ name: String, _ undo: UndoManager?) {
        guard !back.isEmpty else { return }
        undo?.registerUndo(withTarget: Store.shared) { store in
            MainActor.assumeIsolated {
                register(id, again, back, name, undo)
                Task { await store.update(id, back) }
            }
        }
        undo?.setActionName(name)
    }

    /// Not started, in progress, done, and around again, like the circle in design A.
    static func step(_ a: Assignment, _ undo: UndoManager?) { set(a, a.workStatus.next, undo) }
    static func set(_ a: Assignment, _ s: WorkStatus, _ undo: UndoManager?) {
        save(a, WeekPlan.status(a, s), s == .done ? "Finish" : "Change Status", undo)
    }

    static func splash(_ a: Assignment) {
        let hex = (Store.shared.klass(a.class_id)?.color ?? "").trimmingCharacters(in: ["#", " "])
        NotificationCenter.default.post(name: .inkDrop, object: UInt32(hex, radix: 16) ?? 0x4353C4)
    }
}
