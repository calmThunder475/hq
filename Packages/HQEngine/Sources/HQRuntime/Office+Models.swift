import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// Settings → Models, as the app shows it.
public struct ModelsPage: Sendable, Equatable {
    public var catalog = ModelCatalog.aliases
    public var settings = RouterSettings()
    /// Who and what can be pinned.
    public var employees: [String] = []
    public var projects: [String] = []

    public init() {}

    /// The model a tier uses now: the owner's choice, else HQ's pick.
    public func model(for tier: ModelTier) -> String {
        settings.models[tier] ?? catalog.pick(tier)?.value ?? ""
    }

    /// Effort levels the tier's model takes; empty when it takes none.
    public func efforts(for tier: ModelTier) -> [Effort] { catalog.model(model(for: tier))?.efforts ?? [] }
}

extension Office {
    /// Reads the CLI's model list. Nothing is prompted and no quota is used. A failed read keeps the last list.
    @discardableResult
    public func readModels() async -> Bool {
        guard let cli = cliPath else { return false }
        let read = setup.modelList
        guard let catalog = await Task.detached(operation: { read(cli) }).value else { return false }
        return (try? router.update(catalog: catalog)) != nil
    }

    public func modelsPage() throws -> ModelsPage {
        var page = ModelsPage()
        page.catalog = router.catalog
        page.settings = router.settings
        page.employees = staff.cards.keys.sorted()
        page.projects = try store.read { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT project FROM goals ORDER BY project")
        }
        return page
    }

    /// What each of a goal's tasks last ran on, or would start on.
    func routes(_ goal: GoalRecord, plan: Plan?) throws -> [String: ModelRoute] {
        let ran = try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal.id && Column("purpose") != "meeting" && Column("route_json") != nil
            ).order(Column("rowid")).fetchAll(db)
        }
        var routes: [String: ModelRoute] = [:]
        for session in ran { routes[session.taskId] = session.route }
        for task in plan?.tasks ?? [] where routes[task.id] == nil {
            routes[task.id] = try router.expected(
                task, plan: plan ?? Plan(size: .small, ui: false, tasks: []), goal: goal,
                cardModel: staff.cards[task.role]?.model)
        }
        return routes
    }
}
