# Onboarding pattern

An app-agnostic onboarding flow, built from a production app and its PostHog funnel. The goal is to get a new user to the first real use of the app, not to explain every feature.

## Step order

| # | Step | `step_id` | Why it exists |
|---|---|---|---|
| 1 | Welcome | `welcome` | One promise in one sentence and one button. No chrome, no progress bar. The user decides here whether the app is for them. |
| 2 | Goal | `goal` | The user picks what they want from the app. Every later screen can reflect it back, which is what makes the reveal feel personal. |
| 3 | Rhythm | `rhythm` | When and how often they plan to use it. This feeds the reminder time and sets a realistic habit size. Default to a small target; a big first target is the most common reason people stop. |
| 4 | App-specific question (optional) | `context` | One question that sharpens the plan, such as the main obstacle. Drop it if the answer does not change anything later. |
| 5 | First use (optional) | `sample` | A short guided run of the core action. Gate it with a flag; one production app shipped with it off and kept the step id so the funnel stays comparable. |
| 6 | Reminder | `reminder` | Show `NotificationPrimer` with the time chosen in step 3. Only "Enable" triggers the system prompt. "Not now" keeps the one-time system prompt for later. Skip the step when permission is already determined. |
| 7 | Personalized reveal | `reveal` | Restate the goal and rhythm as a plan ("3 sessions a week, mornings"). A short "building your plan" pause (about 1.5 s, instant with reduce motion) makes it read as computed. Never show fake numbers. |
| 8 | Paywall | `paywall` | Shown last, after the user has invested answers and seen their plan. Always has a clear way to continue free. See `paywall.md`. |

Rules:

- One decision per screen. Primary button at the bottom, a back control on question steps, no back on the welcome or paywall.
- A progress bar on question steps only (2 through 7). The welcome and the paywall stay full-bleed.
- Save answers as the user goes, so a crash or kill resumes at the same step instead of restarting.
- Mark onboarding complete only after the paywall choice, purchase or free, has been recorded.
- Every option has a sensible default selected, so "Continue" always works.
- Respect reduce motion on every entrance and on the reveal pause.

## What to measure

Send these through TelemetryKit's app event enum, with the static `step_id` list above as the only property values:

- `onboarding_started`, `onboarding_completed`
- `onboarding_step_viewed` and `onboarding_step_completed`, each with `step_id`
- `onboarding_exited` with `step_id` (the user left or chose free on the paywall)
- `notification_primer_shown`, `notification_primer_result` (`enabled`, `denied`, `not_now`)
- `paywall_viewed`, `paywall_choice` (`plan id` or `free`)
- The first core action event after onboarding, so the funnel ends at real use

Build one funnel: started, each step viewed, completed, first core action. Read the per-step drop-off table by `step_id` and the time from start to first core action. Never send free text answers.

## SwiftUI structure

A step enum drives one view. A `NavigationStack` gives back swipes for free; use a paged `TabView` only if steps must swipe sideways, and then disable the swipe so answers cannot be skipped.

```swift
enum OnboardingStep: String, CaseIterable { case welcome, goal, rhythm, reminder, reveal, paywall }

@Observable final class OnboardingModel {
    var path: [OnboardingStep] = []
    var answers = Answers()            // persisted on every change
    func advance(from step: OnboardingStep) {
        Telemetry.capture(AppEvent.onboardingStepCompleted(step.rawValue))
        if let next = OnboardingStep.allCases.drop(while: { $0 != step }).dropFirst().first { path.append(next) }
    }
}

NavigationStack(path: $model.path) {
    WelcomeView(next: { model.advance(from: .welcome) })
        .navigationDestination(for: OnboardingStep.self) { step in
            stepView(step).onAppear { Telemetry.capture(AppEvent.onboardingStepViewed(step.rawValue)) }
        }
}
```

Hide the back button on `.paywall` with `.navigationBarBackButtonHidden()`, and skip `.reminder` when `NotificationPrimer.shouldShow()` returns false.
