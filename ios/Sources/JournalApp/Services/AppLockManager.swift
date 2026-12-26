import Foundation
import LocalAuthentication
import SwiftUI
import UIKit
#if canImport(JournalKit)
import JournalKit
#endif

/// Keeps the journal closed until its owner opens it, and out of sight in the app switcher.
/// The lock has a window of its own above everything else, so that it also covers the editor, sheets and questions.
@MainActor
public final class AppLockManager: ObservableObject {
    public enum Way { case open, device, pin }

    @Published public private(set) var isLocked = false
    /// The app is not in front, and what it shows is not for everyone.
    @Published public private(set) var isCovered = false
    @Published public private(set) var message: String?
    /// How long no PIN is accepted after too many wrong ones.
    @Published public private(set) var waitSeconds = 0
    @Published public private(set) var isChecking = false

    /// What the window shows.
    public var cover: (() -> AnyView)?
    private let settings: () -> AppSettings
    private let window = LockWindow()
    private var leftAt: ContinuousClock.Instant?
    /// Face ID starts by itself once. If the user stops it, they start it again.
    private var hasAsked = false
    private var countDown: Task<Void, Never>?

    public init(settings: @escaping () -> AppSettings) {
        self.settings = settings
        isLocked = settings().lockMode != .off
        startCountDown()
    }

    // MARK: - Coming and going

