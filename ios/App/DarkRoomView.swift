import SwiftUI
import UIKit

/// A nearly black screen for recording in class: dim timer, small meter, a big
/// Mark button, and the screen turned all the way down. Lock the phone anytime.
struct DarkRoomView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder
    @State private var savedBrightness: CGFloat = 0.5
    @State private var flash = false

    private let dim = Color(red: 0.55, green: 0.18, blue: 0.14) // deep red keeps night vision and draws no eyes

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Text(Clock.format(recorder.elapsed))
                    .font(.system(size: 54, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(dim.opacity(recorder.state == .recording ? 0.9 : 0.5))
                LevelBars(levels: Array(recorder.levels.suffix(16)), color: dim, spacing: 4)
                    .frame(width: 140, height: 18)
                    .opacity(0.7)
                if recorder.state != .recording {
                    Text(recorder.state == .paused ? "Paused" : "Paused by another app")
                        .font(.footnote).foregroundStyle(dim)
                }
                Spacer()
                Button {
                    recorder.mark()
                    flash = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { flash = false }
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "star.fill").font(.system(size: 34))
                        Text(recorder.marks.isEmpty ? "Mark important" : "Marked \(recorder.marks.count)")
                            .font(.footnote)
                    }
                    .foregroundStyle(dim.opacity(flash ? 1 : 0.75))
                    .frame(width: 200, height: 140)
                    .background(dim.opacity(flash ? 0.25 : 0.08), in: RoundedRectangle(cornerRadius: 28))
                }
                HStack(spacing: 40) {
                    Button {
                        recorder.state == .recording ? recorder.pause() : recorder.resume()
                    } label: {
                        Image(systemName: recorder.state == .recording ? "pause" : "play").font(.title3)
                    }
                    HoldToExit(color: dim) { model.darkRoom = false }
                }
                .foregroundStyle(dim.opacity(0.7))
                .padding(.bottom, 24)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            savedBrightness = UIScreen.main.brightness
            UIScreen.main.brightness = 0
        }
        .onDisappear { UIScreen.main.brightness = savedBrightness }
        .onChange(of: recorder.isActive) { _, active in if !active { model.darkRoom = false } }
    }
}

/// Press and hold to leave, so a brush of the hand in class doesn't.
private struct HoldToExit: View {
    var color: Color
    var action: () -> Void
    @State private var holding = false

    var body: some View {
        Text(holding ? "Keep holding" : "Hold to exit")
            .font(.footnote)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(color.opacity(holding ? 0.25 : 0.08), in: Capsule())
            .onLongPressGesture(minimumDuration: 0.8, pressing: { holding = $0 }, perform: action)
    }
}
