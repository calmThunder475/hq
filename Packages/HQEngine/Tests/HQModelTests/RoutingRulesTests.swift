import Foundation
import Testing

@testable import HQModel

/// Owner change 7's rules table, as a pure function.
@Suite("Routing rules")
struct RoutingRulesTests {
    let catalog = try! ModelCatalogTests.recorded()

    func route(
        _ kind: WorkKind, card: String? = nil, settings: RouterSettings = RouterSettings(),
        _ change: (inout RoutingInput) -> Void = { _ in }
    ) -> ModelRoute {
        var input = RoutingInput(
            work: Work(kind: kind), employee: "backend-developer", project: "default", task: "g1/t1", cardModel: card)
        change(&input)
        return RoutingRules.route(input, settings: settings, catalog: catalog)
    }

    @Test(arguments: [
        (WorkKind.chore, ModelTier.small), (.smallPlanning, .medium), (.code, .medium), (.tests, .medium),
        (.writing, .medium), (.research, .medium), (.data, .medium), (.meetingPosition, .medium),
        (.training, .medium), (.review, .medium), (.largePlanning, .large), (.architecture, .large),
        (.riskyReview, .large), (.securityReview, .large), (.finalReview, .large), (.replan, .medium),
        (.escalation, .large),
        (.meetingSummary, .large), (.decisionCard, .large),
    ])
    func eachKindOfWorkGetsItsTier(_ kind: WorkKind, _ tier: ModelTier) {
        let route = route(kind)
        #expect(route.tier == tier)
        #expect(route.model == [.small: "haiku", .medium: "sonnet", .large: "opus"][tier])
        #expect(route.effort == [.small: .low, .medium: .medium, .large: .high][tier])
        #expect(route.reason == kind.words)
    }

    @Test func theCardsModelIsOnlyTheDefaultTier() {
        #expect(route(.other, card: "opus").tier == .large)
        #expect(route(.other, card: "haiku").tier == .small)
        #expect(route(.other, card: "medium").tier == .medium, "a tier word works too")
        #expect(route(.code, card: "opus").tier == .medium, "the table comes first")
    }

    @Test func riskAndSizeRaiseTheEffortAndALongReadLeavesSmall() {
        #expect(route(.code) { $0.work.risky = true }.effort == .high)
        #expect(route(.code) { $0.work.size = .large }.effort == .high)
        let long = route(.chore) { $0.context = RoutingRules.smallContext + 1 }
        #expect(long.tier == .medium)
        #expect(long.reason.contains("a lot to read"))
    }

    // MARK: Step down

    func passes(_ count: Int, _ tier: ModelTier) -> [FirstTry] {
        Array(repeating: FirstTry(tier: tier, passed: true), count: count)
    }

    @Test func fiveFirstTimePassesTryTheTierBelow() {
        #expect(route(.code) { $0.history = passes(4, .medium) }.tier == .medium)
        let down = route(.code) { $0.history = passes(5, .medium) }
        #expect(down.tier == .small)
        #expect(down.reason.contains("passes first time"))
        let broken = passes(4, .medium) + [FirstTry(tier: .medium, passed: false)] + passes(4, .medium)
        #expect(route(.code) { $0.history = broken }.tier == .medium, "five in a row")
        #expect(route(.architecture) { $0.history = passes(9, .large) }.tier == .large)
        let risky = route(.code) { input in
            input.history = passes(5, .medium)
            input.work.risky = true
        }
        #expect(risky.tier == .medium, "risky work never steps down")
    }

    @Test func aFallingPassRateMovesItBackUpAndItEarnsTheStepAgain() {
        let miss = FirstTry(tier: .small, passed: false)
        #expect(StepDown.tier(from: .medium, results: passes(5, .medium) + [miss]) == .medium)
        #expect(
            StepDown.tier(from: .medium, results: passes(5, .medium) + passes(4, .small) + [miss]) == .small,
            "4 of the last 5 is still good")
        #expect(
            StepDown.tier(from: .medium, results: passes(5, .medium) + passes(4, .small) + [miss, miss]) == .medium)
        #expect(
            StepDown.tier(from: .medium, results: passes(5, .medium) + [miss] + passes(5, .medium)) == .small)
    }

    // MARK: Usage limit, floors and pins

    @Test func nearALimitEverydayWorkGoesSmallerAndFloorsHold() {
        #expect(route(.code) { $0.nearLimit = true }.tier == .small)
        #expect(route(.code) { $0.nearLimit = true }.reason.contains("near your usage limit"))
        for kind in RouterSettings.defaultFloors.keys {
            #expect(route(kind) { $0.nearLimit = true }.tier == .large, "\(kind)")
        }
        let risky = route(.code) { input in
            input.nearLimit = true
            input.work.risky = true
        }
        #expect(risky.tier == .medium)
        var settings = RouterSettings()
        settings.floors[.code] = .medium
        #expect(route(.code, settings: settings) { $0.nearLimit = true }.tier == .medium, "the owner's own floor")
    }

    @Test func pinsWinWithAHintWhenLessWouldDo() {
        var settings = RouterSettings()
        settings.pins = [
            ModelPin(scope: .project, target: "default", model: "haiku"),
            ModelPin(scope: .employee, target: "backend-developer", model: "opus"),
        ]
        let employee = route(.code, settings: settings)
        #expect(employee.model == "opus" && employee.pinned)
        #expect(employee.reason == "you pinned Opus 5.6 for this employee; Medium would do")
        settings.pins.append(ModelPin(scope: .task, target: "g1/t1", model: "sonnet"))
        #expect(route(.code, settings: settings).model == "sonnet", "the task's pin is the closest")
        #expect(route(.code, settings: settings).reason == "you pinned Sonnet 5.6 for this task")
        let near = route(.code, settings: settings) { $0.nearLimit = true }
        #expect(near.model == "sonnet", "a pin holds near a limit")
    }

    @Test func aFloorHoldsAgainstAPinAndSaysSo() {
        var settings = RouterSettings()
        settings.pins = [ModelPin(scope: .project, target: "default", model: "haiku")]
        for kind in RouterSettings.defaultFloors.keys {
            let route = route(kind, settings: settings) { $0.nearLimit = true }
            #expect(route.tier == .large && route.model == "opus" && !route.pinned)
            #expect(route.reason.contains("below the Large floor"))
        }
    }

    @Test func theOwnersTierModelsAndTheBaselineApply() {
        var settings = RouterSettings()
        settings.models[.large] = "fable"
        settings.efforts[.large] = .max
        #expect(route(.architecture, settings: settings).model == "fable")
        #expect(route(.architecture, settings: settings).effort == .max)
        settings = RouterSettings()
        settings.mode = .allLarge
        for kind in WorkKind.allCases { #expect(route(kind, settings: settings).tier == .large) }
    }
}
