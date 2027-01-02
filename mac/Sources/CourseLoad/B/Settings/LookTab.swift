import AppKit
import SwiftUI

struct LookTab: View {
    @ObservedObject private var looks = LookStore.shared
    @Environment(\.colorScheme) private var scheme
    @AppStorage("b.week.sunday") private var sunday = true
    @AppStorage(Cheer.key) private var celebrate = true
    @AppStorage("b.spotlight") private var spotlight = true
    @State private var editing: GlassPalette?
    @State private var deleting: GlassPalette?
    @State private var loading = false
    @State private var trouble: String?

    var body: some View {
        Panel(title: "Look") {
            SetRow(title: "Style") {
                Segments(items: [("a", "Classic"), ("b", "Liquid Glass")], choice: "b", name: "Style") { if $0 == "a" { SettingsWindow.shared.close(); DesignSwitch.use(.a); NSApp.mainMenu = AppDelegate.buildMenu() } }.frame(width: 250)
            }
            SetRow(title: "Light or dark") {
                Segments(items: LookStore.Mode.allCases.map { ($0.rawValue, $0.name) }, choice: looks.mode.rawValue, name: "Light or dark") { looks.set(.init(rawValue: $0) ?? .auto) }.frame(width: 250)
            }
        }
        Panel(title: "Colors") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(looks.all) { p in
                    PaletteCard(palette: p, on: Look.shared.palette.id == p.id) { looks.pick(p) }
                        .contextMenu {
                            if looks.mine.contains(p) { Button("Edit...") { editing = p } }
                            Button("Make a Copy...") { editing = GlassPalette(id: "", name: p.name + " copy", accent: p.accent, shapes: p.shapes) }
                            if looks.mine.contains(p) { Divider(); Button("Delete", role: .destructive) { deleting = p } }
                        }
                }
                Button { let p = Look.shared.palette; editing = GlassPalette(id: "", name: "", accent: p.accent, shapes: p.shapes) } label: {
                    VStack(spacing: 8) { Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Ink.accent); Text("New Palette").fontWeight(.semibold).foregroundStyle(Ink.ink) }
                        .frame(maxWidth: .infinity).frame(height: PaletteCard.height).background(Ink.row, in: .rect(cornerRadius: 14)).contentShape(.rect)
                }.buttonStyle(.plain).modifier(Outline(radius: 14))
            }
            if let p = looks.mine.first(where: { $0.id == Look.shared.palette.id }) {
                HStack(spacing: 10) { Button("Edit \(p.name)...") { editing = p }; Button("Delete", role: .destructive) { deleting = p }; Spacer() }.padding(.top, 5)
            }
        }
        Panel(title: "Background") {
            SetSwitch("Holiday backgrounds", on: Binding(get: { looks.holidays }, set: { v in withAnimation(.snappy(duration: 0.25)) { looks.set(holidays: v) } }))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(looks.scenes) { b in if b == .own, Look.shared.own == nil || loading { ownCard } else { BackdropCard(scene: b, on: Look.shared.backdrop == b) { looks.pick(b) } } }
            }
            if Look.shared.backdrop == .own { HStack(spacing: 10) { Button("Replace...") { chooseOwn() }; Button("Remove", role: .destructive) { OwnMedia.shared.remove() }; Spacer() }.disabled(loading).padding(.top, 5) }
            if let trouble { Say(trouble, bad: true) }
            if Look.shared.backdrop != .blank { tuning }
        }
        Panel(title: "Effect") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) { ForEach(Effect.allCases) { e in EffectCard(effect: e, on: Look.shared.effect == e) { looks.pick(e) } } }
        }
        .task { await looks.load() }
        .sheet(item: $editing) { PaletteEditor(start: $0) }
        .confirmationDialog("Delete \(deleting?.name ?? "this palette")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { p in
            Button("Delete", role: .destructive) { Task { _ = await looks.save { $0.removeAll { $0.id == p.id } } } }
        } message: { _ in Text("It goes from your other devices too.") }
        Panel(title: "On this Mac") {
            SetSwitch("Show Sunday in the week", on: $sunday)
            SetSwitch("Celebrations", on: $celebrate)
            SetSwitch("Find things in Spotlight", "Names and dates only", on: $spotlight)
        }
        .onChange(of: spotlight) { Task { await Spotlight.shared.update() } }
    }
}

