import Foundation

struct TrainingRow: Sendable {
    var sample: LandmarkSample
    var features: HandFeatures
    var label: TrainingLabel { sample.label }
}

struct ConfusionMatrix: Codable, Sendable, Equatable {
    static let size = TrainingLabel.allCases.count
    private(set) var counts = Array(repeating: 0, count: size * size)

    subscript(actual: TrainingLabel, predicted: TrainingLabel) -> Int {
        counts[actual.index * Self.size + predicted.index]
    }

    mutating func add(actual: TrainingLabel, predicted: TrainingLabel) {
        counts[actual.index * Self.size + predicted.index] += 1
    }

    func accuracy(for actual: TrainingLabel) -> Double {
        let total = TrainingLabel.allCases.reduce(0) { $0 + self[actual, $1] }
        return total == 0 ? 0 : Double(self[actual, actual]) / Double(total)
    }

    var accuracy: Double {
        let total = counts.reduce(0, +)
        let correct = TrainingLabel.allCases.reduce(0) { $0 + self[$1, $1] }
        return total == 0 ? 0 : Double(correct) / Double(total)
    }
}

struct ModelReport: Codable, Sendable, Equatable {
    var rules: ConfusionMatrix
    var personal: ConfusionMatrix
    var heldOutCount: Int
}

struct ThresholdSuggestion: Codable, Sendable, Equatable {
    var pinchEnter: Float
    var pinchExit: Float
    var fistEnter: Float
    var fistExit: Float

    static func calculate(_ rows: [TrainingRow], current: GestureSettings) -> Self {
        func best(kind: TrainingLabel, current: Float, range: ClosedRange<Int>,
                  value: (TrainingRow) -> Float, accepts: (Float, Float) -> Bool) -> Float {
            let positives = rows.filter { $0.label == kind }.map(value)
            let negatives = rows.filter { $0.label != kind }.map(value)
            guard !positives.isEmpty, !negatives.isEmpty else { return current }
            func score(_ threshold: Float) -> Float {
                let hits = positives.filter { accepts($0, threshold) }.count
                let rejects = negatives.filter { !accepts($0, threshold) }.count
                return Float(hits) / Float(positives.count) + Float(rejects) / Float(negatives.count)
            }
            var selected = current
            var bestScore = score(current)
            for step in range {
                let candidate = Float(step) / 100
                let accuracy = score(candidate)
                if accuracy > bestScore || (accuracy == bestScore && abs(candidate - current) < abs(selected - current)) {
                    selected = candidate
                    bestScore = accuracy
                }
            }
            return selected
        }
        let pinch = best(kind: .pinch, current: current.pinchEnter, range: 12...32, value: {
            $0.features.otherFingersExtended >= current.otherFingersEnter ? $0.features.pinchDistance : .infinity
        }, accepts: <)
        let fist = best(kind: .fist, current: current.fistEnter, range: 55...90,
                        value: { RuleClassifier.scores($0.features)[.fist] }, accepts: >=)
        return Self(pinchEnter: pinch, pinchExit: max(pinch + 0.10, current.pinchExit),
                    fistEnter: fist, fistExit: min(fist - 0.10, current.fistExit))
    }
}

struct TrainingResult: Codable, Sendable, Equatable {
    var model: PersonalClassifier
    var report: ModelReport
    var suggestion: ThresholdSuggestion
}

enum ModelTrainer {
    static func split(_ samples: [LandmarkSample]) throws -> (training: [TrainingRow], heldOut: [TrainingRow]) {
        let rows = samples.compactMap { sample in sample.features.map { TrainingRow(sample: sample, features: $0) } }
        // Keep a take together even if an import gives the same ID to several labels.
        let sessions = Dictionary(grouping: rows, by: { $0.sample.sessionID })
        guard sessions.values.allSatisfy({ Set($0.map(\.label)).count == 1 }) else { throw TrainingError.invalidSamples }
        var training: [TrainingRow] = [], heldOut: [TrainingRow] = []
        for label in TrainingLabel.allCases {
            let takes = sessions.keys.sorted { $0.uuidString < $1.uuidString }
                .compactMap { sessions[$0] }.filter { $0.first?.label == label && $0.count >= 8 }
            guard takes.count >= 2 else { throw TrainingError.insufficientTakes }
            let testCount = max(1, Int((Double(takes.count) * 0.2).rounded()))
            heldOut += takes.suffix(testCount).flatMap { $0 }
            training += takes.dropLast(testCount).flatMap { $0 }
        }
        return (training, heldOut)
    }

    static func evaluate(_ rows: [TrainingRow], predict: (TrainingRow) -> [Float]) -> ModelReport {
        var rules = ConfusionMatrix(), personal = ConfusionMatrix()
        for row in rows {
            rules.add(actual: row.label, predicted: TrainingLabel.classify(RuleClassifier.scores(row.features)))
            let probabilities = predict(row)
            let best = TrainingLabel.allCases.max { probabilities[$0.index] < probabilities[$1.index] } ?? .none
            personal.add(actual: row.label, predicted: best)
        }
        return ModelReport(rules: rules, personal: personal, heldOutCount: rows.count)
    }

    static func train(_ samples: [LandmarkSample], settings: GestureSettings) throws -> TrainingResult {
        let (training, heldOut) = try split(samples)
        return fit(training, heldOut: heldOut, settings: settings)
    }

    static func fit(_ training: [TrainingRow], heldOut: [TrainingRow], settings: GestureSettings) -> TrainingResult {
        let model = PersonalClassifier.fit(training)
        let report = evaluate(heldOut) { model.probabilities($0.features) }
        return TrainingResult(model: model, report: report, suggestion: .calculate(training, current: settings))
    }
}
