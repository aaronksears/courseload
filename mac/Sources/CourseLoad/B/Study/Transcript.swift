import SwiftUI

/// The transcript as one piece of text: click a line to play it, select words to have them
/// explained, and with Fix Typos on, just type in it.
struct TranscriptSide: View {
    struct Again: Decodable, Equatable { var find: String, replace: String, lines: Int }
    private struct Fixed: Decodable { var recording: FullRecording, again: Again? }
    @Environment(\.colorScheme) private var scheme
    var rec: FullRecording
    @ObservedObject var player: LecturePlayerModel
    @Binding var fixing: Bool
    var set: (FullRecording) -> Void, patch: ([String: Any]) -> Void
    @State private var hands = TranscriptHands()
    @State private var follow = true
    @State private var ends = CGSize.zero
    @State private var renaming: String?
    @State private var name = ""
    @State private var again: Again?
    @State private var busy = false
    @State private var picked: Passage?
    @State private var asking: Passage?
    @State private var images: [String: NSImage] = [:]
    @State private var photo: String?

    var body: some View {
        let lines = rec.flatLines, now = player.playing || player.time > 0 ? lines.lastIndex { $0.start <= player.time + 0.05 } : nil
        if lines.isEmpty { Text(waiting).foregroundStyle(Ink.quiet).padding(.horizontal, 24) } else {
            VStack(spacing: 0) {
                if fixing { Text("Click in a line and type. Return saves it, and Escape puts it back.").font(.callout).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 8).transition(.opacity) }
                TranscriptText(rec: rec, lines: lines, now: now, follow: follow && player.playing, fixing: fixing, dark: scheme == .dark, images: images, hands: hands)
                    .mask { FadeMask(ends: ends) }
                    .modifier(ExplainsSelection(rec: rec, seek: { player.seek($0) }, picked: $picked, asking: $asking))
                    .overlay(alignment: .bottom) { bottom(now) }
            }
            .animation(.snappy(duration: 0.22), value: fixing).animation(.snappy(duration: 0.22), value: again)
            .onAppear(perform: connect).onChange(of: rec.id) { connect() }
            .onChange(of: player.playing) { if $1 { follow = true } }
            .onChange(of: fixing) { picked = nil; if !$1 { hands.finish?(); again = nil } }
            .task(id: rec.livePhotos.map(\.id)) {
                for p in rec.livePhotos where images[p.id] == nil { if let r = try? await APIClient.shared?.ok("GET", "/photos/\(p.id)/image"), let i = NSImage(data: r.data) { images[p.id] = i } }
            }
            .alert("Rename speaker", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Professor, me, classmate", text: $name)
                Button("Save") { if let r = renaming { var n = rec.speaker_names ?? [:]; n[r] = name.trimmingCharacters(in: .whitespaces); patch(["speaker_names": n]) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Renames this speaker everywhere in this recording.") }
            .sheet(isPresented: Binding(get: { photo != nil }, set: { if !$0 { photo = nil } })) { PhotoView(rec: rec, images: images, at: $photo, set: set) { player.seek($0) } }
        }
    }

    @ViewBuilder private func bottom(_ now: Int?) -> some View {
        if let a = again {
            HStack(spacing: 12) {
                Text("“\(a.find)” is in \(a.lines) other \(a.lines == 1 ? "line" : "lines"). Change \(a.lines == 1 ? "it" : "them") to “\(a.replace)” too?").foregroundStyle(Ink.ink).lineLimit(3)
                Spacer(minLength: 4)
                Button("No") { again = nil }
                Button { fixAll(a) } label: { MainLabel(a.lines == 1 ? "Fix It" : "Fix All \(a.lines)") }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(busy)
            }
            .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 10).background(Ink.under, in: .rect(cornerRadius: 18)).glassEffect(.regular, in: .rect(cornerRadius: 18)).padding(12).transition(.move(edge: .bottom).combined(with: .opacity))
        } else if player.playing, !follow, !fixing {
            Button("Follow Along", systemImage: "arrow.down.to.line") { follow = true; if let now { hands.show?(now) } }
                .buttonStyle(.plain).foregroundStyle(Ink.ink).padding(.horizontal, 15).padding(.vertical, 8).glassEffect(.regular.interactive(), in: .capsule).padding(.bottom, 12)
        }
    }

    private func connect() {
        hands.play = { player.seek($0) }
        hands.toggle = { player.toggle() }
        hands.skip = { player.skip($0) }
        hands.rename = { name = $1 ?? ""; renaming = $0 }
        hands.scrolled = { if follow { follow = false }; if asking == nil { picked = nil } }
        hands.ends = { if ends != $0 { ends = $0 } }
        hands.photo = { photo = $0 }
        hands.picked = { t, r in if asking == nil { picked = t.flatMap { $0.count < 3 ? nil : Passage(text: $0, rect: r, source: "transcript") } } }
        hands.explain = { asking = Passage(text: $0, rect: $1, source: "transcript") }
        hands.marks = { patch(["marks": $0]) }
        hands.fix = { fixing = $0 }
        hands.save = { n, was, text in
            do {
                guard let r = try await APIClient.shared?.ok("PATCH", "/recordings/\(rec.id)/lines/\(n)", json: ["was": was, "text": text]).decode(Fixed.self) else { return false }
                set(r.recording); again = r.again; return true
            } catch { Store.shared.say(error.localizedDescription, error: true); return false }
        }
    }
    private func fixAll(_ a: Again) {
        busy = true
        Task {
            defer { busy = false }
            do { if let r = try await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/lines/replace", json: ["find": a.find, "replace": a.replace]).decode(Fixed.self) { set(r.recording); again = nil } }
            catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }

    private var waiting: String {
        if let p = rec.parts.first(where: { $0.status == "transcribing" }) { return "Transcribing on \(MacOwner.mac), \(p.progress ?? 0)%." }
        switch rec.status {
        case "empty", "recording": return "The audio is still uploading. The transcript appears here once it's ready."
        case "waiting": return "Waiting for \(MacOwner.mac). It's transcribed when the Mac is plugged in or above 40% battery."
        case "failed": return "Transcribing failed. Choose Transcribe Again from the menu at the top."
        default: return "No speech was found in this recording."
        }
    }
}

/// What the text view asks the page to do, and the other way around.
@MainActor
final class TranscriptHands {
    var play: (Double) -> Void = { _ in }, toggle: () -> Void = {}, skip: (Double) -> Void = { _ in }
    var rename: (String, String?) -> Void = { _, _ in }, scrolled: () -> Void = {}, ends: (CGSize) -> Void = { _ in }, photo: (String) -> Void = { _ in }
    var picked: (String?, CGRect) -> Void = { _, _ in }, explain: (String, CGRect) -> Void = { _, _ in }, marks: ([Double]) -> Void = { _ in }, fix: (Bool) -> Void = { _ in }
    var save: (_ line: Int, _ was: String, _ text: String) async -> Bool = { _, _, _ in false }
    var show: ((Int) -> Void)?, finish: (() -> Void)?
}

private extension NSAttributedString.Key {
    static let said = NSAttributedString.Key("CourseLoadSaid"), lineRow = NSAttributedString.Key("CourseLoadLineRow")
    static let speaker = NSAttributedString.Key("CourseLoadSpeaker"), photoId = NSAttributedString.Key("CourseLoadPhoto")
}

private struct TranscriptText: NSViewRepresentable {
    var rec: FullRecording, lines: [FullRecording.FlatLine], now: Int?, follow: Bool, fixing: Bool, dark: Bool, images: [String: NSImage], hands: TranscriptHands

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let v = PassageView.make { TranscriptView(frame: .zero, textContainer: $0) }, scroll = NSScrollView(), c = context.coordinator
        v.layoutManager?.allowsNonContiguousLayout = true
        v.textContainerInset = NSSize(width: 14, height: 4); v.autoresizingMask = .width; v.delegate = c; v.owner = c; v.insertionPointColor = NSColor(Ink.accent)
        v.allowsUndo = true; v.isRichText = false; v.usesFindBar = true
        v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false; v.isAutomaticTextReplacementEnabled = false
        v.setAccessibilityLabel("Transcript")
        v.picked = { [weak c] in c?.report($0) }
        scroll.documentView = v; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false; scroll.contentInsets.bottom = 16
        c.watch(scroll, v)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator, was = c.parent.now
        c.parent = self
        guard let v = scroll.documentView as? TranscriptView else { return }
        c.refresh(v)
        if v.isEditable != fixing { v.isEditable = fixing; v.isContinuousSpellCheckingEnabled = fixing; if fixing { c.begin(v) } }
        if was != now || v.now != now { v.now = now; if follow, !fixing, let now { c.show(now) } }
    }
    static func dismantleNSView(_ s: NSScrollView, coordinator: Coordinator) { coordinator.finish() }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranscriptText
        private weak var view: TranscriptView?
        private let undo = UndoManager()
        private var built: String?, dark: Bool?
        /// The line being typed in, and how it read before.
        private var dirty: (row: Int, was: String)?
        private var typed: (row: Int, range: NSRange)?
        private var quiet = false
        init(_ p: TranscriptText) { parent = p }

        func watch(_ s: NSScrollView, _ v: TranscriptView) {
            view = v; s.contentView.postsBoundsChangedNotifications = true
            let c = NotificationCenter.default
            c.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: s.contentView)
            c.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification, object: v); v.postsFrameChangedNotifications = true
            c.addObserver(self, selector: #selector(byHand), name: NSScrollView.willStartLiveScrollNotification, object: s)
            parent.hands.show = { [weak self] in self?.show($0) }; parent.hands.finish = { [weak self] in self?.finish() }
        }
        @objc private func moved() {
            guard let v = view, let s = v.enclosingScrollView else { return }
            let top = s.contentView.bounds.minY, hidden = v.frame.height + s.contentInsets.bottom - s.contentView.bounds.height
            let e = CGSize(width: min(36, max(0, top)), height: min(36, max(0, hidden - top)))
            DispatchQueue.main.async { self.parent.hands.ends(e) }
        }
        @objc private func byHand() { parent.hands.scrolled() }

        // MARK: the text

        func refresh(_ v: TranscriptView) {
            // Never pull the text out from under someone who's typing in it.
            guard dirty == nil else { return }
            let p = parent, mark = p.lines.map { "\($0.lineId ?? -1)\u{1}\($0.text)\u{1}\($0.original ?? "")" }.joined(separator: "\n") + "\u{2}\(p.rec.marks)\(p.rec.speaker_names ?? [:])\(p.rec.livePhotos.map { "\($0.id)\($0.caption ?? "")" })\(p.images.keys.sorted())"
            guard mark != built || dark != p.dark else { return }
            built = mark; dark = p.dark
            let sel = v.selectedRange(), at = v.enclosingScrollView?.contentView.bounds.origin
            let text = make(), same = text.string == v.string
            quiet = true; v.textStorage?.setAttributedString(text)
            if !same { undo.removeAllActions() }
            v.setSelectedRange(NSRange(location: min(sel.location, text.length), length: same ? sel.length : 0)); quiet = false
            if let at { v.enclosingScrollView?.contentView.scroll(to: at) }
        }
        private func make() -> NSAttributedString {
            let out = NSMutableAttributedString(), p = parent, ink = NSColor(Ink.ink), faint = NSColor(Ink.quiet), accent = NSColor(Ink.accent)
            func style(_ before: CGFloat, _ after: CGFloat, _ head: CGFloat, tabs: Bool = false) -> NSParagraphStyle {
                let s = NSMutableParagraphStyle(); s.lineSpacing = 4; s.paragraphSpacingBefore = before; s.paragraphSpacing = after; s.headIndent = head; s.firstLineHeadIndent = tabs ? 0 : head
                if tabs { s.tabStops = [NSTextTab(textAlignment: .right, location: 46), NSTextTab(textAlignment: .left, location: 60)] }
                return s
            }
            let row = style(6, 6, 60, tabs: true), who = style(12, 2, 60), small = NSFont.systemFont(ofSize: 12)
            for (i, l) in p.lines.enumerated() {
                let last = i > 0 ? p.lines[i - 1] : nil
                if let last, last.partIndex != l.partIndex { out.append(NSAttributedString(string: "Recording resumed\n", attributes: [.font: small, .foregroundColor: faint, .paragraphStyle: who])) }
                if let s = l.speaker, last?.speaker != s || last?.partIndex != l.partIndex { out.append(NSAttributedString(string: p.rec.speakerName(s) + "\n", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: accent, .paragraphStyle: who, .speaker: s, .cursor: NSCursor.pointingHand, .toolTip: "Rename this speaker"])) }
                let t = NSMutableAttributedString(string: "\t\(timestamp(l.start))\t", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular), .foregroundColor: faint])
                t.append(NSAttributedString(string: l.text, attributes: said(i)))
                if p.rec.marks.contains(where: { l.start <= $0 && l.start >= $0 - 30 }) {
                    let a = NSTextAttachment(); a.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "Marked")?.withSymbolConfiguration(.init(pointSize: 11, weight: .regular).applying(.init(paletteColors: [accent])))
                    t.append(NSAttributedString(string: "  ", attributes: [.font: small])); t.append(NSAttributedString(attachment: a))
                }
                t.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: ink]))
                t.addAttributes([.lineRow: i, .paragraphStyle: row], range: NSRange(location: 0, length: t.length)); out.append(t)
                let next = p.lines.indices.contains(i + 1) ? p.lines[i + 1].start : .infinity
                for x in p.rec.livePhotos where x.at_sec >= l.start && x.at_sec < next || i == 0 && x.at_sec < l.start {
                    guard let img = p.images[x.id], img.size.width > 0 else { continue }
                    let a = NSTextAttachment(), k = min(1, 320 / img.size.width, 220 / max(1, img.size.height)); a.image = img; a.bounds = CGRect(x: 0, y: 0, width: img.size.width * k, height: img.size.height * k)
                    let s = NSMutableAttributedString(attachment: a); s.append(NSAttributedString(string: (x.caption ?? "").isEmpty ? "\n" : "\u{2028}\(x.caption!)\n", attributes: [.font: small, .foregroundColor: faint]))
                    s.addAttributes([.photoId: x.id, .paragraphStyle: style(6, 10, 60), .cursor: NSCursor.pointingHand, .toolTip: "Open this photo"], range: NSRange(location: 0, length: s.length)); out.append(s)
                }
            }
            return out
        }
        private func said(_ row: Int) -> [NSAttributedString.Key: Any] { [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor(Ink.ink), .said: row] }

        /// Where one line's words are now, whatever's been typed.
        func words(_ row: Int) -> NSRange? {
            guard let s = view?.textStorage else { return nil }
            var out: NSRange?
            s.enumerateAttribute(.said, in: NSRange(location: 0, length: s.length)) { v, r, stop in if v as? Int == row { out = out.map { NSUnionRange($0, r) } ?? r } else if out != nil { stop.pointee = true } }
            return out
        }
        /// The line whose words hold, or touch, this place.
        func row(at i: Int) -> Int? {
            guard let s = view?.textStorage, s.length > 0 else { return nil }
            for j in [i, i - 1] where j >= 0 && j < s.length { if let r = s.attribute(.said, at: j, effectiveRange: nil) as? Int { return r } }
            return nil
        }
        /// Only what was said: no times, names or stars.
        func passage(_ r: NSRange) -> String {
            guard let s = view?.textStorage, r.length > 0 else { return "" }
            var out: [String] = []
            s.enumerateAttribute(.said, in: r) { v, x, _ in if v != nil { out.append((s.string as NSString).substring(with: x)) } }
            return out.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func report(_ v: PassageView) {
            guard !v.isEditable, let s = v.enclosingScrollView else { parent.hands.picked(nil, .zero); return }
            let r = v.selectedRange(), t = passage(r)
            parent.hands.picked(t.isEmpty ? nil : t, t.isEmpty ? .zero : place(r, v, s))
        }
        /// In the pane's own space, kept to the part you can see.
        func place(_ r: NSRange, _ v: PassageView, _ s: NSScrollView) -> CGRect {
            let b = v.box(r), seen = s.contentView.bounds, c = b.intersection(seen)
            return (c.isNull ? b : c).offsetBy(dx: -seen.minX, dy: -seen.minY)
        }
        func show(_ row: Int) {
            guard let v = view, let s = v.enclosingScrollView, let r = words(row) else { return }
            let b = v.box(r), h = s.contentView.bounds.height, y = max(-s.contentInsets.top, min(b.midY - h / 2, v.frame.height + s.contentInsets.bottom - h))
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { s.contentView.setBoundsOrigin(NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView); return }
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.4; c.timingFunction = CAMediaTimingFunction(name: .easeOut); s.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: y)) } completionHandler: { MainActor.assumeIsolated { s.reflectScrolledClipView(s.contentView) } }
        }

        // MARK: fixing typos

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        /// Typing stays inside the words of one line.
        func textView(_ v: NSTextView, shouldChangeTextIn r: NSRange, replacementString s: String?) -> Bool {
            guard !quiet else { return true }
            guard let s, let n = row(at: r.location), let w = words(n), r.location >= w.location, NSMaxRange(r) <= NSMaxRange(w) else { NSSound.beep(); return false }
            let clean = s.replacingOccurrences(of: "\n", with: " ")
            guard clean == s else { v.insertText(clean, replacementRange: r); return false }
            // A line needs a letter to hold on to; Save puts an emptied line back.
            guard w.length - r.length + (s as NSString).length > 0 else { v.insertText(" ", replacementRange: r); return false }
            if dirty?.row != n { commit(); dirty = (n, (v.string as NSString).substring(with: w)) }
            typed = (n, NSRange(location: r.location, length: (s as NSString).length))
            return true
        }
        func textDidChange(_ n: Notification) {
            guard let t = typed, let s = view?.textStorage else { return }
            typed = nil
            var a = said(t.row); a[.lineRow] = t.row
            if t.range.length > 0, NSMaxRange(t.range) <= s.length { s.addAttributes(a, range: t.range); if t.range.location < s.length, let p = words(t.row).flatMap({ s.attribute(.paragraphStyle, at: $0.location, effectiveRange: nil) }) { s.addAttribute(.paragraphStyle, value: p, range: t.range) } }
        }
        func textViewDidChangeSelection(_ n: Notification) {
            guard !quiet, let v = n.object as? PassageView else { return }
            if v.isEditable { if typed == nil, let d = dirty, row(at: v.selectedRange().location) != d.row { commit() } } else { v.changed() }
        }
        func textDidEndEditing(_ n: Notification) { commit() }
        func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
            guard v.isEditable else { return false }
            switch s {
            case #selector(NSResponder.insertNewline(_:)): commit(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                if let d = dirty { dirty = nil; put(d.was, d.row); undo.removeAllActions() } else { parent.hands.fix(false) }
                return true
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                // On to the next line's words.
                let here = row(at: v.selectedRange().location) ?? 0, to = here + (s == #selector(NSResponder.insertTab(_:)) ? 1 : -1)
                if let w = words(to) { v.setSelectedRange(NSRange(location: NSMaxRange(w), length: 0)); v.scrollRangeToVisible(w) }
                return true
            default: return false
            }
        }
        func finish() { commit() }
        /// Starts at the line being heard, or the first one you can see.
        func begin(_ v: TranscriptView) {
            v.window?.makeFirstResponder(v)
            let top = v.enclosingScrollView?.contentView.bounds.minY ?? 0
            guard let n = parent.now ?? parent.lines.indices.first(where: { i in words(i).map { v.box($0).minY >= top } ?? false }), let w = words(n) else { return }
            v.setSelectedRange(NSRange(location: NSMaxRange(w), length: 0))
        }
        private func put(_ text: String, _ row: Int) {
            guard let s = view?.textStorage, let w = words(row) else { return }
            var a = said(row); a[.lineRow] = row; a[.paragraphStyle] = s.attribute(.paragraphStyle, at: w.location, effectiveRange: nil)
            let keep = view?.selectedRange().location ?? 0
            quiet = true; s.replaceCharacters(in: w, with: NSAttributedString(string: text, attributes: a)); view?.setSelectedRange(NSRange(location: min(keep, w.location + (text as NSString).length), length: 0)); quiet = false
        }
        /// Saves the line you were typing in. If that fails, it goes back to how it read.
        private func commit() {
            guard let d = dirty, let w = words(d.row), let v = view else { return }
            dirty = nil
            let text = (v.string as NSString).substring(with: w).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty else { put(d.was, d.row); return }
            guard text != d.was, parent.lines.indices.contains(d.row), let id = parent.lines[d.row].lineId else { if text != d.was { put(d.was, d.row) }; return }
            let hands = parent.hands
            Task { @MainActor in if !(await hands.save(id, d.was, text)) { if self.dirty == nil { self.built = nil; if let v = self.view { self.refresh(v) } } } }
        }

        // MARK: the menu

        func menu(_ v: TranscriptView, at i: Int) -> NSMenu? {
            let m = NSMenu(), h = parent.hands, rec = parent.rec
            func add(_ t: String, _ f: @escaping () -> Void) { let x = NSMenuItem(title: t, action: #selector(Act.go), keyEquivalent: ""); let a = Act(f); x.target = a; x.representedObject = a; m.addItem(x) }
            let sel = v.selectedRange(), chosen = passage(sel)
            if !chosen.isEmpty, NSLocationInRange(i, sel), !v.isEditable, let s = v.enclosingScrollView {
                let r = place(sel, v, s); add("Explain…") { h.explain(chosen, r) }; add("Copy") { v.copy(nil) }; m.addItem(.separator())
            }
            guard let s = v.textStorage, i < s.length, let row = s.attribute(.lineRow, at: i, effectiveRange: nil) as? Int, parent.lines.indices.contains(row) else { return m.items.isEmpty ? nil : m }
            let l = parent.lines[row], here = rec.marks.filter { l.start <= $0 && l.start >= $0 - 30 }
            add("Play from Here") { h.play(l.start) }
            if !v.isEditable { add("Fix Typos") { [weak self] in h.fix(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if let w = self?.words(row) { v.window?.makeFirstResponder(v); v.setSelectedRange(NSRange(location: NSMaxRange(w), length: 0)) } } } }
            if let o = l.original, let id = l.lineId { add("Put Back the Original: “\(o.prefix(60))\(o.count > 60 ? "…" : "")”") { Task { _ = await h.save(id, l.text, o) } } }
            if let s = v.enclosingScrollView, let w = words(row), chosen.isEmpty, !v.isEditable { let r = place(w, v, s); add("Explain This Line…") { h.explain(l.text, r) } }
            if chosen.isEmpty { add("Copy Line") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(l.text, forType: .string) } }
            if here.isEmpty { add("Mark as Important") { h.marks(rec.marks + [l.start.rounded()]) } } else { add("Remove Mark") { h.marks(rec.marks.filter { !here.contains($0) }) } }
            return m
        }
        func clicked(_ i: Int) {
            guard let s = view?.textStorage, i < s.length else { return }
            let a = s.attributes(at: i, effectiveRange: nil)
            if let w = a[.speaker] as? String { parent.hands.rename(w, parent.rec.speaker_names?[w]) } else if let p = a[.photoId] as? String { parent.hands.photo(p) }
            else if view?.isEditable == false, let r = a[.lineRow] as? Int, parent.lines.indices.contains(r) { parent.hands.play(parent.lines[r].start) }
        }
        func key(_ k: UInt16) -> Bool {
            switch k { case 49: parent.hands.toggle(); case 123: parent.hands.skip(-15); case 124: parent.hands.skip(15); default: return false }
            return true
        }
    }
    private final class Act: NSObject { let f: () -> Void; init(_ f: @escaping () -> Void) { self.f = f }; @objc func go() { f() } }
}

