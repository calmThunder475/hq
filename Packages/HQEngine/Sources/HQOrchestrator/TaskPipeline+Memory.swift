import Foundation
import HQAdapters
import HQModel

/// After a task's run: its `hq-lessons` go to the role's notes and the workspace's (brief: Memory).
extension TaskPipeline {
    func recordLessons(_ task: PlanTask, _ purpose: RunPurpose, text: String) throws {
        guard let lessons = HQLessons.find(in: text) else { return }
        let notes = MemoryNotes(dataRoot: store.paths.dataRoot)
        let role = role(task, purpose)
        if !lessons.mine.isEmpty {
            try notes.append(lessons.mine, to: notes.role(role), title: "Notes: \(role)", redactor: store.redactor)
        }
        if !lessons.workspace.isEmpty {
            let key = goal.workspacePath ?? "project:\(goal.project)"
            try notes.append(
                lessons.workspace, to: notes.workspace(key), title: "Workspace notes: \(key)", redactor: store.redactor)
        }
        try event(
            task.id, "notes.added",
            ["mine": .number(Double(lessons.mine.count)), "workspace": .number(Double(lessons.workspace.count))])
    }
}
