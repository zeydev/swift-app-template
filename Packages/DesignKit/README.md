# DesignKit

Theme, motion, button styles, haptics, launch intro, and tab shell, ported from Tempo. No dependencies.

- `Theme` and `TempoTheme`. Inject your own with `.environment(\.theme, MyTheme())`.
- `Motion` has durations, the `out`, `inOut` and `tab` curves, and five springs. Each helper takes `reduceMotion` and returns nil when it is on.
- `PressButtonStyle`, `PrimaryButtonStyle`, `SecondaryButtonStyle`.
- `HapticEngine.shared.play(.tap)`. Add presets in an `extension HapticPattern`.
- `LaunchIntro(wordmark:isReady:nativeSize:onFinished:logo:)`. Set `nativeSize` to the launch screen image size.
- `SlidingTabShell(tabs:selection:content:)`.

## Why a custom tab shell

System `TabView` swaps tab content without a transition we control, so it cannot do the directional slide.
The shell is a `ZStack` with an asymmetric transition keyed on the index, plus a small SF Symbols bar.

## Requested contract changes

None.
