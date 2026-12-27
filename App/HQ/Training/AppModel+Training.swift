import Foundation
import HQCompany
import HQModel
import HQRuntime

/// The Training report's actions, and the night shift's and training's settings.
extension AppModel {
    func pullTraining(_ office: Office) async {
        let report = try? await office.trainingReport()
        if report != training { training = report }
    }

    var trainingActions: TrainingActions {
        TrainingActions(
            answer: { [weak self] id, approve in
                self?.act("That change wasn't made") { try await $0.answer(proposal: id, approve: approve) }
            },
            revert: { [weak self] id in
                self?.act("The notes weren't put back", done: "The notes are as they were.") {
                    try await $0.revertNotes(session: id)
                }
            },
            close: { [weak self] in
                self?.act("The report is still open") { try await $0.closeTrainingReport() }
            })
    }

    var nightShift: NightShift {
        get { office?.nightShift ?? NightShift() }
        set { act("The night shift wasn't saved") { try $0.setNightShift(newValue) } }
    }

    var trainingDays: Int {
        get { office?.trainingDays ?? Rota.standardDays }
        set { act("That wasn't saved") { try $0.setTrainingDays(newValue) } }
    }
}

struct TrainingActions {
    var answer: (Int64, Bool) -> Void = { _, _ in }
    var revert: (Int64) -> Void = { _ in }
    var close: () -> Void = {}
}
