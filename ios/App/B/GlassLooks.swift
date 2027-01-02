import PhotosUI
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
    @State private var choosing = false
    @State private var picked: PhotosPickerItem?
    @State private var loading = false
    @State private var trouble: String?
    var body: some View {
        // These two don't show a palette's colors, so its card has to.
        let dark = scheme == .dark, look = Look.shared, bare = [.blank, .own].contains(look.backdrop) || look.backdrop.sky != nil
                VStack(alignment: .leading, spacing: 22) {
                    Picker("Light or dark", selection: Binding(get: { looks.mode }, set: { looks.set($0) })) { ForEach(LookStore.Mode.allCases, id: \.self) { Text($0 == .auto ? "Automatic" : $0.name).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, 20)
                    part("Background", holidays: true) { ForEach(looks.scenes) { b in if b == .own, look.own == nil || loading { ownCard } else { card(b.name, on: look.backdrop == b, look: .init(scene: b, inks: .make(dark: dark, time: .afternoon, palette: looks.palette(for: b)), tune: look.tune(dark: dark, b))) { looks.pick(b) } } } }
                    if look.backdrop == .own {
                        HStack(spacing: 10) { Button("Replace", systemImage: "photo") { choosing = true }.buttonStyle(.glass).foregroundStyle(Ink.accent); Button("Remove", systemImage: "trash") { OwnMedia.shared.remove() }.buttonStyle(.glass).foregroundStyle(Ink.late) }.font(.subheadline.weight(.semibold)).disabled(loading).padding(.horizontal, 20)
                    }
                    if let trouble { Text(trouble).font(.subheadline).foregroundStyle(Ink.late).padding(.horizontal, 20) }
                    part("Effect", 102) { ForEach(Effect.allCases) { e in
                        Button { looks.pick(e) } label: {
                            VStack(spacing: 7) {
                                EffectPicture(effect: e).frame(width: 78, height: 72).clipShape(.rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(look.effect == e ? Ink.accent : Ink.line, lineWidth: look.effect == e ? 3 : 1) }
                                Text(e.name).font(.caption.weight(look.effect == e ? .bold : .medium)).foregroundStyle(Ink.ink).lineLimit(1)
                            }.frame(width: 82).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel(e.name).accessibilityAddTraits(look.effect == e ? .isSelected : [])
                    } }
                    part("Colors") { ForEach(looks.all) { p in card(p.name, on: look.palette.id == p.id, look: .init(scene: bare ? .plain : look.backdrop, inks: .make(dark: dark, time: .afternoon, palette: p), tune: bare ? Tune() : look.tune(dark: dark))) { looks.pick(p) }.contextMenu { menu(p) } }
                        Button { editing = GlassPalette(id: "", name: "", accent: look.palette.accent, shapes: look.palette.shapes) } label: {
                            VStack(spacing: 7) { Image(systemName: "plus").font(.title2.weight(.medium)).foregroundStyle(Ink.accent).frame(width: 78, height: 102).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 16)); Text("New").font(.caption.weight(.medium)).foregroundStyle(Ink.ink) }.frame(width: 82).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel("New palette")
                    }
                    if looks.mine.contains(look.palette) {
                        HStack(spacing: 10) { Button("Edit \(look.palette.name)", systemImage: "pencil") { editing = look.palette }.buttonStyle(.glass).foregroundStyle(Ink.accent).lineLimit(1); Button("Delete", systemImage: "trash") { deleting = look.palette }.buttonStyle(.glass).foregroundStyle(Ink.late) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 20)
                    }
                    if look.backdrop != .blank { VStack(spacing: 14) {
                        dial("Opacity", \.opacity); dial("Color", \.color); dial("Softness", \.softness)
                        if look.backdrop.film { dial("Grain", \.grain) }
                        if look.backdrop.moves { dial("Speed", \.speed) }
                        HStack { Text("For \(dark ? "dark" : "light") mode. \(dark ? "Light" : "Dark") mode keeps its own.").font(.footnote).foregroundStyle(Ink.quiet); Spacer(); Button("Reset") { looks.tune(dark: dark, look.start(look.backdrop)) }.buttonStyle(.glass).foregroundStyle(Ink.ink).disabled(look.tune(dark: dark) == look.start(look.backdrop)) }
                    }.padding(.horizontal, 20) }
                }
        .tint(Ink.accent).task { await looks.load() }
        .sheet(item: $editing) { PaletteMaker(start: $0) }
        .photosPicker(isPresented: $choosing, selection: $picked, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil; loading = true; trouble = nil
            Task {
                do {
                    guard let f = try await item.loadTransferable(type: PickedFile.self) else { throw OwnMedia.Unreadable() }
                    defer { try? FileManager.default.removeItem(at: f.url) }
                    try await OwnMedia.shared.use(f.url)
                } catch { trouble = error.localizedDescription }
                loading = false
            }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this palette")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete", role: .destructive) { Task { _ = await looks.save { $0.removeAll { $0.id == p.id } } } }
        } message: { _ in Text("It goes from your other devices too.") }
    }
    /// Before there's a photo or video, and while one is being copied in.
    private var ownCard: some View {
        Button { choosing = true } label: {
            VStack(spacing: 7) {
                Group { if loading { ProgressView() } else { Image(systemName: "photo.badge.plus").font(.title2.weight(.medium)).foregroundStyle(Ink.accent) } }.frame(width: 78, height: 102).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 16))
                Text(Backdrop.own.name).font(.caption.weight(.medium)).foregroundStyle(Ink.ink)
            }.frame(width: 82).contentShape(.rect)
        }.buttonStyle(.plain).disabled(loading).accessibilityLabel(loading ? "Adding your background" : "Choose a photo or video")
    }
    @ViewBuilder private func menu(_ p: GlassPalette) -> some View {
        if looks.mine.contains(p) { Button("Edit", systemImage: "pencil") { editing = p } }
        Button("Make a Copy", systemImage: "plus.square.on.square") { editing = GlassPalette(id: "", name: p.name + " copy", accent: p.accent, shapes: p.shapes) }
        if looks.mine.contains(p) { Button("Delete", systemImage: "trash", role: .destructive) { deleting = p } }
    }
    private func part<C: View>(_ t: String, _ tall: CGFloat = 132, holidays: Bool = false, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(t).font(.headline).foregroundStyle(Ink.ink); Spacer()
                if holidays {
                    Text("Holidays").font(.subheadline).foregroundStyle(Ink.quiet).accessibilityHidden(true)
                    Toggle("Holiday backgrounds", isOn: Binding(get: { looks.holidays }, set: { v in withAnimation(.snappy(duration: 0.25)) { looks.set(holidays: v) } })).labelsHidden()
                }
            }.padding(.horizontal, 20)
            ScrollView(.horizontal) { LazyHStack(spacing: 10) { c() }.padding(.horizontal, 20) }.scrollIndicators(.hidden).frame(height: tall)
        }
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

/// A photo or video from the library, copied to a file of our own.
private struct PickedFile: Transferable {
    var url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { try keep($0) }
        FileRepresentation(importedContentType: .image) { try keep($0) }
    }
    private static func keep(_ f: ReceivedTransferredFile) throws -> PickedFile {
        let to = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + f.file.pathExtension)
        try FileManager.default.copyItem(at: f.file, to: to); return PickedFile(url: to)
    }
}

/// A small still of a background in some colors.
struct LookPicture: View {
    var look: Film.Look, size = CGSize(width: 78, height: 102)
    @State private var shown: CGImage?
    private struct Pair: Hashable { var own: Own?, look: Film.Look }
    var body: some View {
        let inks = look.inks, tune = look.tune
        if look.scene == .own {
            Color(native: NativeColor(hex: inks.paper)).overlay { if let shown { Image(decorative: shown, scale: 2).resizable().scaledToFill() } }.clipped()
                .task(id: Pair(own: Look.shared.own, look: look)) { if shown != nil { try? await Task.sleep(for: .milliseconds(120)); if Task.isCancelled { return } }; shown = OwnMedia.shared.picture(look, size) }
        } else if look.scene.drawn != nil {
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
