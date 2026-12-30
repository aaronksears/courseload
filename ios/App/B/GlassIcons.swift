import SwiftUI

/// The line in a class's form that shows its icon, and opens the choices.
@available(iOS 26.0, *)
struct IconField: View {
    @Binding var klass: ClassInfo
    @State private var open = false
    var body: some View {
        let now = ClassIcon.of(klass)
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Icon")
            Button { open = true } label: {
                HStack(spacing: 12) {
                    GlassTile(klass: klass, size: 36)
                    Text((klass.icon ?? "").isEmpty ? "Automatic (\(now.name.lowercased()))" : now.name).foregroundStyle(Ink.ink); Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.quiet)
                }.padding(.horizontal, 12).frame(minHeight: 56).contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18)).accessibilityLabel("Icon").accessibilityValue(now.name)
        }
        .sheet(isPresented: $open) { IconChoices(klass: $klass) }
    }
}

/// Every icon, and a color for the icon alone. Until you choose, the icon is guessed from the class's name and its color
/// comes from the class.
@available(iOS 26.0, *)
private struct IconChoices: View {
    @Binding var klass: ClassInfo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let now = ClassIcon.of(klass), own = !(klass.icon ?? "").isEmpty, tint = GlassTile.shades(klass, dark: scheme == .dark)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        GlassTile(klass: klass, size: 64)
                        VStack(alignment: .leading, spacing: 2) { Text(klass.name.isEmpty ? "This class" : klass.name).font(.headline).foregroundStyle(Ink.ink).lineLimit(1); Text(own ? now.name : "Picked from the class's name").font(.subheadline).foregroundStyle(Ink.quiet) }
                        Spacer(minLength: 0)
                        if own { Button("Automatic") { klass.icon = "" }.buttonStyle(.glass).foregroundStyle(Ink.accent) }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text("Icon color").font(.headline).foregroundStyle(Ink.ink); Spacer(); if !(klass.icon_color ?? "").isEmpty { Button("Match Class") { klass.icon_color = "" }.buttonStyle(.glass).foregroundStyle(Ink.accent) } }.frame(minHeight: 36)
                        FlowRow(spacing: 8, lineSpacing: 8) {
                            ForEach(classColorChoices, id: \.self) { c in
                                let on = (klass.icon_color ?? "").uppercased() == c.uppercased()
                                Button { klass.icon_color = c } label: { Circle().fill(Color(hex: c)).frame(width: 34, height: 34).padding(4).overlay { Circle().strokeBorder(on ? Ink.accent : .clear, lineWidth: 2.5) } }.buttonStyle(.plain).accessibilityLabel("Icon color \(c)").accessibilityAddTraits(on ? .isSelected : [])
                            }
                            ColorPicker(selection: Binding(get: { Color(hex: (klass.icon_color ?? "").isEmpty ? klass.color : klass.icon_color) }, set: { if let h = $0.hexString { klass.icon_color = h } }), supportsOpacity: false) { EmptyView() }
                                .labelsHidden().frame(width: 42, height: 42).accessibilityLabel("Another icon color")
                        }
                    }
                    ForEach(ClassIcon.groups, id: \.name) { g in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(g.name).font(.headline).foregroundStyle(Ink.ink)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 8)], spacing: 8) {
                                ForEach(g.icons) { i in
                                    let on = i == now
                                    Button { klass.icon = i.id } label: {
                                        Image(systemName: i.symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? Color(tint.mark, tint.mark) : Ink.ink).frame(maxWidth: .infinity, minHeight: 50).background(on ? Color(tint.back, tint.back) : Ink.ink.opacity(0.05), in: .rect(cornerRadius: 14)).contentShape(.rect)
                                    }.buttonStyle(.plain).accessibilityLabel(i.name).accessibilityAddTraits(on ? .isSelected : [])
                                }
                            }
                        }
                    }
                }.padding(18)
            }
            .navigationTitle("Class icon").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }.tint(Ink.accent)
    }
}
