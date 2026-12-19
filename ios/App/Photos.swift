import Photos
import SwiftUI
import UIKit

/// Sends lecture photos after class, one at a time, shrunk to about 2400 pixels on
/// the long side (sharp enough to read a whiteboard, around half a megabyte).
@MainActor
final class PhotoUploader: ObservableObject {
    static let shared = PhotoUploader()

    struct Item: Identifiable, Hashable {
        var id: String { recordingId + "|" + assetId }
        var recordingId: String
        var assetId: String
        var error: String?
    }

    @Published private(set) var queue: [Item] = []
    @Published private(set) var sent = 0
    private var running = false
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    var busy: Bool { running || !queue.isEmpty }

    func add(_ assetIds: [String], to recordingId: String) {
        for a in assetIds where !queue.contains(where: { $0.assetId == a && $0.recordingId == recordingId }) {
            queue.append(Item(recordingId: recordingId, assetId: a))
        }
        run()
    }

    func retry() {
        for i in queue.indices { queue[i].error = nil }
        run()
    }

    private func run() {
        guard !running else { return }
        running = true
        if bgTask == .invalid {
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "Upload photos") { [weak self] in
                guard let self else { return }
                UIApplication.shared.endBackgroundTask(self.bgTask)
                self.bgTask = .invalid
            }
        }
        Task {
            while let next = queue.first(where: { $0.error == nil }) {
                do {
                    try await send(next)
                    queue.removeAll { $0 == next }
                    sent += 1
                } catch {
                    if let i = queue.firstIndex(of: next) { queue[i].error = error.localizedDescription }
                }
            }
            running = false
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }
    }

    private func send(_ item: Item) async throws {
        guard let api = APIClient.shared else { throw APIError.notSignedIn }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.assetId], options: nil).firstObject else {
            throw APIError.http(404, "That photo is no longer in your library.")
        }
        let image = try await PhotoUploader.image(asset, maxSide: 2400)
        guard let jpeg = image.jpegData(compressionQuality: 0.78) else { throw APIError.http(400, "Couldn't read that photo.") }
        var query = ["source_id": asset.localIdentifier,
                     "width": String(Int(image.size.width * image.scale)),
                     "height": String(Int(image.size.height * image.scale))]
        if let taken = asset.creationDate { query["taken_at"] = ServerDate.iso(taken) }
        let r = try await api.send("POST", "/recordings/\(item.recordingId)/photos", query: query, body: jpeg, contentType: "image/jpeg")
        guard r.ok else { throw APIError.http(r.status, r.detail) }
    }

    static func image(_ asset: PHAsset, maxSide: CGFloat) async throws -> UIImage {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .exact
        opts.isNetworkAccessAllowed = true // photos kept only in iCloud
        let w = CGFloat(asset.pixelWidth), h = CGFloat(asset.pixelHeight)
        let scale = min(1, maxSide / max(w, h, 1))
        let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        return try await withCheckedThrowingContinuation { cont in
            var done = false
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: opts) { img, info in
                guard !done else { return }
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                done = true
                if let img { cont.resume(returning: img) } else {
                    cont.resume(throwing: APIError.http(400, "Couldn't load that photo from your library."))
                }
            }
        }
    }
}

