import Foundation
import LocalAuthentication
#if canImport(JournalKit)
import JournalKit
#endif

/// Manages Face ID / Touch ID / device passcode & custom Journal PIN locking,
/// away-timeout relocking, PIN throttling, and app-switcher privacy blur.
@MainActor
public final class AppLockManager: ObservableObject {
    @Published public var isLocked: Bool = false
    @Published public var isPrivacyBlurVisible: Bool = false
    @Published public var pinError: String? = nil
    @Published public var lockoutRemainingSeconds: Int = 0

    private var backgroundedAt: Date?
    private var failedAttempts: Int = 0
    private var lockoutUntil: Date?
    private var lockoutTimer: Timer?
    private var suppressNextLock: Bool = false

    public func configureOnLaunch(settings: AppSettings) {
        if settings.lockMode != .off {
            isLocked = true
        }
    }

    /// Suppresses immediate relocking when opening a system sheet (camera, photo picker, share sheet).
    public func expectExternalScreen() {
        suppressNextLock = true
    }

    public func handleScenePhaseChange(isActive: Bool, isBackground: Bool, settings: AppSettings) {
        if isActive {
            isPrivacyBlurVisible = false
            if suppressNextLock {
                suppressNextLock = false
                backgroundedAt = nil
                return
            }
            if settings.lockMode != .off, let bg = backgroundedAt {
                let away = Date().timeIntervalSince(bg)
                if away >= Double(settings.lockTimeout.seconds) {
                    isLocked = true
                }
            }
            backgroundedAt = nil
        } else {
            if settings.secureScreen || settings.lockMode != .off {
                isPrivacyBlurVisible = true
            }
            if isBackground && backgroundedAt == nil {
                backgroundedAt = Date()
            }
        }
    }

    public var hasPinConfigured: Bool {
        !KeychainStore.get(.appPinHash).isEmpty
    }

    public func setPin(_ pin: String) {
        let hashed = PinHasher.hash(pin)
        KeychainStore.set(hashed, for: .appPinHash)
    }

    public func clearPin() {
        KeychainStore.delete(.appPinHash)
    }

    public func verifyPin(_ pin: String) -> Bool {
        if let until = lockoutUntil, until > Date() {
            updateLockoutCountdown()
            return false
        }
        let stored = KeychainStore.get(.appPinHash)
        if PinHasher.verify(pin, stored: stored) {
            failedAttempts = 0
            pinError = nil
            lockoutUntil = nil
            lockoutRemainingSeconds = 0
            isLocked = false
            return true
        } else {
            failedAttempts += 1
            if failedAttempts >= 5 {
                let wait = min(300, 15 * (1 << min(failedAttempts - 5, 4)))
                lockoutUntil = Date().addingTimeInterval(Double(wait))
                startLockoutTimer()
                pinError = "Too many attempts. Try again in \(wait)s."
            } else {
                pinError = "Incorrect PIN (\(5 - failedAttempts) tries left)"
            }
            return false
        }
    }

    public func authenticateWithBiometrics(allowDevicePasscode: Bool) async -> Bool {
        let context = LAContext()
        var error: NSError?
        let policy: LAPolicy = allowDevicePasscode ? .deviceOwnerAuthentication : .deviceOwnerAuthenticationWithBiometrics
        guard context.canEvaluatePolicy(policy, error: &error) else {
            pinError = error?.localizedDescription ?? "Biometrics unavailable"
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(policy, localizedReason: "Unlock your Journal")
            if ok {
                isLocked = false
                pinError = nil
            }
            return ok
        } catch {
            pinError = error.localizedDescription
            return false
        }
    }

    public var canUseBiometrics: Bool {
        let ctx = LAContext()
        var err: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
    }

    public var biometricLabel: String {
        let ctx = LAContext()
        var err: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Biometrics"
        }
    }

    private func startLockoutTimer() {
        lockoutTimer?.invalidate()
        updateLockoutCountdown()
        lockoutTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateLockoutCountdown()
            }
        }
    }

    private func updateLockoutCountdown() {
        guard let until = lockoutUntil else {
            lockoutRemainingSeconds = 0
            lockoutTimer?.invalidate()
            return
        }
        let rem = Int(ceil(until.timeIntervalSinceNow))
        if rem <= 0 {
            lockoutRemainingSeconds = 0
            lockoutUntil = nil
            pinError = nil
            lockoutTimer?.invalidate()
        } else {
            lockoutRemainingSeconds = rem
            pinError = "Too many attempts. Try again in \(rem)s."
        }
    }
}
