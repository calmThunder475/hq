import Foundation
import HQAdapters
import HQCanary
import HQModel

/// The optional local model (owner change 20): free, on this Mac, through a runner the person installed themselves.
extension Office {
    /// Whether the runner is there, answers only on this Mac and has a model that can use tools; then the same self-test as
    /// the other brains.
    func checkLocal(testsAgain: Bool) async {
        let runner = setup.brains.runner
        var line = BrainLine(.local, .notInstalled)
        let look = await runner.look()
        guard !Task.isCancelled else { return }
        switch look {
        case .notRunning:
            line.state = .failed("nothing answers. Install Ollama, or open it if you have it.", fix: .getRunner)
        case .exposed:
            line.state = .failed(
                "other computers on your network can use it. Set Ollama to this Mac only, then test again.", fix: .test)
        case .noModel:
            line.state = .failed(
                "it has no model on this Mac that can use tools. Get one in Ollama, then test again.", fix: .test)
        case .ready(let models):
            let wanted = brains.settings.localModel
            guard let model = models.first(where: { $0.name == wanted }) ?? models.first else { return }
            (line.version, line.models) = (model.name, models.map(\.name))
            let adapter = LocalAdapter(runner: runner, model: model.name, redactor: store.redactor)
            return await prove(line, model.version, adapter, testsAgain: testsAgain)
        }
        show(line)
    }
}
