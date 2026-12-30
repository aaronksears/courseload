import SwiftUI

/// Chooses a class's picture and, if you like, a color just for it. Until you do, the picture is guessed from the class's
/// name and its color comes from the class.
struct IconPick: View {
    @Binding var klass: ClassInfo
    @State private var open = false
    var body: some View {
        let own = !(klass.icon ?? "").isEmpty, now = ClassIcon.of(klass)
        Button { open = true } label: {
            HStack(spacing: 9) { ClassTile(klass: klass, size: 20); Text(own ? now.name : "Automatic (\(now.name.lowercased()))"); Spacer(minLength: 0); Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet) }.frame(maxWidth: .infinity)
        }
        .buttonStyle(ClearGlass(height: 32)).accessibilityLabel("Icon").accessibilityValue(now.name)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 11) {
                    ClassTile(klass: klass, size: 32); Text("Class icon").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink); Spacer()
                    Button("Automatic") { klass.icon = ""; open = false }.disabled(!own).help("Pick one from the class's name")
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text("Icon color").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 3)
                    HStack {
                        ColorDots(colors: ClassForm.colors, hex: Binding(get: { klass.icon_color ?? "" }, set: { klass.icon_color = $0 })); Spacer()
                        Button("Match Class") { klass.icon_color = "" }.disabled((klass.icon_color ?? "").isEmpty).help("Use a soft shade of the class's color")
                    }
                }
                ForEach(ClassIcon.groups, id: \.name) { g in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(g.name).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 3)
                        HStack(spacing: 4) { ForEach(g.icons) { i in Cell(icon: i, klass: klass, on: i == now) { klass.icon = i.id; open = false } } }
                    }
                }
            }
            .modifier(PopUp(width: 520))
        }
    }
    private struct Cell: View {
        var icon: ClassIcon, klass: ClassInfo, on: Bool, pick: () -> Void
        @State private var hover = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10)
            Button(action: pick) {
                Image(systemName: icon.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? ClassTile.mark(klass) : Ink.ink).frame(width: 36, height: 36)
                    .background(on ? ClassTile.back(klass) : Ink.ink.opacity(hover ? 0.14 : 0.05), in: shape).contentShape(.rect)
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help(icon.name).accessibilityLabel(icon.name).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
