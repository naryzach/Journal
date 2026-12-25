import SwiftUI
import UIKit
import AVFoundation
import CoreLocation
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - Photo Thumbnail & Pinch-Zoom Gallery Viewer

public struct PhotoThumbnailView: View {
    @Environment(\.journalPalette) private var palette
    let url: URL
    var size: CGSize? = nil
    var cornerRadius: CGFloat = 12

    public var body: some View {
        Group {
            if let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    palette.surfaceContainerHigh
                    Image(systemName: "photo")
                        .foregroundStyle(palette.outline)
                }
            }
        }
        .frame(width: size?.width, height: size?.height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

public struct PhotoViewerSheet: View {
    let urls: [URL]
    @State var currentIndex: Int
    @Environment(\.dismiss) private var dismiss

    public init(urls: [URL], initialIndex: Int = 0) {
        self.urls = urls
        self._currentIndex = State(initialValue: initialIndex)
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                    ZoomablePhoto(url: url)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: urls.count > 1 ? .automatic : .never))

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
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.55))
                        .clipShape(Circle())
                }
            }
            .padding()
        }
    }
}

private struct ZoomablePhoto: View {
    let url: URL
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        Group {
            if let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { val in
                                scale = max(1.0, min(5.0, lastScale * val))
                            }
                            .onEnded { _ in
                                lastScale = scale
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.25)) {
                            scale = scale > 1.2 ? 1.0 : 2.5
                            lastScale = scale
                        }
                    }
            } else {
                Image(systemName: "photo")
                    .font(.largeTitle)
                    .foregroundStyle(.gray)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Camera Picker

public struct CameraImagePicker: UIViewControllerRepresentable {
    let onPicked: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(_ parent: CameraImagePicker) { self.parent = parent }

        public func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage,
               let compressed = ImageCompressor.compress(img) {
                parent.onPicked(compressed)
            }
            parent.dismiss()
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

public enum ImageCompressor {
    /// Downscales and compresses photo to JPEG (~0.3–0.5 MB) keeping upright orientation.
    public static func compress(_ image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.8) -> Data? {
        let size = image.size
        let longest = max(size.width, size.height)
        let target: CGSize
        if longest > maxDimension && longest > 0 {
            let ratio = maxDimension / longest
            target = CGSize(width: size.width * ratio, height: size.height * ratio)
        } else {
            target = size
        }
        let renderer = UIGraphicsImageRenderer(size: target)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

// MARK: - Voice Note Recorder & Player Row

@MainActor
public final class VoiceRecorderController: NSObject, ObservableObject {
    @Published public var isRecording = false
    @Published public var elapsedMs: Int64 = 0
    @Published public var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var startDate: Date?
    private var tempURL: URL?

    public func startRecording() {
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self = self else { return }
                guard granted else {
                    self.errorMessage = "Allow microphone access in Settings to record voice notes."
                    return
                }
                do {
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try session.setActive(true)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ]
                    let rec = try AVAudioRecorder(url: url, settings: settings)
                    rec.record()
                    self.recorder = rec
                    self.tempURL = url
                    self.startDate = Date()
                    self.elapsedMs = 0
                    self.isRecording = true
                    self.timer?.invalidate()
                    self.timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                        Task { @MainActor in
                            guard let self = self, let start = self.startDate else { return }
                            self.elapsedMs = Int64(Date().timeIntervalSince(start) * 1000)
                        }
                    }
                } catch {
                    self.errorMessage = "Could not start recording: \(error.localizedDescription)"
                }
            }
        }
    }

    public func stopAndReturn() -> (data: Data, durationMs: Int64)? {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        let duration = elapsedMs
        elapsedMs = 0
        defer {
            if let u = tempURL { try? FileManager.default.removeItem(at: u) }
            tempURL = nil
        }
        guard let url = tempURL, let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return (data, duration)
    }

    public func cancel() {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        elapsedMs = 0
        if let u = tempURL { try? FileManager.default.removeItem(at: u) }
        tempURL = nil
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
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.onPrimary)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text("Voice note")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.onSurface)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.surfaceContainerHighest)
                        Capsule()
                            .fill(palette.primary)
                            .frame(width: geo.size.width * player.progress)
                    }
                }
                .frame(height: 4)
            }

            Text(JournalFmt.duration(ms: player.isPlaying ? player.currentMs : durationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.onSurfaceVariant)

            if let onRemove = onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(url: URL) {
        if isPlaying {
            stop()
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.play()
            player = p
            isPlaying = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let pl = self.player else { return }
                    self.currentMs = Int64(pl.currentTime * 1000)
                    self.progress = pl.duration > 0 ? CGFloat(pl.currentTime / pl.duration) : 0
                }
            }
        } catch {
            stop()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
        progress = 0
        currentMs = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stop()
        }
    }
}

// MARK: - Location + Optional Open-Meteo Weather Helper

public struct LocationWeatherResult: Sendable {
    public let placeName: String
    public let latitude: Double
    public let longitude: Double
    public let weather: String
}

@MainActor
public final class LocationWeatherFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func fetch(includeWeather: Bool) async throws -> LocationWeatherResult {
        let loc = try await requestLocation()
        var place = String(format: "%.3f, %.3f", loc.coordinate.latitude, loc.coordinate.longitude)
        if let placemark = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            let parts = [placemark.locality, placemark.administrativeArea].compactMap { $0 }.filter { !$0.isEmpty }
            if !parts.isEmpty { place = parts.joined(separator: ", ") }
            else if let name = placemark.name, !name.isEmpty { place = name }
        }
        var weatherStr = ""
        if includeWeather {
            weatherStr = (try? await fetchOpenMeteo(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)) ?? ""
        }
        return LocationWeatherResult(placeName: place, latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude, weather: weatherStr)
    }

    private func requestLocation() async throws -> CLLocation {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            throw NSError(domain: "Location", code: 1, userInfo: [NSLocalizedDescriptionKey: "Location access is turned off in Settings."])
        }
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            if status == .notDetermined {
                self.manager.requestWhenInUseAuthorization()
            } else {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let s = manager.authorizationStatus
            if s == .authorizedWhenInUse || s == .authorizedAlways {
                if self.continuation != nil {
                    manager.requestLocation()
                }
            } else if s == .denied || s == .restricted {
                self.continuation?.resume(throwing: NSError(domain: "Location", code: 1, userInfo: [NSLocalizedDescriptionKey: "Allow location to add where you are."]))
                self.continuation = nil
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            if let first = locations.first {
                self.continuation?.resume(returning: first)
                self.continuation = nil
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.continuation?.resume(throwing: error)
            self.continuation = nil
        }
    }

    private func fetchOpenMeteo(lat: Double, lon: Double) async throws -> String {
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&temperature_unit=fahrenheit"
        guard let url = URL(string: urlStr) else { return "" }
        let (data, _) = try await URLSession.shared.data(from: url)
        struct Resp: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
            }
            let current: Current
        }
        let decoded = try JSONDecoder().decode(Resp.self, from: data)
        let cond = Self.wmoDescription(decoded.current.weather_code)
        return "\(Int(decoded.current.temperature_2m.rounded()))°F · \(cond)"
    }

    private static func wmoDescription(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Foggy"
        case 51...57: return "Drizzle"
        case 61...67: return "Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 95...99: return "Thunderstorm"
        default: return "Fair"
        }
    }
}
