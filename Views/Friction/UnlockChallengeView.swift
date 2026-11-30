import SwiftUI

/// Shown when a shield button sent the user here to earn a temporary unlock.
struct UnlockChallengeView: View {
    @EnvironmentObject private var appState: AppState

    private let request: UnlockRequest

    @State private var passed = false
    @State private var didFail = false

    init(request: UnlockRequest) {
        self.request = request
    }

    private var passMinutes: Int { Int(UnlockPass.defaultDuration / 60) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    ShieldTargetLabel(target: request.target)
                        .font(.headline)
                    content
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Unlock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Never Mind") { appState.dismissUnlockRequest() }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !appState.decision.allowsPasses {
            FeatureRow(
                symbol: "lock.fill",
                title: "Locked for now",
                detail: "A strict schedule, emergency lock or daily limit does not allow unlocking."
            )
            .cardStyle()
        } else if appState.preferences.mode == .parentalControl {
            ParentApprovalView(request: request)
        } else if passed {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                Text("Challenge complete. Still want it?")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                PrimaryButton(title: "Unlock for \(passMinutes) Minutes") {
                    didFail = !appState.approveUnlock(request, minutes: passMinutes)
                }
                if didFail {
                    UnlockFailedText()
                }
                Button("No, I'm Good") { appState.dismissUnlockRequest() }
            }
        } else {
            switch appState.preferences.frictionLevel {
            case .breathing: BreathingChallengeView { passed = true }
            case .intentPrompt: IntentChallengeView { passed = true }
            case .hardPuzzle: PuzzleChallengeView { passed = true }
            }
        }
    }
}

struct BreathingChallengeView: View {
    let onComplete: () -> Void

    @State private var secondsRemaining = Int(BreathingSession.duration)
    @State private var isInhaling = false

    var body: some View {
        VStack(spacing: 28) {
            Text("Take a deep breath. Do you really need to open this right now?")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)

            ZStack {
                Circle()
                    .fill(.tint)
                    .opacity(0.25)
                    .scaleEffect(isInhaling ? 1 : 0.55)
                    .animation(.easeInOut(duration: 4), value: isInhaling)
                Circle()
                    .strokeBorder(.tint, lineWidth: 4)
                Text("\(secondsRemaining)")
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 220, height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(secondsRemaining) seconds remaining")

            Text(isInhaling ? "Breathe in…" : "Breathe out…")
                .foregroundStyle(.secondary)
        }
        .task { await countDown() }
    }

    @MainActor
    private func countDown() async {
        let total = Int(BreathingSession.duration)
        secondsRemaining = total
        for elapsed in 0..<total {
            // Four seconds in, four seconds out.
            isInhaling = (elapsed / 4) % 2 == 0
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            secondsRemaining = total - elapsed - 1
        }
        onComplete()
    }
}

struct IntentChallengeView: View {
    let onComplete: () -> Void

    @State private var reason = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Why are you opening this?")
                .font(.title3.weight(.semibold))
            Text("Write a full sentence, at least \(IntentValidator.minimumWords) words.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextEditor(text: $reason)
                .frame(minHeight: 120)
                .padding(8)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .scrollContentBackground(.hidden)
                .accessibilityLabel("Reason")
            PrimaryButton(title: "Continue", action: onComplete)
                .disabled(!IntentValidator.isMeaningful(reason))
        }
    }
}

struct PuzzleChallengeView: View {
    let onComplete: () -> Void

    @State private var puzzle = MathPuzzle.random()
    @State private var answer = ""
    @State private var streak = 0
    @State private var wasWrong = false

    var body: some View {
        VStack(spacing: 18) {
            Text("Solve \(MathPuzzle.requiredStreak) in a row")
                .font(.title3.weight(.semibold))
            ProgressView(value: Double(streak), total: Double(MathPuzzle.requiredStreak))
            Text(puzzle.question)
                .font(.system(size: 36, weight: .bold, design: .rounded))
            TextField("Answer", text: $answer)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .font(.title2)
            if wasWrong {
                Text("Not quite. The streak starts over.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            PrimaryButton(title: "Check Answer", action: check)
                .disabled(answer.isEmpty)
        }
    }

    private func check() {
        let correct = puzzle.isCorrect(answer)
        answer = ""
        wasWrong = !correct
        streak = correct ? streak + 1 : 0
        if streak >= MathPuzzle.requiredStreak {
            onComplete()
        } else {
            puzzle = .random()
        }
    }
}

/// Passcode first, then how long to allow.
struct ParentApprovalView: View {
    @EnvironmentObject private var appState: AppState

    private let request: UnlockRequest

    @State private var isApproved = false
    @State private var didFail = false

    private static let durations = [5, 15, 60]

    init(request: UnlockRequest) {
        self.request = request
    }

    var body: some View {
        if isApproved {
            VStack(spacing: 14) {
                Text("Allow for how long?")
                    .font(.title3.weight(.semibold))
                ForEach(Self.durations, id: \.self) { minutes in
                    PrimaryButton(title: DurationText.short(TimeInterval(minutes * 60))) {
                        // Authorise this one action without leaving the app unlocked.
                        appState.parentDidAuthenticate()
                        didFail = !appState.approveUnlock(request, minutes: minutes)
                        appState.lockParentSession()
                    }
                }
                if didFail {
                    UnlockFailedText()
                }
                Button("Keep It Locked") { appState.dismissUnlockRequest() }
            }
        } else {
            // Entry only: a missing passcode must never be creatable from this screen.
            PasscodeEntryView { isApproved = true }
        }
    }
}

private struct UnlockFailedText: View {
    var body: some View {
        Text("iOS could not schedule the re-lock, so the app stays locked. Please try again.")
            .font(.footnote)
            .foregroundStyle(.red)
            .multilineTextAlignment(.center)
    }
}

#Preview("Breathing") {
    UnlockChallengeView(request: UnlockRequest(target: .all, createdAt: Date()))
        .appEnvironment(.preview(shieldOn: true))
}

#Preview("Parent approval") {
    UnlockChallengeView(request: UnlockRequest(target: .all, createdAt: Date()))
        .appEnvironment(.preview(mode: .parentalControl, shieldOn: true))
}

#Preview("Puzzle") {
    PuzzleChallengeView {}
        .padding()
}
