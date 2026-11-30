import Foundation

/// A page of the first-run welcome, in order: a greeting, then the choices, each counted as a step.
public enum WelcomeStep: Int, CaseIterable, Sendable {
    case hello, placement, features, windows, finish

    public var next: WelcomeStep? { WelcomeStep(rawValue: rawValue + 1) }
    public var previous: WelcomeStep? { WelcomeStep(rawValue: rawValue - 1) }

    /// The step's number among the choices, from 1; the greeting is not one.
    public var number: Int? { self == .hello ? nil : rawValue }

    /// How many steps are choices.
    public static let choiceCount = allCases.count - 1
}