final class TranscriptView: PassageView {
    fileprivate weak var owner: TranscriptText.Coordinator?
    /// The line being heard, drawn with a soft background.
    var now: Int? { didSet { if now != oldValue { needsDisplay = true } } }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard !isEditable, let now, let w = owner?.words(now) else { return }
        let b = box((string as NSString).paragraphRange(for: w)), text = box(w)
        NSColor(Ink.accent).withAlphaComponent(0.13).setFill()
        NSBezierPath(roundedRect: NSRect(x: 4, y: text.minY - 6, width: bounds.width - 8, height: max(text.height, b.height - 12) + 9), xRadius: 10, yRadius: 10).fill()
    }
    override func mouseDown(with e: NSEvent) {
        super.mouseDown(with: e)
        guard e.clickCount == 1, selectedRange().length == 0, let i = place(e) else { return }
        owner?.clicked(i)
    }
    /// The character under the pointer; past the end of a line still counts as that line.
    private func place(_ e: NSEvent) -> Int? {
        guard let lm = layoutManager, let c = textContainer, lm.numberOfGlyphs > 0 else { return nil }
        let p = convert(e.locationInWindow, from: nil), q = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        let g = lm.glyphIndex(for: q, in: c)
        guard lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).insetBy(dx: -40, dy: -6).contains(q) else { return nil }
        return lm.characterIndexForGlyph(at: g)
    }
    override func menu(for e: NSEvent) -> NSMenu? { isEditable && selectedRange().length > 0 ? super.menu(for: e) : place(e).flatMap { owner?.menu(self, at: $0) } }
    override func keyDown(with e: NSEvent) { if isEditable || !e.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty || owner?.key(e.keyCode) != true { super.keyDown(with: e) } }
    override func copy(_ sender: Any?) {
        guard let t = owner?.passage(selectedRange()), !t.isEmpty else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
    }
}