/// After class: finds the photos you took during the lecture (by the time they
/// were taken) and adds the ones you pick, each pinned to its moment.
struct PhotoMatchView: View {
    let recordingId: String
    let title: String
    let className: String
    @EnvironmentObject var photos: PhotoUploader
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var detail: RecordingDetail?
    @State private var assets: [PHAsset] = []
    @State private var selected: Set<String> = []
    @State private var already: Set<String> = []
    @State private var access: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var error: String?
    @State private var loaded = false
    @State private var startCount = 0

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 4)]

    var body: some View {
        NavigationStack {
            Group {
                if access == .denied || access == .restricted {
                    VStack(spacing: Space.card) {
                        EmptyStateView(symbol: "photo.badge.exclamationmark", title: "Photos access is off",
                                       message: "CourseLoad looks for photos taken during class. Turn on access in Settings > Apps > CourseLoad > Photos.")
                        Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                            .buttonStyle(.ghost)
                    }
                    .padding(Space.sheetSide)
                    .frame(maxHeight: .infinity)
                } else if !loaded {
                    ProgressView("Looking for photos from class…").tint(Theme.accent).foregroundStyle(Theme.muted)
                        .frame(maxHeight: .infinity)
                } else if assets.isEmpty {
                    EmptyStateView(symbol: "camera", title: "No photos from this class", message: emptyText)
                        .padding(Space.sheetSide)
                        .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        Text("Photos taken during \(className.isEmpty ? "this recording" : className). Tap to choose. Each is pinned to the moment it was taken.")
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.sheetSide).padding(.vertical, Space.heading)
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(assets, id: \.localIdentifier) { a in
                                AssetCell(asset: a, at: timelineSeconds(a.creationDate),
                                          selected: selected.contains(a.localIdentifier),
                                          added: already.contains(a.localIdentifier))
                                    .onTapGesture {
                                        guard !already.contains(a.localIdentifier) else { return }
                                        if selected.contains(a.localIdentifier) { selected.remove(a.localIdentifier) } else { selected.insert(a.localIdentifier) }
                                    }
                            }
                        }
                        .padding(4)
                        if access == .limited {
                            Text("CourseLoad can only see the photos you've allowed. To pick more, change it in Settings > Apps > CourseLoad > Photos.")
                                .font(.footnote).foregroundStyle(Theme.muted).padding(Space.sheetSide)
                        }
                    }
                }
            }
            .paperBackground()
            .navigationTitle("Add photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Add" : "Add \(selected.count)") {
                        let ordered = assets.map(\.localIdentifier).filter { selected.contains($0) }
                        photos.add(ordered, to: recordingId)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger).padding() }
            }
        }
        .presentationBackground(Theme.paper)
        .tint(Theme.accent)
        .task { await load() }
    }

    private var emptyText: String {
        "Photos you take with the Camera between the start and end of the recording show up here. " +
        (access == .limited ? "CourseLoad can only see the photos you've allowed it to." : "")
    }

    private func load() async {
        if access == .notDetermined {
            access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard access == .authorized || access == .limited else { loaded = true; return }
        do {
            let d = try await APIClient.shared?.get("/recordings/\(recordingId)", as: RecordingDetail.self)
            detail = d
            already = Set((d?.photos ?? []).compactMap { $0.source_id }.filter { !$0.isEmpty })
        } catch {
            self.error = error.localizedDescription
        }
        let (from, to) = window()
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", from as NSDate, to as NSDate)
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: .image, options: opts)
        var list: [PHAsset] = []
        result.enumerateObjects { a, _, _ in list.append(a) }
        assets = list.filter { !$0.mediaSubtypes.contains(.photoScreenshot) }
        selected = Set(assets.map(\.localIdentifier)).subtracting(already)
        loaded = true
    }

    /// From 10 minutes before the recording starts to 15 minutes after it ends.
    private func window() -> (Date, Date) {
        let parts = (detail?.parts ?? []).compactMap { p -> (Date, Date)? in
            guard let s = ServerDate.utc(p.started_at) else { return nil }
            return (s, s.addingTimeInterval(max(p.duration_sec, 60)))
        }
        if let first = parts.map(\.0).min(), let last = parts.map(\.1).max() {
            return (first.addingTimeInterval(-600), last.addingTimeInterval(900))
        }
        let day = detail.flatMap { ServerDate.day($0.date) } ?? Calendar.current.startOfDay(for: Date())
        return (day, day.addingTimeInterval(86_400))
    }

    /// Same placement as the server: inside a part, its offset plus the time since it began.
    private func timelineSeconds(_ date: Date?) -> Double? {
        guard let date, let parts = detail?.parts else { return nil }
        var offset = 0.0, best = 0.0
        for p in parts {
            if let s = ServerDate.utc(p.started_at) {
                let into = date.timeIntervalSince(s)
                if into >= 0 && into <= p.duration_sec { return offset + into }
                if into > p.duration_sec { best = offset + p.duration_sec }
            }
            offset += p.duration_sec
        }
        return best
    }
}

private struct AssetCell: View {
    let asset: PHAsset
    let at: Double?
    let selected: Bool
    let added: Bool
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.gray.opacity(0.15)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(minWidth: 100, minHeight: 100)
        .aspectRatio(1, contentMode: .fill)
        .clipped()
        .overlay(alignment: .bottomLeading) {
            if let at {
                Text(Clock.format(at)).font(.caption2.monospacedDigit()).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: Capsule()).foregroundStyle(.white).padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if added {
                Text("Added").font(.caption2.bold()).padding(4).background(.black.opacity(0.55), in: Capsule())
                    .foregroundStyle(.white).padding(4)
            } else {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(selected ? Theme.accent : .white)
                    .background(Circle().fill(selected ? .white : .black.opacity(0.2)))
                    .padding(5)
            }
        }
        .opacity(added ? 0.55 : 1)
        .task {
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .opportunistic
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 300, height: 300),
                                                  contentMode: .aspectFill, options: opts) { img, _ in
                if let img { image = img }
            }
        }
    }
}