extension LookTab {
    /// Before there's a photo or video, and while one is being copied in.
    fileprivate var ownCard: some View {
        Button { chooseOwn() } label: {
            VStack(spacing: 8) { if loading { ProgressView().controlSize(.small) } else { Image(systemName: "photo.badge.plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Ink.accent) }; Text("Photo or Video").fontWeight(.semibold).foregroundStyle(Ink.ink) }
                .frame(maxWidth: .infinity).frame(height: 136).background(Ink.row, in: .rect(cornerRadius: 14)).contentShape(.rect)
        }.buttonStyle(.plain).modifier(Outline(radius: 14)).disabled(loading)
    }
    fileprivate func chooseOwn() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image, .movie]; p.canChooseDirectories = false; p.prompt = "Choose"
        guard p.runModal() == .OK, let u = p.url else { return }
        loading = true; trouble = nil
        Task { do { try await OwnMedia.shared.use(u) } catch { trouble = error.localizedDescription }; loading = false }
    }
    private var dark: Bool { scheme == .dark }
    /// What the picked background can change. Light and dark mode each keep their own.
    @ViewBuilder fileprivate var tuning: some View {
        let scene = Look.shared.backdrop, now = Look.shared.tune(dark: dark)
        VStack(spacing: 12) {
            dial("Opacity", \.opacity)
            dial("Color", \.color)
            dial("Softness", \.softness)
            if scene.film { dial("Grain", \.grain) }
            if scene.moves { dial("Speed", \.speed) }
        }.padding(.top, 8)
        HStack {
            Say("For \(dark ? "dark" : "light") mode")
            Button("Reset") { looks.tune(dark: dark, Look.shared.start(scene)) }.disabled(now == Look.shared.start(scene))
        }
    }
    private func dial(_ name: String, _ key: WritableKeyPath<Tune, Double>) -> some View {
        SetRow(title: name) {
            Slider(value: Binding(get: { Look.shared.tune(dark: dark)[keyPath: key] }, set: { var t = Look.shared.tune(dark: dark); t[keyPath: key] = $0; looks.tune(dark: dark, t) }), in: 0...1)
                .tint(Ink.accent).frame(width: 250).accessibilityLabel(name)
        }
    }
}

/// A small picture of a background, in the colors and at the settings it would have.
private struct BackdropCard: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var looks = LookStore.shared
    var scene: Backdrop, on: Bool, pick: () -> Void
    var body: some View {
        let inks = Inks.make(dark: scheme == .dark, time: .afternoon, palette: looks.palette(for: scene)), tune = Look.shared.tune(dark: scheme == .dark, scene)
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 0) {
                if scene.drawn != nil || scene == .own { FilmPicture(look: .init(scene: scene, inks: inks, tune: tune)).frame(height: 96) } else { Canvas { c, size in
                    c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(nsColor: NSColor(hex: inks.paper))))
                    let k = max(size.width / Backdrop.base.width, size.height / Backdrop.base.height), t = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: k, y: k).translatedBy(x: -Backdrop.base.width / 2, y: -Backdrop.base.height / 2)
                    for p in scene.pieces {
                        var d = c; d.addFilter(.blur(radius: p.blur * k * (0.55 + tune.softness)))
                        let color = Color(nsColor: NSColor(hex: inks.shown(p.color, tune))), shape = Path(p.path).applying(t)
                        d.fill(shape, with: .color(color.opacity(p.alpha * tune.opacity)))
                    }
                }
                .frame(height: 96).clipped() }
                HStack(spacing: 6) {
                    Text(scene.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) }
                }.padding(.horizontal, 12).frame(height: 40)
            }
            .background(Ink.row).clipShape(.rect(cornerRadius: 14)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline(on: on, radius: 14)).accessibilityLabel(scene.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct EffectCard: View {
    var effect: Effect, on: Bool, pick: () -> Void
    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 0) {
                EffectPicture(effect: effect).frame(height: 76).clipped()
                HStack(spacing: 6) {
                    Text(effect.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) }
                }.padding(.horizontal, 12).frame(height: 40)
            }
            .background(Ink.row).clipShape(.rect(cornerRadius: 14)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline(on: on, radius: 14)).accessibilityLabel(effect.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct FilmPicture: View {
    private struct Pair: Hashable { var own: Own?, look: Film.Look }
    var look: Film.Look
    @State private var shown: CGImage?
    var body: some View {
        Color(nsColor: NSColor(hex: look.scene.film ? look.inks.film[0] : look.inks.paper))
            .overlay { if let shown { Image(decorative: shown, scale: 2).resizable().scaledToFill() } }
            .clipped()
            .task(id: Pair(own: look.scene == .own ? Look.shared.own : nil, look: look)) {
                // Waits for a slider to pause, so dragging one doesn't redraw every picture on the way.
                if shown != nil { try? await Task.sleep(for: .milliseconds(120)); if Task.isCancelled { return } }
                let size = CGSize(width: 220, height: 96)
                shown = look.scene == .own ? OwnMedia.shared.picture(look, size) : Film.shared?.picture(look, size)
            }
    }
}

struct PaletteCard: View {
    static let height: CGFloat = 122
    @Environment(\.colorScheme) private var scheme
    var palette: GlassPalette, on: Bool, pick: () -> Void
    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 0) {
                // With a strong background on, this is that background in these colors.
                if Look.shared.backdrop.film { FilmPicture(look: .init(scene: Look.shared.backdrop, inks: .make(dark: scheme == .dark, time: .afternoon, palette: palette), tune: Look.shared.tune(dark: scheme == .dark))).frame(height: 82) }
                else { PalettePicture(palette: palette, dark: scheme == .dark).frame(height: 82) }
                HStack(spacing: 6) {
                    Text(palette.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) }
                }.padding(.horizontal, 12).frame(height: 40)
            }
            .background(Ink.row).clipShape(.rect(cornerRadius: 14)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline(on: on, radius: 14)).accessibilityLabel(palette.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct PalettePicture: View {
    var palette: GlassPalette, dark: Bool
    var body: some View {
        let inks = Inks.make(dark: dark, time: .afternoon, palette: palette), a = palette.accents
        let spots: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [(0.08, 0.2, 1.1), (0.88, 0.05, 1), (0.62, 1.05, 1), (0.2, 1.1, 0.9), (0.45, 0.1, 0.8)]
        GeometryReader { g in
            ZStack {
                Color(nsColor: NSColor(hex: inks.paper))
                ForEach(Array(inks.shapes.enumerated()), id: \.offset) { i, c in
                    Circle().fill(Color(nsColor: NSColor(hex: c))).frame(width: g.size.height * spots[i].r * 1.25).position(x: g.size.width * spots[i].x, y: g.size.height * spots[i].y)
                }.blur(radius: 15)
                HStack(spacing: 7) {
                    Capsule().fill(Color(nsColor: NSColor(hex: dark ? a.dark : a.light))).frame(width: 34, height: 16)
                    Capsule().fill((dark ? Color.white : .white).opacity(dark ? 0.16 : 0.6)).overlay { Capsule().strokeBorder(.white.opacity(dark ? 0.2 : 0.8)) }.frame(width: 44, height: 16)
                }
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// Makes or changes a palette, with both versions on show while you work.
private struct PaletteEditor: View {
    @Environment(\.dismiss) private var dismiss
    var start: GlassPalette
    @State private var p: GlassPalette
    /// The color being changed: the accent, or one of the five shapes.
    @State private var at = -1
    @State private var saving = false
    init(start: GlassPalette) { self.start = start; _p = State(initialValue: start) }

    var body: some View {
        SetSheet(title: start.id.isEmpty ? "New palette" : "Edit palette", width: 640) {
            FormField(hint: "Name it", text: $p.name, starts: start.id.isEmpty)
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    part("Buttons and links") { swatch(-1, "Buttons and links") }
                    part("Behind the glass") { HStack(spacing: 14) { ForEach(0..<5, id: \.self) { swatch($0, "Shape \($0 + 1)") } } }
                    SoftPicker(hex: Binding(get: { at < 0 ? p.accent : p.shapes[at] }, set: { if at < 0 { p.accent = $0 } else { p.shapes[at] = $0 } }), most: at < 0 ? 0.125 : 0.085).id(at)
                }
                VStack(spacing: 12) {
                    ForEach([false, true], id: \.self) { d in
                        PalettePicture(palette: shown, dark: d).frame(height: 138).clipShape(.rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Ink.line) }
                            .overlay(alignment: .bottomLeading) { Text(d ? "Dark" : "Light").font(.callout.weight(.medium)).foregroundStyle(Color(nsColor: NSColor(hex: d ? 0xECEDF6 : 0x20233A))).padding(12) }
                    }
                }
            }
        } buttons: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { save() } label: { MainLabel(start.id.isEmpty ? "Add Palette" : "Save") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(saving || p.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
    private var shown: GlassPalette { var q = p; if q.id.isEmpty { q.id = "new" }; return q }
    private func part<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 10) { Text(t).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet); c().padding(.leading, 4) } }
    private func swatch(_ i: Int, _ name: String) -> some View {
        Button { at = i } label: { Circle().fill(Color(hex: i < 0 ? p.accent : p.shapes[i])).frame(width: 30, height: 30).overlay { Circle().strokeBorder(at == i ? Ink.ink : Ink.line, lineWidth: at == i ? 2 : 1).padding(at == i ? -4 : 0) }.contentShape(.circle) }
            .buttonStyle(DotButton()).accessibilityLabel(name).accessibilityAddTraits(at == i ? .isSelected : [])
    }
    private func save() {
        var q = p; q.name = String(q.name.trimmingCharacters(in: .whitespaces).prefix(80)); if q.id.isEmpty { q.id = UUID().uuidString.lowercased() }
        saving = true
        Task {
            if await LookStore.shared.save({ list in if let i = list.firstIndex(where: { $0.id == q.id }) { list[i] = q } else { list.append(q) } }) { LookStore.shared.pick(q); dismiss() }
            saving = false
        }
    }
}
