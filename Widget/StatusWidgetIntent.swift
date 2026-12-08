import AppIntents

/// How much the Status widget draws. `.compact` keeps the headline, `.detailed`
/// adds the rows the app published.
// VERIFY: AppEnum refines CaseIterable and RawRepresentable, so only the two
// static display properties need bodies here.
public enum WidgetLayout: String, AppEnum, Sendable {
    case compact
    case detailed

    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Layout")
    }

    public static var caseDisplayRepresentations: [WidgetLayout: DisplayRepresentation] {
        [
            .compact: DisplayRepresentation(
                title: "Compact",
                subtitle: "Title, subtitle and time. No rows."
            ),
            .detailed: DisplayRepresentation(
                title: "Detailed",
                subtitle: "Title, subtitle, time and up to three rows."
            )
        ]
    }
}

/// The widget editor's only setting. WidgetKit stores the choice per placed
/// widget, so two Status widgets can show different layouts.
struct StatusWidgetIntent: WidgetConfigurationIntent {
    // VERIFY: AppIntent's `description` is `IntentDescription?`; a non-optional
    // value is what Apple's own configuration template declares.
    static var title: LocalizedStringResource { "Status" }
    static var description: IntentDescription {
        IntentDescription("Choose how much the Status widget shows.")
    }

    // VERIFY: `default:` in the attribute is the form Apple's configuration
    // template uses. It also gives the empty initializer a value to start from.
    @Parameter(title: "Layout", default: .detailed)
    var layout: WidgetLayout

    init() {
        // The parameter keeps the default from its attribute.
    }
}