    public func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isCovered = false
            // This clock goes on while the phone sleeps, and can't be set.
            if let leftAt, settings().lockMode != .off, ContinuousClock.now - leftAt >= .seconds(settings().lockTimeout.seconds) { lock() }
            leftAt = nil
            updateWindow()
            askByItself()
        case .inactive:
            isCovered = settings().secureScreen || settings().lockMode != .off
            updateWindow()
        case .background:
            isCovered = settings().secureScreen || settings().lockMode != .off
            if leftAt == nil { leftAt = ContinuousClock.now }
            hasAsked = false
            if settings().lockMode != .off, settings().lockTimeout == .immediately { lock() }
            updateWindow()
        @unknown default:
            break
        }
    }

    private func lock() {
        guard !isLocked else { return }
        isLocked = true
        message = nil
    }

    private func unlock() {
        isLocked = false
        message = nil
        updateWindow()
    }

    private func updateWindow() {
        guard let cover, isLocked || isCovered else { return window.hide() }
        window.show(theme: settings().theme, takesKeys: isLocked, content: cover)
    }

    // MARK: - Ways in

    public var hasPin: Bool { !KeychainStore.get(.appPinHash).isEmpty }

    /// How the journal opens. A PIN doesn't come along to a new phone, so the lock of the phone takes its place there.
    /// A phone without any lock of its own can't check anybody.
    public var way: Way {
        switch settings().lockMode {
        case .off: return .open
        case .pin where hasPin: return .pin
        case .pin, .device: return Self.phoneHasLock ? .device : .open
        }
    }

    public static var phoneHasLock: Bool {
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return true }
        return error?.code != LAError.passcodeNotSet.rawValue
    }

    public var canUseBiometrics: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) }

    public var biometricLabel: String { Self.biometrics.label }
    public var biometricIcon: String { Self.biometrics.icon }

    private static var biometrics: (label: String, icon: String) {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return ("Face ID", "faceid")
        case .touchID: return ("Touch ID", "touchid")
        default: return ("biometrics", "lock.open")
        }
    }

    private func askByItself() {
        guard isLocked, !hasAsked else { return }
        hasAsked = true
        switch way {
        case .open: unlock()
        case .device: unlockWithDevice()
        case .pin: if settings().lockBiometric, canUseBiometrics { unlockWithDevice(biometricsOnly: true) }
        }
    }

    public func unlockWithDevice(biometricsOnly: Bool = false) {
        Task { if await authenticate("Open your journal", biometricsOnly: biometricsOnly) { unlock() } }
    }

    public func unlock(pin: String) {
        Task { if await check(pin: pin) { unlock() } }
    }

    /// Face ID, Touch ID or the passcode of the phone.
    public func authenticate(_ reason: String, biometricsOnly: Bool = false) async -> Bool {
        guard !isChecking else { return false }
        isChecking = true
        defer { isChecking = false }
        message = nil
        let context = LAContext()
        if biometricsOnly { context.localizedFallbackTitle = "" }
        do {
            return try await context.evaluatePolicy(
                biometricsOnly ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication, localizedReason: reason
            )
        } catch let error as LAError where Self.stopped.contains(error.code) {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Nothing went wrong then, so nothing is said.
    private static let stopped: [LAError.Code] = [.userCancel, .appCancel, .systemCancel, .userFallback, .notInteractive]

    // MARK: - PIN

    public func setPin(_ pin: String) async -> Bool {
        let hash = await Task.detached(priority: .userInitiated) { PinHasher.hash(pin) }.value
        guard KeychainStore.set(hash, for: .appPinHash) else { return false }
        attempts = 0
        return true
    }

    public func check(pin: String) async -> Bool {
        guard waitSeconds == 0, !isChecking else { return false }
        isChecking = true
        defer { isChecking = false }
        let stored = KeychainStore.get(.appPinHash)
        let fits = await Task.detached(priority: .userInitiated) { PinHasher.verify(pin, stored: stored) }.value
        if fits {
            attempts = 0
            message = nil
            return true
        }
        attempts += 1
        let left = Self.freeAttempts - attempts
        if left > 0 {
            message = left <= 2 ? "Wrong PIN. \(JournalFmt.count(left, "try")) left before a pause." : "Wrong PIN."
        } else {
            message = nil
            waitUntil = Date().addingTimeInterval(Self.pause(after: attempts))
            startCountDown()
        }
        return false
    }

    /// The wrong ones are counted across starts of the app, or closing it would be a way around the pause.
    private static let freeAttempts = 5
    private static let attemptsKey = "lock.wrongAttempts"
    private static let waitKey = "lock.waitUntil"

    private static func pause(after attempts: Int) -> TimeInterval { min(300, 15 * pow(2, Double(attempts - freeAttempts))) }

    private var attempts: Int {
        get { UserDefaults.standard.integer(forKey: Self.attemptsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.attemptsKey) }
    }

    private var waitUntil: Date {
        get { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: Self.waitKey)) }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: Self.waitKey) }
    }

    private func startCountDown() {
        countDown?.cancel()
        guard attempts >= Self.freeAttempts else { return }
        // No longer than the pause itself, if the clock was set back in the meantime.
        waitUntil = min(waitUntil, Date().addingTimeInterval(Self.pause(after: attempts)))
        countDown = Task { [weak self] in
            while !Task.isCancelled, let self {
                let left = max(0, Int(self.waitUntil.timeIntervalSinceNow.rounded(.up)))
                if self.waitSeconds != left { self.waitSeconds = left }
                if left == 0 { return }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
    }
}

/// Lies above the whole app, on every screen it is shown on.
@MainActor
private final class LockWindow {
    private var windows: [UIWindow] = []
    private weak var usual: UIWindow?

    func show(theme: ThemeMode, takesKeys: Bool, content: () -> AnyView) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes where !windows.contains(where: { $0.windowScene === scene }) {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: content())
            window.accessibilityViewIsModal = true
            windows.append(window)
        }
        for window in windows {
            window.overrideUserInterfaceStyle = theme == .system ? .unspecified : (theme == .dark ? .dark : .light)
            window.isHidden = false
            guard takesKeys, !window.isKeyWindow, let scene = window.windowScene else { continue }
            // The keyboard lies above every window.
            for other in scene.windows where other !== window {
                if other.isKeyWindow { usual = other }
                other.endEditing(true)
            }
            window.makeKey()
        }
    }

    func hide() {
        guard !windows.isEmpty else { return }
        windows.forEach { $0.isHidden = true }
        windows = []
        usual?.makeKey()
        usual = nil
    }
}
