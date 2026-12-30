import SwiftUI

/// A color picker that stays gentle: hues across, light to deep down, and how strong they are. For an exact color, type its code.
@available(iOS 26.0, *)
struct SoftColors: View {
    @Binding var hex: String
    /// The strongest it gets: background shapes need less than buttons and classes do.
    var most = 0.125
    @State private var h = 0.6
    @State private var depth = 0.4
    @State private var strength = 0.7
    @State private var typed = ""
    @State private var mine = ""
    @State private var wide: CGFloat = 300
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ColorField(size: CGSize(width: wide, height: 180), strength: strength * most, h: h, depth: depth, now: Color(hex: hex)) { h = $0; depth = $1; send() }
            HStack(spacing: 12) {
                Text("Muted").foregroundStyle(Ink.quiet)
                Slider(value: Binding(get: { strength }, set: { strength = $0; send() }), in: 0...1).accessibilityLabel("How strong the color is")
                Text("Vivid").foregroundStyle(Ink.quiet)
            }.font(.subheadline)
            HStack(spacing: 12) {
                Circle().fill(Color(hex: hex)).frame(width: 36, height: 36).overlay { Circle().strokeBorder(Ink.line) }
                TextField("Color code", text: $typed, prompt: Text("#4353C4")).font(.body.monospaced()).foregroundStyle(Ink.ink).autocorrectionDisabled().textInputAutocapitalization(.characters).submitLabel(.done).onSubmit(enter)
                    .padding(.horizontal, 14).frame(width: 130, height: 44).background(Ink.ink.opacity(0.05), in: .capsule)
                if typed.uppercased() != hex.uppercased() { Button("Use", action: enter).buttonStyle(.glass).foregroundStyle(Ink.accent).disabled(SoftColor.clean(typed) == nil) }
            }
        }
        .frame(maxWidth: .infinity).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = $0 }
        .onAppear { read() }.onChange(of: hex) { if hex != mine { read() } else { typed = hex } }
    }
    private func send() { mine = Shade.hex(Shade.even(SoftColor.light(depth), strength * most, h)); hex = mine }
    private func enter() { if let c = SoftColor.clean(typed) { hex = c } }
    private func read() { let c = Shade.evenly(Shade.number(hex)); if c.c > 0.012 { h = c.h }; strength = min(1, c.c / most); depth = min(1, max(0, (SoftColor.top - c.l) / SoftColor.reach)); typed = hex.uppercased() }
}

/// The last swatch in a row of colors: any other one, from the gentle picker.
@available(iOS 26.0, *)
struct SoftSwatch: View {
    var name: String
    @Binding var hex: String
    var on = false
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            ZStack {
                if on { Circle().fill(Color(hex: hex)) } else {
                    Circle().fill(AngularGradient(colors: stride(from: 0.0, through: 1, by: 0.125).map { Color(native: NativeColor(hex: Shade.even(0.82, 0.09, $0))) }, center: .center))
                    Image(systemName: "plus").font(.footnote.weight(.bold)).foregroundStyle(Color(0x20233A, 0x20233A))
                }
            }.frame(width: 34, height: 34).padding(4).overlay { Circle().strokeBorder(on ? Ink.accent : .clear, lineWidth: 2.5) }.contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(name)
        .sheet(isPresented: $open) {
            NavigationStack {
                SoftColors(hex: $hex).padding(20).frame(maxHeight: .infinity, alignment: .top).navigationTitle("Color").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { open = false } } }
            }.tint(Ink.accent).presentationDetents([.height(400)])
        }
    }
}

/// Makes or changes a palette, with its light and dark versions on show while you work.
@available(iOS 26.0, *)
struct PaletteMaker: View {
    var start: GlassPalette
    @Environment(\.dismiss) private var dismiss
    @State private var p: GlassPalette
    /// The color being changed: the accent, or one of the five shapes.
    @State private var at = -1
    @State private var saving = false
    init(start: GlassPalette) { self.start = start; _p = State(initialValue: start) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        ForEach([false, true], id: \.self) { d in
                            let a = p.id == "ink" ? (light: 0x4353C4, dark: 0x9FACFF) : Shade.accent(p.accent)
                            LookPicture(look: .init(scene: Look.shared.backdrop, inks: .make(dark: d, time: .afternoon, palette: shown), tune: Look.shared.tune(dark: d)), size: CGSize(width: 180, height: 130)).frame(height: 130).frame(maxWidth: .infinity)
                                .overlay(alignment: .bottomLeading) { Text(d ? "Dark" : "Light").font(.footnote.weight(.semibold)).foregroundStyle(d ? Color(0xFFFFFF, 0x15183A) : Color(0xFFFFFF, 0xFFFFFF)).padding(.horizontal, 12).frame(height: 28).background(Color(native: NativeColor(hex: d ? a.dark : a.light)), in: .capsule).padding(10) }
                                .clipShape(.rect(cornerRadius: 20))
                        }
                    }
                    TextField("Name", text: $p.name, prompt: Text("Name it").foregroundStyle(Ink.quiet)).foregroundStyle(Ink.ink).submitLabel(.done).padding(.horizontal, 16).frame(height: 50).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 16))
                    part("Buttons and links") { swatch(-1, "Buttons and links") }
                    part("Behind the glass") { HStack(spacing: 8) { ForEach(0..<5, id: \.self) { swatch($0, "Color \($0 + 1)") } } }
                    SoftColors(hex: Binding(get: { at < 0 ? p.accent : p.shapes[at] }, set: { if at < 0 { p.accent = $0 } else { p.shapes[at] = $0 } }), most: at < 0 ? 0.125 : 0.085).id(at)
                    Text("Colors are adjusted a little where they'd make words hard to read.").font(.footnote).foregroundStyle(Ink.quiet)
                }.padding(20)
            }
            .navigationTitle(start.id.isEmpty ? "New palette" : "Edit palette").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(start.id.isEmpty ? "Add" : "Save", action: save).disabled(saving || p.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }.tint(Ink.accent)
    }
    private var shown: GlassPalette { var q = p; if q.id.isEmpty { q.id = "new" }; return q }
    private func part<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 8) { Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.quiet); c() } }
    private func swatch(_ i: Int, _ name: String) -> some View {
        Button { at = i } label: { Circle().fill(Color(hex: i < 0 ? p.accent : p.shapes[i])).frame(width: 36, height: 36).padding(4).overlay { Circle().strokeBorder(at == i ? Ink.ink : .clear, lineWidth: 2.5) }.contentShape(.circle) }
            .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(at == i ? .isSelected : [])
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
