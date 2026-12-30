import SwiftUI

/// The lecture whose page is open, so its player can sit in the strip over the tab bar.
@MainActor
final class LecturePlaying: ObservableObject {
    static let shared = LecturePlaying()
    @Published private(set) var player: LecturePlayerModel?
    @Published private(set) var marks: [Double] = []
    private(set) var photos: [Double] = [], breaks: [Double] = []
    private(set) var mark: (Double) -> Void = { _ in }
    func show(_ p: LecturePlayerModel, _ r: FullRecording, mark: @escaping (Double) -> Void) {
        guard p.anyPlayable else { clear(p); return }
        player = p; marks = r.marks; photos = r.livePhotos.map(\.at_sec); breaks = Array(r.offsets.dropFirst()); self.mark = mark
    }
    /// Going from one lecture straight to another, the old page leaves after the new one arrives.
    func clear(_ p: LecturePlayerModel) { if player === p { player = nil; mark = { _ in } } }
}

@available(iOS 26.0, *)
struct PlayerStrip: View {
    @ObservedObject var player: LecturePlayerModel
    @ObservedObject var lecture: LecturePlaying
    @Environment(\.tabViewBottomAccessoryPlacement) private var place
    var body: some View {
        HStack(spacing: 2) {
            button(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pause" : "Play", big: true) { player.toggle() }
            button("gobackward.15", "Back 15 seconds") { player.skip(-15) }
            Text(timestamp(player.time)).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.ink).lineLimit(1).fixedSize().frame(minWidth: 38)
            if place != .inline { Scrubber(time: player.time, total: player.total, marks: lecture.marks, photos: lecture.photos, breaks: lecture.breaks) { player.seek($0, play: player.playing) }.accessibilityValue("\(timestamp(player.time)) of \(timestamp(player.total))") } else { Spacer(minLength: 0) }
            button("goforward.15", "Forward 15 seconds") { player.skip(15) }
            Menu {
                Button("Mark This Moment", systemImage: "star") { lecture.mark(player.time.rounded()) }
                Section("Speed") { ForEach(LecturePlayerModel.rates, id: \.self) { r in Button { while player.rate != r { player.cycleRate() } } label: { if player.rate == r { Label(speed(r), systemImage: "checkmark") } else { Text(speed(r)) } } } }
            } label: { Text(speed(player.rate)).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Ink.accent).frame(minWidth: 36, minHeight: 44).contentShape(.rect) }
                .accessibilityLabel("Speed \(speed(player.rate)), and marking")
        }
        .padding(.horizontal, 8).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    private func speed(_ r: Float) -> String { String(format: "%gx", r) }
    private func button(_ symbol: String, _ name: String, big: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(big ? .title3.weight(.bold) : .subheadline.weight(.semibold)).foregroundStyle(big ? Ink.accent : Ink.ink).frame(width: big ? 42 : 34, height: 44).contentShape(.rect).contentTransition(.symbolEffect(.replace)) }.buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// While it records: the class, a big timer, the sound, the moments you marked, and three buttons.
@available(iOS 26.0, *)
struct GlassRecording: View {
    var close: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: Recorder
    @State private var stopping = false
    var body: some View {
        let t = recorder.target, klass = model.classes.first { $0.name == t?.className }, tint = Ink.tint(klass?.color), on = recorder.state == .recording
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "chevron.down").fontWeight(.semibold).frame(width: 26, height: 30) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Back to the app. It keeps recording")
                Spacer()
                Button { model.darkRoom = true } label: { Label("Dark screen", systemImage: "moon.fill").font(.subheadline.weight(.medium)).frame(height: 30).padding(.horizontal, 4) }.buttonStyle(.glass)
            }.foregroundStyle(Ink.ink)
            Spacer(minLength: 12)
            if let klass { GlassTile(klass: klass, size: 58) }
            Text(t?.className ?? "").font(.title2.weight(.bold)).foregroundStyle(Ink.ink).multilineTextAlignment(.center).padding(.top, 14)
            Text(t?.title ?? "").foregroundStyle(Ink.quiet).multilineTextAlignment(.center).lineLimit(2).padding(.top, 2)
            Text(Clock.format(recorder.elapsed)).font(.system(size: 78, weight: .bold).monospacedDigit()).tracking(-2).foregroundStyle(on ? Ink.ink : Ink.quiet).lineLimit(1).minimumScaleFactor(0.5).padding(.top, 26).contentTransition(.numericText())
            LevelBars(levels: recorder.levels, color: on ? tint : Ink.quiet, spacing: 4).frame(height: 56).padding(.top, 10).accessibilityHidden(true)
            Text(on ? "Recording" : recorder.state == .interrupted ? "Paused by another app" : "Paused. Nothing is recorded until you go on.").font(.subheadline.weight(.medium)).foregroundStyle(on ? Ink.late : Ink.quiet).padding(.top, 12)
            if let n = recorder.notice { Text(n).font(.subheadline).foregroundStyle(Ink.late).multilineTextAlignment(.center).padding(.top, 8) }
            if !recorder.marks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Marked moments").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.quiet)
                    ForEach(Array(recorder.marks.suffix(3).enumerated()), id: \.offset) { _, m in HStack { Image(systemName: "star.fill").font(.footnote).foregroundStyle(Ink.accent); Text(timestamp(m)).monospacedDigit().foregroundStyle(Ink.ink) } }
                    if recorder.marks.count > 3 { Text("and \(recorder.marks.count - 3) earlier").font(.subheadline).foregroundStyle(Ink.quiet) }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 20)).padding(.top, 22)
            }
            Spacer(minLength: 12)
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 14) {
                    Button { on ? recorder.pause() : recorder.resume() } label: { Image(systemName: on ? "pause.fill" : "play.fill").font(.title2).frame(width: 50, height: 56).contentTransition(.symbolEffect(.replace)) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel(on ? "Pause" : "Go on recording")
                    Button { recorder.mark() } label: { Label("Mark this", systemImage: "star.fill").font(.headline).frame(maxWidth: .infinity).frame(height: 56) }.buttonStyle(.glassProminent).foregroundStyle(Ink.onAccent).tint(Ink.accent)
                    Button { stopping = true } label: { Image(systemName: "stop.fill").font(.title2).foregroundStyle(Ink.late).frame(width: 50, height: 56) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Stop and save")
                }
            }.foregroundStyle(Ink.ink)
            Text("Keeps recording with the screen off").font(.footnote).foregroundStyle(Ink.quiet).padding(.top, 16)
        }
        .frame(maxWidth: 560).padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: .infinity).background { GlassBack(klass: klass) }
        .sensoryFeedback(.impact, trigger: recorder.marks.count)
        .confirmationDialog("Stop recording?", isPresented: $stopping, titleVisibility: .visible) {
            Button("Stop and Save") { recorder.stop() }; Button("Keep Recording", role: .cancel) {}
        } message: { Text("It uploads to CourseLoad when you have a connection. You can add whiteboard photos after class.") }
    }
}
