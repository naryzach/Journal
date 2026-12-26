import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// What lies over the app while it is locked or not in front.
public struct LockCover: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager

    public init() {}

    public var body: some View {
        Group {
            if lockManager.isLocked { LockScreenView() } else { PrivacyCover() }
        }
        .journalTheme(appState.settings)
    }
}

/// Shown in the app switcher instead of the journal.
struct PrivacyCover: View {
    @Environment(\.journalPalette) private var palette

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(palette.primary)
                    .accessibilityHidden(true)
                Text("Journal")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.onSurface)
            }
        }
    }
}

struct LockScreenView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.journalPalette) private var palette

    @State private var pin = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(palette.primary)
                        .accessibilityHidden(true)

                    Text("Journal is locked")
                        .font(.system(.title2, design: .serif).weight(.bold))
                        .foregroundStyle(palette.onSurface)

                    if lockManager.way == .pin { pinEntry } else { deviceButton(biometricsOnly: false) }

                    if lockManager.waitSeconds > 0 {
                        notice("Too many wrong PINs. Try again in \(JournalFmt.count(lockManager.waitSeconds, "second")).")
                    } else if let message = lockManager.message {
                        notice(message)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .padding(.top, 90)
            }
        }
    }

    private var pinEntry: some View {
        VStack(spacing: 14) {
            SecureField("Enter PIN", text: $pin)
                .accessibilityLabel("PIN")
                .keyboardType(.numberPad)
                .focused($isTyping)
                .multilineTextAlignment(.center)
                .font(.title2.monospacedDigit())
                .padding(12)
                .background(palette.surfaceContainerHigh)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(lockManager.waitSeconds > 0)

            Button {
                lockManager.unlock(pin: pin)
                pin = ""
            } label: {
                Text("Unlock")
                    .font(.headline)
                    .foregroundStyle(palette.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(pin.isEmpty ? palette.outline : palette.primary)
                    .clipShape(Capsule())
            }
            .disabled(pin.isEmpty || lockManager.isChecking || lockManager.waitSeconds > 0)

            if appState.settings.lockBiometric, lockManager.canUseBiometrics { deviceButton(biometricsOnly: true) }
        }
        .frame(maxWidth: 240)
        .onAppear { isTyping = !(appState.settings.lockBiometric && lockManager.canUseBiometrics) }
    }

    @ViewBuilder private func deviceButton(biometricsOnly: Bool) -> some View {
        Button { lockManager.unlockWithDevice(biometricsOnly: biometricsOnly) } label: {
            if biometricsOnly {
                Label("Use \(lockManager.biometricLabel)", systemImage: lockManager.biometricIcon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primary)
                    .frame(minHeight: 44)
            } else {
                Label(
                    lockManager.canUseBiometrics ? "Unlock with \(lockManager.biometricLabel)" : "Unlock with your passcode",
                    systemImage: lockManager.biometricIcon
                )
                .font(.headline)
                .foregroundStyle(palette.onPrimary)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(palette.primary)
                .clipShape(Capsule())
            }
        }
        .disabled(lockManager.isChecking)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(palette.error)
            .multilineTextAlignment(.center)
    }
}
