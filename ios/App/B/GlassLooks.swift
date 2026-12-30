import SwiftUI

/// Half the screen, so the page behind it shows each change as you make it.
@available(iOS 26.0, *)
struct GlassLooks: View {
    @ObservedObject private var looks = LookStore.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { LookOptions().padding(.vertical, 12) }
                .navigationTitle("Colors and Background").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .tint(Ink.accent).preferredColorScheme(looks.scheme)
        .presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

/// Colors, background and its sliders: in the sheet above, and in Settings.
@available(iOS 26.0, *)
struct LookOptions: View {
    @ObservedObject private var looks = LookStore.shared
    @Environment(\.colorScheme) private var scheme
    @State private var editing: GlassPalette?
    @State private var deleting: GlassPalette?
    var body: some View {
        let dark = scheme == .dark, look = Look.shared
                VStack(alignment: .leading, spacing: 22) {
                    Picker("Light or dark", selection: Binding(get: { looks.mode }, set: { looks.set($0) })) { ForEach(LookStore.Mode.allCases, id: \.self) { Text($0 == .auto ? "Automatic" : $0.name).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, 20)
                    part("Background") { ForEach(Backdrop.allCases.filter { $0.drawn == nil || Film.shared != nil }) { b in card(b.name, on: look.backdrop == b, look: .init(scene: b, inks: .make(dark: dark, time: .afternoon, palette: looks.palette(for: b)), tune: look.tune(dark: dark))) { looks.pick(b) } } }
                    part("Colors") { ForEach(looks.all) { p in card(p.name, on: look.palette.id == p.id, look: .init(scene: look.backdrop, inks: .make(dark: dark, time: .afternoon, palette: p), tune: look.tune(dark: dark))) { looks.pick(p) }.contextMenu { menu(p) } }
                        Button { editing = GlassPalette(id: "", name: "", accent: look.palette.accent, shapes: look.palette.shapes) } label: {
                            VStack(spacing: 7) { Image(systemName: "plus").font(.title2.weight(.medium)).foregroundStyle(Ink.accent).frame(width: 78, height: 102).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 16)); Text("New").font(.caption.weight(.medium)).foregroundStyle(Ink.ink) }.frame(width: 82).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel("New palette")
                    }
                    if looks.mine.contains(look.palette) {
                        HStack(spacing: 10) { Button("Edit \(look.palette.name)", systemImage: "pencil") { editing = look.palette }.buttonStyle(.glass).foregroundStyle(Ink.accent).lineLimit(1); Button("Delete", systemImage: "trash") { deleting = look.palette }.buttonStyle(.glass).foregroundStyle(Ink.late) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 20)
                    }
                    VStack(spacing: 14) {
                        dial("Opacity", \.opacity); dial("Color", \.color); dial("Softness", \.softness)
                        if look.backdrop.film { dial("Grain", \.grain) }
                        if look.backdrop.moves { dial("Speed", \.speed) }
                        HStack { Text("For \(dark ? "dark" : "light") mode. \(dark ? "Light" : "Dark") mode keeps its own.").font(.footnote).foregroundStyle(Ink.quiet); Spacer(); Button("Reset") { looks.tune(dark: dark, Tune()) }.buttonStyle(.glass).foregroundStyle(Ink.ink).disabled(look.tune(dark: dark) == Tune()) }
                    }.padding(.horizontal, 20)
                }
        .tint(Ink.accent).task { await looks.load() }
        .sheet(item: $editing) { PaletteMaker(start: $0) }
        .confirmationDialog("Delete \(deleting?.name ?? "this palette")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete", role: .destructive) { Task { _ = await looks.save { $0.removeAll { $0.id == p.id } } } }
        } message: { _ in Text("It goes from your other devices too.") }
    }
    @ViewBuilder private func menu(_ p: GlassPalette) -> some View {
        if looks.mine.contains(p) { Button("Edit", systemImage: "pencil") { editing = p } }
        Button("Make a Copy", systemImage: "plus.square.on.square") { editing = GlassPalette(id: "", name: p.name + " copy", accent: p.accent, shapes: p.shapes) }
        if looks.mine.contains(p) { Button("Delete", systemImage: "trash", role: .destructive) { deleting = p } }
    }
    private func part<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(t).font(.headline).foregroundStyle(Ink.ink).padding(.horizontal, 20); ScrollView(.horizontal) { LazyHStack(spacing: 10) { c() }.padding(.horizontal, 20) }.scrollIndicators(.hidden).frame(height: 132) }
    }
    private func card(_ name: String, on: Bool, look: Film.Look, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 7) {
                LookPicture(look: look).frame(width: 78, height: 102).clipShape(.rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(on ? Ink.accent : Ink.line, lineWidth: on ? 3 : 1) }
                Text(name).font(.caption.weight(on ? .bold : .medium)).foregroundStyle(Ink.ink).lineLimit(1)
            }.frame(width: 82).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func dial(_ name: String, _ key: WritableKeyPath<Tune, Double>) -> some View {
        let dark = scheme == .dark
        return HStack(spacing: 14) { Text(name).foregroundStyle(Ink.ink).frame(width: 82, alignment: .leading); Slider(value: Binding(get: { Look.shared.tune(dark: dark)[keyPath: key] }, set: { var t = Look.shared.tune(dark: dark); t[keyPath: key] = $0; looks.tune(dark: dark, t) }), in: 0...1).accessibilityLabel(name) }
    }
}

/// A small still of a background in some colors.
struct LookPicture: View {
    var look: Film.Look, size = CGSize(width: 78, height: 102)
    @State private var shown: CGImage?
    var body: some View {
        let inks = look.inks, tune = look.tune
        if look.scene.drawn != nil {
            Color(native: NativeColor(hex: look.scene.film ? inks.film[0] : inks.paper)).overlay { if let shown { Image(decorative: shown, scale: 3).resizable().scaledToFill() } }.clipped()
                .task(id: look) { if shown != nil { try? await Task.sleep(for: .milliseconds(120)); if Task.isCancelled { return } }; shown = Film.shared?.picture(look, size) }
        } else {
            Canvas { c, size in
                c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(native: NativeColor(hex: inks.paper))))
                let b = Backdrop.base, k = max(size.width / b.width, size.height / b.height), t = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: k, y: k).translatedBy(x: -b.width / 2, y: -b.height / 2)
                for p in look.scene.pieces { var d = c; d.addFilter(.blur(radius: p.blur * k * (0.55 + tune.softness))); d.fill(Path(p.path).applying(t), with: .color(Color(native: NativeColor(hex: inks.shown(p.color, tune))).opacity(p.alpha * tune.opacity))) }
            }.clipped()
        }
    }
}
