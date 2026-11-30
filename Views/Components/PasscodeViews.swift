import SwiftUI

/// Four dots and a keypad. The system keyboard is avoided so digits are never cached.
struct PasscodePad: View {
    @Binding var entry: String
    var isDisabled = false
    var biometricSymbol: String?
    var onBiometric: () -> Void = {}

    private let columns = Array(repeating: GridItem(.fixed(76), spacing: 20), count: 3)

    var body: some View {
        VStack(spacing: 32) {
            HStack(spacing: 18) {
                ForEach(0..<BiometricManager.passcodeLength, id: \.self) { index in
                    Circle()
                        .strokeBorder(.tint, lineWidth: 2)
                        .background(Circle().fill(.tint).opacity(index < entry.count ? 1 : 0))
                        .frame(width: 16, height: 16)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.count) of \(BiometricManager.passcodeLength) digits entered")

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(1...9, id: \.self) { digit in
                    digitButton("\(digit)")
                }
                if let biometricSymbol {
                    Button(action: onBiometric) {
                        Image(systemName: biometricSymbol)
                            .font(.title)
                            .frame(width: 76, height: 76)
                    }
                    .accessibilityLabel("Use biometrics")
                } else {
                    Color.clear.frame(width: 76, height: 76)
                }
                digitButton("0")
                Button {
                    if !entry.isEmpty { entry.removeLast() }
                } label: {
                    Image(systemName: "delete.left")
                        .font(.title2)
                        .frame(width: 76, height: 76)
                }
                .accessibilityLabel("Delete")
            }
            .disabled(isDisabled)
        }
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            guard entry.count < BiometricManager.passcodeLength else { return }
            entry.append(digit)
        } label: {
            Text(digit)
                .font(.title.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 76, height: 76)
                .background(Color(uiColor: .secondarySystemFill), in: Circle())
        }
    }
}

struct PasscodeEntryView: View {
    @EnvironmentObject private var biometrics: BiometricManager

    private let title: String
    private let allowsBiometrics: Bool
    private let onSuccess: () -> Void

    @State private var entry = ""
    @State private var message: String?

    init(
        title: String = "Enter Parent PIN",
        allowsBiometrics: Bool = true,
        onSuccess: @escaping () -> Void
    ) {
        self.title = title
        self.allowsBiometrics = allowsBiometrics
        self.onSuccess = onSuccess
    }

    private var showsBiometrics: Bool {
        allowsBiometrics && biometrics.isBiometricFallbackEnabled
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                Text(title).font(.title2.weight(.bold))
                Text(message ?? " ")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            PasscodePad(
                entry: $entry,
                biometricSymbol: showsBiometrics
                    ? (biometrics.biometryName == "Touch ID" ? "touchid" : "faceid")
                    : nil,
                onBiometric: useBiometrics
            )
        }
        .padding()
        .onChange(of: entry) { value in
            if value.count == BiometricManager.passcodeLength { submit(value) }
        }
    }

    private func submit(_ value: String) {
        let result = biometrics.verify(value)
        entry = ""
        switch result {
        case .success:
            message = nil
            onSuccess()
        case .incorrect(let remaining):
            message = remaining > 0
                ? "Incorrect passcode. \(remaining) attempt\(remaining == 1 ? "" : "s") left."
                : "Incorrect passcode."
        case .lockedOut(let until):
            message = "Too many attempts. Try again in \(DurationText.short(until.timeIntervalSinceNow))."
        }
    }

    private func useBiometrics() {
        Task {
            if await biometrics.authenticateWithBiometrics(reason: "Approve this parent action.") {
                onSuccess()
            } else if !biometrics.isBiometricFallbackEnabled {
                message = "The enrolled biometrics changed. Use the passcode."
            }
        }
    }
}

struct PasscodeSetupView: View {
    @EnvironmentObject private var biometrics: BiometricManager

    private let onComplete: () -> Void

    @State private var entry = ""
    @State private var firstEntry: String?
    @State private var message: String?

    init(onComplete: @escaping () -> Void) {
        self.onComplete = onComplete
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.tint)
                Text(firstEntry == nil ? "Create Parent PIN" : "Confirm Parent PIN")
                    .font(.title2.weight(.bold))
                Text(message ?? "Pick 4 digits your child does not know. It cannot be recovered.")
                    .font(.footnote)
                    .foregroundStyle(message == nil ? Color.secondary : Color.red)
                    .multilineTextAlignment(.center)
            }
            PasscodePad(entry: $entry)
        }
        .padding()
        .onChange(of: entry) { value in
            if value.count == BiometricManager.passcodeLength { advance(value) }
        }
    }

    private func advance(_ value: String) {
        entry = ""
        guard let first = firstEntry else {
            firstEntry = value
            message = nil
            return
        }
        firstEntry = nil
        guard first == value else {
            message = "The passcodes did not match. Start again."
            return
        }
        do {
            try biometrics.setPasscode(value)
            onComplete()
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Asks for the passcode, or creates one if none exists yet.
struct PasscodeGateView: View {
    @EnvironmentObject private var biometrics: BiometricManager

    private let onSuccess: () -> Void

    init(onSuccess: @escaping () -> Void) {
        self.onSuccess = onSuccess
    }

    var body: some View {
        if biometrics.hasPasscode {
            PasscodeEntryView(onSuccess: onSuccess)
        } else {
            PasscodeSetupView(onComplete: onSuccess)
        }
    }
}

/// Hides its content behind the parent passcode while in parental mode.
struct ParentGate<Content: View>: View {
    @EnvironmentObject private var appState: AppState
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        if appState.requiresParentPIN {
            ScrollView {
                PasscodeGateView { appState.parentDidAuthenticate() }
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity)
            }
        } else {
            content()
        }
    }
}

#Preview("Entry (PIN 1234)") {
    PasscodeEntryView {}
        .appEnvironment(.preview(mode: .parentalControl))
}

#Preview("Setup") {
    PasscodeSetupView {}
        .appEnvironment(.preview())
}
