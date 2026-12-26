import SwiftUI
import UIKit
import AVFoundation
import CoreLocation
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - Photos

/// A photo that fills its frame, read from its file when it is needed.
public struct PhotoThumbnailView: View {
    @Environment(\.journalPalette) private var palette
    let url: URL
    var size: CGSize?
    var cornerRadius: CGFloat = 12
    var label = "Photo"

    @State private var image: UIImage? = nil
    @State private var isMissing = false

    /// Three pixels for each point, on the longer side of a photo that is cropped.
    private var maxPixels: Int { size.map { Int(max($0.width, $0.height) * 4.5) } ?? 1500 }

    public var body: some View {
        Color.clear
            .overlay {
                if let image = image ?? PhotoLoader.cached(url, maxPixels: maxPixels) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        palette.surfaceContainerHigh
                        if isMissing {
                            Image(systemName: "photo")
                                .foregroundStyle(palette.outline)
                        }
                    }
                }
            }
            .frame(width: size?.width, height: size?.height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(isMissing ? "\(label), missing" : label)
            .accessibilityAddTraits(.isImage)
            .task(id: url) {
                image = await PhotoLoader.load(url, maxPixels: maxPixels)
                isMissing = image == nil
            }
    }
}

/// The photo that was tapped.
struct OpenPhoto: Identifiable {
    let index: Int
    var id: Int { index }
}

public struct PhotoViewerSheet: View {
    let urls: [URL]
    @State private var currentIndex: Int
    @Environment(\.dismiss) private var dismiss

    public init(urls: [URL], initialIndex: Int = 0) {
        self.urls = urls
        self._currentIndex = State(initialValue: initialIndex)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            PhotoPages(urls: urls, index: $currentIndex)
                .ignoresSafeArea()

            HStack {
                if urls.count > 1 {
                    Text("\(currentIndex + 1) / \(urls.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.55))
                        .clipShape(Capsule())
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.55))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Close")
            }
            .padding()
        }
    }
}