/// A photo from class, large: its caption, the moment it's from, saving and deleting.
private struct PhotoView: View {
    @Environment(\.dismiss) private var dismiss
    var rec: FullRecording, images: [String: NSImage]
    @Binding var at: String?
    var set: (FullRecording) -> Void, seek: (Double) -> Void
    @State private var caption = ""
    @State private var deleting = false

    var body: some View {
        let all = rec.livePhotos, i = all.firstIndex { $0.id == at }
        VStack(spacing: 14) {
            if let i {
                HStack {
                    Text("Photo at \(timestamp(all[i].at_sec))").font(.headline).foregroundStyle(Ink.ink)
                    Spacer()
                    Button("Earlier Photo", systemImage: "chevron.left") { step(-1) }.disabled(i == 0)
                    Button("Later Photo", systemImage: "chevron.right") { step(1) }.disabled(i == all.count - 1)
                }.labelStyle(.iconOnly)
                if let img = images[all[i].id] { Image(nsImage: img).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12)).frame(maxWidth: 820, maxHeight: 520).accessibilityLabel(caption.isEmpty ? "Photo from class" : caption) }
                TextField("Add a caption", text: $caption).textFieldStyle(.roundedBorder).onSubmit { save(all[i]) }
                HStack {
                    Button("Delete…", role: .destructive) { deleting = true }
                    Button("Save a Copy…") { if let r = images[all[i].id] { copy(r, all[i]) } }
                    Spacer()
                    Button("Play from Here") { save(all[i]); seek(max(0, all[i].at_sec - 15)); dismiss() }
                    Button("Done") { save(all[i]); dismiss() }.keyboardShortcut(.defaultAction)
                }.controlSize(.large)
            }
        }
        .padding(20).frame(minWidth: 480)
        .onChange(of: at, initial: true) { caption = all.first { $0.id == at }?.caption ?? "" }
        .confirmationDialog("Delete this photo?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { guard let id = at else { return }; Task { do { try await APIClient.shared?.ok("DELETE", "/photos/\(id)"); await reload(); dismiss() } catch { Store.shared.say(error.localizedDescription, error: true) } } }
        } message: { Text("This can't be undone.") }
    }
    private func step(_ n: Int) { let all = rec.livePhotos; guard let i = all.firstIndex(where: { $0.id == at }), all.indices.contains(i + n) else { return }; save(all[i]); at = all[i + n].id }
    private func save(_ p: FullRecording.Photo) {
        let c = caption.trimmingCharacters(in: .whitespaces)
        guard c != (p.caption ?? "") else { return }
        Task { do { try await APIClient.shared?.ok("PATCH", "/photos/\(p.id)", json: ["caption": c]); await reload() } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
    private func reload() async { if let r = try? await APIClient.shared?.get("/recordings/\(rec.id)", as: FullRecording.self) { set(r) } }
    private func copy(_ img: NSImage, _ p: FullRecording.Photo) {
        let s = NSSavePanel(); s.nameFieldStringValue = "Photo \(timestamp(p.at_sec).replacingOccurrences(of: ":", with: "-")).jpg"
        guard s.runModal() == .OK, let u = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", "/photos/\(p.id)/image") { try r.data.write(to: u) } } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}
