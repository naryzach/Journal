import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full-screen App Lock overlay supporting Face ID / Touch ID / device passcode and custom Journal PIN.
public struct LockScreenView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.journalPalette) private var palette

    @State private var enteredPin = ""

    public init() {}

    public var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer()

                Image(systemName: "lock.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(palette.primary)

                Text("Journal is locked")
                    .font(.system(size: 24, weight: .bold, design: .serif))
                    .foregroundStyle(palette.onSurface)

                if appState.settings.lockMode == .pin {
                    VStack(spacing: 14) {
                        SecureField("Enter PIN", text: $enteredPin)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.center)
                            .font(.title2.monospacedDigit())
                            .padding(12)
                            .frame(maxWidth: 220)
                            .background(palette.surfaceContainerHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .disabled(lockManager.lockoutRemainingSeconds > 0)

                        Button {
                            if lockManager.verifyPin(enteredPin) {
                                enteredPin = ""
                            } else {
                                enteredPin = ""
                            }
                        } label: {
                            Text("Unlock")
                                .font(.headline)
                                .foregroundStyle(palette.onPrimary)
                                .frame(width: 220, height: 46)
                                .background(palette.primary)
                                .clipShape(Capsule())
                        }
                        .disabled(enteredPin.isEmpty || lockManager.lockoutRemainingSeconds > 0)

                        if appState.settings.lockBiometric && lockManager.canUseBiometrics {
                            Button {
                                Task { _ = await lockManager.authenticateWithBiometrics(allowDevicePasscode: false) }
                            } label: {
                                Label("Use \(lockManager.biometricLabel)", systemImage: "faceid")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.primary)
                            }
                            .padding(.top, 4)
                        }
                    }
                } else {
                    Button {
                        Task { _ = await lockManager.authenticateWithBiometrics(allowDevicePasscode: true) }
                    } label: {
                        Label("Unlock with \(lockManager.biometricLabel) / Passcode", systemImage: "faceid")
                            .font(.headline)
                            .foregroundStyle(palette.onPrimary)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(palette.primary)
                            .clipShape(Capsule())
                    }
                }

                if let err = lockManager.pinError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(palette.error)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Spacer()
            }
            .padding(24)
        }
        .onAppear {
            if appState.settings.lockMode == .device {
                Task { _ = await lockManager.authenticateWithBiometrics(allowDevicePasscode: true) }
            } else if appState.settings.lockMode == .pin && appState.settings.lockBiometric && lockManager.canUseBiometrics {
                Task { _ = await lockManager.authenticateWithBiometrics(allowDevicePasscode: false) }
            }
        }
    }
}