/// The photos next to each other. SwiftUI's own pages stopped halfway between two photos on phones with a notch.
private struct PhotoPages: UIViewControllerRepresentable {
    let urls: [URL]
    @Binding var index: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
        pages.view.backgroundColor = .black
        pages.dataSource = context.coordinator
        pages.delegate = context.coordinator
        if urls.indices.contains(index) {
            pages.setViewControllers([context.coordinator.page(index)], direction: .forward, animated: false)
        }
        return pages
    }

    func updateUIViewController(_ pages: UIPageViewController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PhotoPages

        init(_ parent: PhotoPages) { self.parent = parent }

        func page(_ index: Int) -> UIViewController {
            let photo = ZoomablePhoto(url: parent.urls[index], label: "Photo \(index + 1) of \(parent.urls.count)").ignoresSafeArea()
            let page = UIHostingController(rootView: photo)
            page.view.backgroundColor = .clear
            page.view.tag = index
            return page
        }

        private func neighbor(_ page: UIViewController, _ step: Int) -> UIViewController? {
            let index = page.view.tag + step
            return parent.urls.indices.contains(index) ? self.page(index) : nil
        }

        func pageViewController(_ pages: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? {
            neighbor(page, -1)
        }

        func pageViewController(_ pages: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? {
            neighbor(page, 1)
        }

        func pageViewController(_ pages: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let shown = pages.viewControllers?.first else { return }
            parent.index = shown.view.tag
        }
    }
}

private struct ZoomablePhoto: View {
    let url: URL
    let label: String
    @State private var image: UIImage? = nil
    @State private var isMissing = false

    var body: some View {
        Group {
            if let image {
                ZoomScroll(image: image)
            } else if isMissing {
                Label("This photo is missing", systemImage: "photo")
                    .foregroundStyle(.gray)
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMissing ? "This photo is missing" : label)
        .accessibilityAddTraits(.isImage)
        .task {
            image = await PhotoLoader.load(url, maxPixels: 2400)
            isMissing = image == nil
        }
    }
}

/// Pinching, double tapping and moving around, as in the photo app.
private struct ZoomScroll: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomView { ZoomView(image: image) }
    func updateUIView(_ view: ZoomView, context: Context) {}

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        private let picture: UIImageView
        private var laidOutFor = CGSize.zero

        init(image: UIImage) {
            picture = UIImageView(image: image)
            super.init(frame: .zero)
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            delegate = self
            maximumZoomScale = 5
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice(_:)))
            twice.numberOfTapsRequired = 2
            addGestureRecognizer(twice)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard laidOutFor != bounds.size else { return }
            // Also after the phone was turned.
            laidOutFor = bounds.size
            zoomScale = 1
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
            guard zoomScale <= 1.1 else { return setZoomScale(1, animated: true) }
            let spot = tap.location(in: picture)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

// MARK: - Camera

public struct CameraImagePicker: UIViewControllerRepresentable {
    let onPicked: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    public static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(_ parent: CameraImagePicker) { self.parent = parent }

        public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let photo = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95) { parent.onPicked(photo) }
            parent.dismiss()
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Voice notes

@MainActor
public final class VoiceRecorderController: NSObject, ObservableObject {
    public enum State { case idle, recording, stopped }

    @Published public private(set) var state = State.idle
    @Published public private(set) var elapsedMs: Int64 = 0
    @Published public private(set) var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var ticker: Task<Void, Never>?
    private var interruption: NSObjectProtocol?

    public func start() {
        cancel()
        errorMessage = nil
        // iOS asks the user the first time.
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            Task { @MainActor in
                if granted { self.begin() } else { self.errorMessage = "Journal may not use the microphone. You can change that in the Settings of your iPhone." }
            }
        }
    }

    private func begin() {
        guard state == .idle else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            let recorder = try AVAudioRecorder(url: file, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            guard recorder.record() else {
                recorder.deleteRecording()
                errorMessage = "The recording could not be started. Is another app using the microphone?"
                return
            }
            self.recorder = recorder
            elapsedMs = 0
            state = .recording
        } catch {
            errorMessage = "The recording could not be started. \(error.localizedDescription)"
            return
        }
        // A call, for example. What was said until then is kept.
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled, let self, self.state == .recording {
                if let recorder = self.recorder, recorder.isRecording { self.elapsedMs = Int64(recorder.currentTime * 1000) }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    public func stop() {
        guard state == .recording, let recorder else { return }
        if recorder.isRecording { elapsedMs = max(elapsedMs, Int64(recorder.currentTime * 1000)) }
        recorder.stop()
        state = .stopped
        end()
    }

    /// The finished recording. The caller takes the file.
    public func take() -> (file: URL, durationMs: Int64)? {
        stop()
        guard state == .stopped, let recorder else { return nil }
        let size = (try? FileManager.default.attributesOfItem(atPath: recorder.url.path))?[.size] as? NSNumber
        let result = (file: recorder.url, durationMs: elapsedMs)
        self.recorder = nil
        state = .idle
        elapsedMs = 0
        guard (size?.intValue ?? 0) > 0 else { return nil }
        return result
    }

    public func cancel() {
        stop()
        recorder?.deleteRecording()
        recorder = nil
        state = .idle
        elapsedMs = 0
    }

    private func end() {
        ticker?.cancel()
        ticker = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        // Music of another app may go on.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

public struct AudioRowView: View {
    @Environment(\.journalPalette) private var palette
    let url: URL
    let durationMs: Int64
    var onRemove: (() -> Void)? = nil

    @StateObject private var player = AudioPlaybackController()

    public var body: some View {
        HStack(spacing: 12) {
            Button {
                player.toggle(url: url)
            } label: {
                ZStack {
                    Circle()
                        .fill(palette.primary)
                        .frame(width: 36, height: 36)
                    Image(systemName: player.isPlaying ? "stop.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.onPrimary)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Stop the voice note" : "Play the voice note")

            VStack(alignment: .leading, spacing: 4) {
                Text(player.problem ?? "Voice note")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(player.problem == nil ? palette.onSurface : palette.error)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.surfaceContainerHighest)
                        Capsule()
                            .fill(palette.primary)
                            .frame(width: geo.size.width * player.progress)
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }

            Text(JournalFmt.duration(ms: player.isPlaying ? player.currentMs : durationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.onSurfaceVariant)

            if let onRemove = onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.onSurfaceVariant)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove the voice note")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDisappear { player.stop() }
    }
}

@MainActor
private final class AudioPlaybackController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isPlaying = false
    @Published var progress: CGFloat = 0
    @Published var currentMs: Int64 = 0
    @Published var problem: String?

    private var player: AVAudioPlayer?
    private var ticker: Task<Void, Never>?
    /// Only one voice note is heard at a time.
    private static weak var current: AudioPlaybackController?

    func toggle(url: URL) {
        if isPlaying { return stop() }
        Self.current?.stop()
        problem = nil
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            guard player.play() else { throw CocoaError(.fileReadUnknown) }
            self.player = player
        } catch {
            problem = "This voice note can't be played"
            return
        }
        Self.current = self
        isPlaying = true
        ticker = Task { [weak self] in
            while !Task.isCancelled, let self, let player = self.player {
                // A call or another app may have ended it.
                guard player.isPlaying else { return self.stop() }
                self.currentMs = Int64(player.currentTime * 1000)
                self.progress = player.duration > 0 ? min(1, CGFloat(player.currentTime / player.duration)) : 0
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    func stop() {
        guard player != nil else { return }
        ticker?.cancel()
        ticker = nil
        player?.stop()
        player = nil
        isPlaying = false
        progress = 0
        currentMs = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}

// MARK: - Place and weather

public struct LocationWeatherResult: Sendable {
    public let placeName: String
    public let latitude: Double
    public let longitude: Double
    public let weather: String
}

@MainActor
public final class LocationWeatherFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation, Error>?

    private struct Problem: LocalizedError {
        let errorDescription: String?
    }

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func fetch(includeWeather: Bool) async throws -> LocationWeatherResult {
        let location = try await self.location()
        let (latitude, longitude) = (location.coordinate.latitude, location.coordinate.longitude)
        var place = String(format: "%.4f, %.4f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        if let found = try? await CLGeocoder().reverseGeocodeLocation(location).first {
            let parts = [found.locality ?? found.subAdministrativeArea, found.administrativeArea ?? found.country]
                .compactMap { $0 }.filter { !$0.isEmpty }
            // "Berlin, Berlin" says nothing more than "Berlin".
            if let first = parts.first { place = Set(parts).count == 1 ? first : parts.joined(separator: ", ") }
            else if let name = found.name, !name.isEmpty { place = name }
        }
        var weather = ""
        if includeWeather, let address = Weather.address(latitude: latitude, longitude: longitude) {
            let request = URLRequest(url: address, timeoutInterval: 10)
            if let (answer, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 {
                weather = Weather.parse(answer, fahrenheit: Weather.usesFahrenheit(country: Locale.current.region?.identifier ?? "")) ?? ""
            }
        }
        return LocationWeatherResult(placeName: place, latitude: latitude, longitude: longitude, weather: weather)
    }

    private func location() async throws -> CLLocation {
        guard waiting == nil else { throw Problem(errorDescription: "Your location is already being looked for.") }
        let status = manager.authorizationStatus
        guard status != .denied, status != .restricted else { throw Self.notAllowed }
        if let known = manager.location, -known.timestamp.timeIntervalSinceNow < 300, known.horizontalAccuracy < 1000 { return known }
        return try await withCheckedThrowingContinuation { answer in
            waiting = answer
            if status == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
        }
    }

    private static let notAllowed = Problem(errorDescription: "Journal may not use your location. You can change that in the Settings of your iPhone.")

    private func answer(_ result: Result<CLLocation, Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.waiting != nil else { return }
            switch self.manager.authorizationStatus {
            case .notDetermined: break
            case .denied, .restricted: self.answer(.failure(Self.notAllowed))
            default: self.manager.requestLocation()
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.answer(.success(last)) }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.answer(.failure(Problem(errorDescription: "Your location could not be found. Try again outside or near a window."))) }
    }
}
