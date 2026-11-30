import SwiftUI

struct OnboardingContainerView: View {
    @EnvironmentObject private var appState: AppState

    @State private var step = Step.carousel
    @State private var page = 0

    private enum Step {
        case carousel, mode, permission, passcode, paywall
    }

    private struct Slide: Identifiable {
        let id: Int
        let symbol: String
        let title: String
        let detail: String
    }

    private static let slides = [
        Slide(
            id: 0,
            symbol: "hourglass",
            title: "Reclaim 2.5 hours every day from doomscrolling.",
            detail: "A short pause is often all it takes to notice you did not mean to open that app."
        ),
        Slide(
            id: 1,
            symbol: "moon.zzz.fill",
            title: "Eliminate bedtime device battles with one tap.",
            detail: "The schedule says goodnight, so you do not have to argue about it."
        ),
        Slide(
            id: 2,
            symbol: "leaf.fill",
            title: "Be present for what matters.",
            detail: "Protect deep work, family dinner and sleep with schedules that run themselves."
        )
    ]

    var body: some View {
        Group {
            switch step {
            case .carousel:
                carousel
            case .mode:
                modeSelection
            case .permission:
                PermissionPrimerView {
                    step = appState.preferences.mode == .parentalControl ? .passcode : .paywall
                }
            case .passcode:
                ScrollView {
                    // An existing passcode (for example after a reinstall) must be entered, not replaced.
                    PasscodeGateView { step = .paywall }
                        .padding(.top, 40)
                        .frame(maxWidth: .infinity)
                }
            case .paywall:
                ReverseTrialPaywallView(isOnboarding: true) {
                    appState.completeOnboarding()
                }
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: step)
    }

    private var carousel: some View {
        VStack(spacing: 20) {
            TabView(selection: $page) {
                ForEach(Self.slides) { slide in
                    VStack(spacing: 22) {
                        Image(systemName: slide.symbol)
                            .font(.system(size: 72))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text(slide.title)
                            .font(.largeTitle.weight(.bold))
                        Text(slide.detail)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .padding(28)
                    .tag(slide.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            PrimaryButton(title: page < Self.slides.count - 1 ? "Next" : "Get Started") {
                if page < Self.slides.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    step = .mode
                }
            }
            .padding([.horizontal, .bottom])
        }
    }

    private var modeSelection: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Who is this for?")
                .font(.title.weight(.bold))

            ForEach(FocusMode.allCases) { mode in
                modeCard(mode)
            }

            Spacer()
            PrimaryButton(title: "Continue") { step = .permission }
        }
        .padding()
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func modeCard(_ mode: FocusMode) -> some View {
        let isSelected = appState.preferences.mode == mode

        return Button {
            appState.chooseOnboardingMode(mode)
        } label: {
            FeatureRow(symbol: mode.symbolName, title: mode.onboardingTitle, detail: mode.summary)
                .multilineTextAlignment(.leading)
                .cardStyle()
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .strokeBorder(isSelected ? Theme.accent(for: mode) : Color.clear, lineWidth: 3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    OnboardingContainerView()
        .appEnvironment(.preview(onboarded: false))
}
