import PaperKit
import PencilKit
import SwiftUI

/// The pens for the page on screen: whether Apple's tool picker is out, and the page they write on.
@available(iOS 26.0, *)
@MainActor final class HandTools: ObservableObject {
    @Published fileprivate(set) var out = false
    @Published fileprivate(set) var problem: String?
    fileprivate weak var page: HandController?
    func toggle() { page?.pens(!out) }
    /// Save what's on the page now.
    func paper(_ p: Paper) { page?.paper(p) }
}

@available(iOS 26.0, *)
struct HandCanvas: UIViewControllerRepresentable {
    var id: String, paper: Paper
    @ObservedObject var tools: HandTools
    /// Goes up when another device's version should be shown.
    var version: Int
    /// What was searched for to get here.
    var words = ""
    func makeUIViewController(context: Context) -> HandController {
        let c = HandController(id, paper, tools)
        // The page before this one may have had the pens out. They went away with it.
        if tools.page != nil { DispatchQueue.main.async { tools.out = false; tools.problem = nil } }
        tools.page = c; c.words = words
        return c
    }
    func updateUIViewController(_ c: HandController, context: Context) { c.show(id, paper, version); c.words = words }
    static func dismantleUIViewController(_ c: HandController, coordinator: ()) { c.leave() }
}

/// Apple's canvas with paper under it. The page starts bigger than the screen and grows down and to the right as
/// you near its edge. The Pencil writes; fingers only move the page.
@available(iOS 26.0, *)
final class HandController: UIViewController, PaperMarkupViewController.Delegate {
    private static let first = CGSize(width: Paper.step * 108, height: Paper.step * 140)
    private let store = HandStore.shared
    private let picker: PKToolPicker, back = PaperView(), page: PaperMarkupViewController
    private weak var tools: HandTools?
    private var id: String, version = 0
    private var ready = false  // the saved writing is on the page
    private var setting = false  // a change made here, not by the Pencil
    private var dirty = false, saving = false, left = false
    private var loading: Task<Void, Never>?, marks: [UIView] = []
    var words = "" { didSet { if words != oldValue, ready { mark() } } }

    /// Nobody has a Pencil in the simulator, so tests write with a finger.
    private static var finger: Bool {
        #if targetEnvironment(simulator)
        UserDefaults.standard.bool(forKey: "hand.finger")
        #else
        false
        #endif
    }

