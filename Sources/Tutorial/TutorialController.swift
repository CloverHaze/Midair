import Foundation
import Observation

@MainActor
@Observable
final class TutorialController {
    private(set) var stage: TutorialStage?
    private(set) var step: TutorialStep = .point
    private(set) var progress = TutorialProgress()
    private(set) var transcript = ""
    private(set) var finished = false
    let dictation: DictationService

    @MainActor
    private final class MessageSink: TextInserting {
        var append: ((String) -> Void)?
        func insert(_ text: String, mode: InsertionMode) { append?(text) }
    }

    init() {
        let sink = MessageSink()
        dictation = DictationService(inserter: sink)
        sink.append = { [weak self] text in
            guard let self, stage?.step == .speak else { return }
            transcript += text
            if dictation.phase == .idle { progress.receivedSpeech(transcript) }
        }
        dictation.onSettled = { [weak self] in
            guard let self, stage?.step == .speak else { return }
            progress.receivedSpeech(transcript)
        }
    }

    func start() {
        transcript = ""
        finished = false
        show(.point)
    }

    func stop() {
        dictation.cancel()
        stage = nil
        transcript = ""
    }

    func interrupt() {
        dictation.cancel()
        progress.interrupt()
        if stage != nil { stage = TutorialStage(step: step) }
    }

    func skip() { advance() }

    func advance() {
        guard let next = TutorialStep(rawValue: step.rawValue + 1) else {
            dictation.cancel()
            stage = nil
            finished = true
            return
        }
        show(next)
    }

    private func show(_ step: TutorialStep) {
        dictation.cancel()
        self.step = step
        progress = TutorialProgress()
        if step == .speak { transcript = "" }
        stage = TutorialStage(step: step)
    }

    func consume(_ output: PipelineOutput, locale: Locale) {
        guard let stage, stage == output.tutorialStage, !progress.complete else { return }
        let previous = progress
        var next = previous
        next.consume(step: stage.step, position: output.cursor?.normalized, state: output.state,
                     isPointing: (output.scores?[.point] ?? 0) >= 0.65, events: output.events)
        if next != previous { progress = next }
        if stage.step == .speak {
            if !previous.speaking && next.speaking {
                if !dictation.isActive { transcript = "" }
                dictation.begin(locale: locale, mode: .type)
            }
            if previous.speaking && !next.speaking {
                dictation.end()
            }
        }
    }
}