    init(_ id: String, _ paper: Paper, _ tools: HandTools) {
        self.id = id; self.tools = tools
        picker = PKToolPicker()
        picker.stateAutosaveName = "courseload.hand"
        picker.showsDrawingPolicyControls = false
        if !UserDefaults.standard.bool(forKey: "hand.pen"), let pen = picker.toolItems.first(where: { ($0 as? PKToolPickerInkingItem)?.inkingTool.inkType == .fountainPen }) {
            picker.selectedToolItemIdentifier = pen.identifier
            UserDefaults.standard.set(true, forKey: "hand.pen")
        }
        page = PaperMarkupViewController(markup: PaperMarkup(bounds: CGRect(origin: .zero, size: Self.first)), supportedFeatureSet: HandInk.features)
        super.init(nibName: nil, bundle: nil)
        back.frame = CGRect(origin: .zero, size: Self.first); back.paper = paper
        page.contentView = back; page.delegate = self; page.zoomRange = 0.5...4
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(page); page.view.frame = view.bounds; page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; page.view.accessibilityIdentifier = "handwriting"; page.view.isUserInteractionEnabled = false
        view.addSubview(page.view); page.didMove(toParent: self)
        picker.addObserver(page)
        let touch = PencilDown { [weak self] in self?.pens(true) }
        touch.allowedTouchTypes = [UITouch.TouchType.pencil.rawValue as NSNumber]
        view.addGestureRecognizer(touch)
        picker.accessoryItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add(_:)))
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Writing set before the page is on screen is sometimes only partly drawn.
        if !ready, loading == nil { load() }
    }

    // MARK: showing a page

    private func load() {
        loading = Task { [self] in
            defer { loading = nil }
            do {
                let d = try await store.open(id)
                guard !Task.isCancelled, !dirty else { return }
                if let d {
                    let m = try await Task.detached { try HandInk.open(d) }.value
                    guard !Task.isCancelled, !dirty else { return }
                    set(m)
                }
                ready = true; page.view.isUserInteractionEnabled = true; tools?.problem = nil
                page.directTouchAutomaticallyDraws = false; page.directTouchMode = Self.finger ? .drawing : .selection
                // So the first touch of the Pencil already writes with the pen you had, before the picker is out.
                for r in [self, page] as [UIResponder] { r.pencilKitResponderState.activeToolPicker = picker; r.pencilKitResponderState.toolPickerVisibility = .hidden }
                if let pen = picker.selectedToolItem as? PKToolPickerInkingItem { page.drawingTool = pen.inkingTool }
                page.becomeFirstResponder()
                grow()
                mark()
            } catch {
                tools?.problem = error is MarkupError ? "This page couldn't be opened." : error.localizedDescription
            }
        }
    }
    private func set(_ m: PaperMarkup) {
        setting = true
        back.frame = m.bounds
        page.markup = m
        setting = false
    }
    func show(_ id: String, _ paper: Paper, _ version: Int) {
        self.id = id  // the same page, going on as a copy after a clash
        back.paper = paper
        if version != self.version { self.version = version; if !dirty, !saving, loading == nil { load() } }
    }

    /// Mark the words that were searched for, under the ink, and go to the first.
    private func mark() {
        clearMarks()
        guard words.count > 1, let m = page.markup else { return }
        let words = words
        Task { [self] in
            let found = await Task.detached { await HandInk.find(words, in: m) }.value
            guard words == self.words, !dirty, let first = found.first else { return }
            clearMarks()
            for r in found {
                let v = UIView(frame: r.insetBy(dx: -5, dy: -3))
                v.backgroundColor = .systemYellow.withAlphaComponent(0.4); v.layer.cornerRadius = 7
                back.addSubview(v); marks.append(v)
            }
            var see = page.contentVisibleFrame
            guard !see.contains(first) else { return }
            see.origin = CGPoint(x: max(0, first.maxX - see.width * 0.9), y: max(0, first.midY - see.height / 3))
            page.setContentVisibleFrame(see, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
    private func clearMarks() { marks.forEach { $0.removeFromSuperview() }; marks = [] }

    // MARK: writing

    /// More room before you reach the edge. Undo, zoom and place all stay as they are.
    private func grow() {
        guard var m = page.markup else { return }
        let r = m.contentsRenderFrame, s = m.bounds.size
        guard !r.isNull, !r.isInfinite else { return }
        func more(_ now: CGFloat, _ end: CGFloat, _ room: CGFloat, _ by: CGFloat) -> CGFloat { end + room > now ? ((end + room + by) / Paper.step).rounded(.up) * Paper.step : now }
        let size = CGSize(width: more(s.width, r.maxX, 1000, 1000), height: more(s.height, r.maxY, 1600, 2400))
        guard size != s else { return }
        m.bounds = CGRect(origin: .zero, size: size)
        set(m)
    }
    func paperMarkupViewControllerDidBeginDrawing(_ c: PaperMarkupViewController) { if tools?.out == false { pens(true) } }
    func paperMarkupViewControllerDidChangeSelection(_ c: PaperMarkupViewController) { takeBack() }
    func paperMarkupViewControllerDidChangeMarkup(_ c: PaperMarkupViewController) {
        guard ready, !setting else { return }
        clearMarks()
        takeBack()
        grow()
        dirty = true
        save()
    }
    /// One save at a time, each with the newest writing.
    private func save() {
        guard !saving else { return }
        saving = true
        let held = id
        store.hold(held)
        Task { [self] in
            while dirty, let m = page.markup {
                dirty = false
                do { store.write(id, try await m.dataRepresentation()) } catch { tools?.problem = "This page couldn't be saved."; break }
            }
            saving = false
            store.letGo(held)
            if left { await store.flush() }
        }
    }
    func paper(_ p: Paper) {
        guard ready, let m = page.markup else { return }
        Task { if let d = try? await m.dataRepresentation() { store.setPaper(id, p.rawValue, ink: d) } }
    }
    func leave() {
        left = true
        loading?.cancel()
        // The pens' button outlives the page when the sides of a lecture change.
        DispatchQueue.main.async { [self] in if tools?.page === self || tools?.page == nil { tools?.out = false; tools?.problem = nil } }
        for r in [self, page] as [UIResponder] { r.pencilKitResponderState.toolPickerVisibility = .hidden }
        if !saving { Task { await store.flush() } }
    }

    // MARK: the pens

    func pens(_ on: Bool) {
        guard on != tools?.out else { return }
        // They belong to the page and everything on it, so a selected shape or text box keeps them.
        for r in [self, page] as [UIResponder] { r.pencilKitResponderState.activeToolPicker = picker; r.pencilKitResponderState.toolPickerVisibility = on ? .visible : .hidden }
        if on { page.becomeFirstResponder() } else { page.view.endEditing(true); page.resignFirstResponder() }
        tools?.out = on
    }
    /// Adding something can leave nothing in charge of the pens. The page takes over again.
    private func takeBack() {
        DispatchQueue.main.async { [weak self] in
            guard let self, tools?.out == true, presentedViewController == nil, !page.view.holdsFirstResponder, !page.isFirstResponder else { return }
            page.becomeFirstResponder()
        }
    }
    @objc private func add(_ b: UIBarButtonItem) {
        let m = MarkupEditViewController(supportedFeatureSet: HandInk.features)
        m.delegate = page; m.modalPresentationStyle = .popover; m.popoverPresentationController?.barButtonItem = b
        present(m, animated: true)
    }
}

/// Notices the Pencil landing on the page, and leaves the touch to the canvas.
private final class PencilDown: UIGestureRecognizer {
    private let down: () -> Void
    init(_ down: @escaping () -> Void) { self.down = down; super.init(target: nil, action: nil); cancelsTouchesInView = false; delaysTouchesEnded = false }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { down(); state = .failed }
}

private extension UIView { var holdsFirstResponder: Bool { isFirstResponder || subviews.contains { $0.holdsFirstResponder } } }
