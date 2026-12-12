import Accelerate
import Foundation

enum DeepTrainer {
    static func train(_ samples: [LandmarkSample], settings: GestureSettings,
                      progress: (Double) -> Void) throws -> TrainingResult {
        let (training, heldOut) = try ModelTrainer.split(samples)
        let baseline = ModelTrainer.fit(training, heldOut: heldOut, settings: settings)
        let normalization = PersonalClassifier.normalization(for: training)
        let vectors = training.map { normalization.normalize($0.features) }
        let count = vectors.count
        let width = vectors[0].count
        let hiddenCount = 32
        let hiddenStride = hiddenCount + 1
        let classes = TrainingLabel.allCases.count
        let featureMatrix = vectors.flatMap { $0 }
        var transposedFeatures = [Float](repeating: 0, count: featureMatrix.count)
        vDSP_mtrans(featureMatrix, 1, &transposedFeatures, 1, vDSP_Length(width), vDSP_Length(count))

        // Fixed initialization makes retraining the same takes reproducible.
        var seed: UInt64 = 42
        func initialWeights(_ count: Int, scale: Float) -> [Float] {
            (0..<count).map { _ in
                seed = seed &* 6364136223846793005 &+ 1
                return (Float(seed >> 40) / Float(1 << 24) * 2 - 1) * scale
            }
        }
        var first = initialWeights(width * hiddenCount, scale: 0.15)
        var second = initialWeights(hiddenStride * classes, scale: 0.2)
        var hidden = [Float](repeating: 0, count: count * hiddenCount)
        var hiddenWithBias = [Float](repeating: 1, count: count * hiddenStride)
        var transposedHidden = hiddenWithBias
        var transposedSecond = [Float](repeating: 0, count: hiddenCount * classes)
        var logits = [Float](repeating: 0, count: count * classes)
        var firstGradient = first
        var secondGradient = second
        let target = training.map { $0.label.index }
        let classCounts = TrainingLabel.allCases.map { label in Float(target.filter { $0 == label.index }.count) }
        let epochs = 120
        for epoch in 0..<epochs {
            multiply(featureMatrix, first, into: &hidden, rows: count, columns: hiddenCount, shared: width)
            for row in 0..<count {
                for column in 0..<hiddenCount {
                    let activation = tanh(hidden[row * hiddenCount + column])
                    hidden[row * hiddenCount + column] = activation
                    hiddenWithBias[row * hiddenStride + column] = activation
                }
            }
            multiply(hiddenWithBias, second, into: &logits, rows: count, columns: classes, shared: hiddenStride)
            for row in 0..<count {
                let offset = row * classes
                let probabilities = PersonalClassifier.softmax(Array(logits[offset..<(offset + classes)]))
                let actual = target[row]
                let weight = 1 / (classCounts[actual] * Float(classes))
                for column in 0..<classes {
                    logits[offset + column] = (probabilities[column] - (column == actual ? 1 : 0)) * weight
                }
            }
            vDSP_mtrans(hiddenWithBias, 1, &transposedHidden, 1, vDSP_Length(hiddenStride), vDSP_Length(count))
            multiply(transposedHidden, logits, into: &secondGradient, rows: hiddenStride, columns: classes, shared: count)
            vDSP_mtrans(second, 1, &transposedSecond, 1, vDSP_Length(classes), vDSP_Length(hiddenCount))
            for index in hidden.indices { hidden[index] = 1 - hidden[index] * hidden[index] }
            var backprop = [Float](repeating: 0, count: hidden.count)
            multiply(logits, transposedSecond, into: &backprop, rows: count, columns: hiddenCount, shared: classes)
            backprop = vDSP.multiply(backprop, hidden)
            multiply(transposedFeatures, backprop, into: &firstGradient, rows: width, columns: hiddenCount, shared: count)
            for i in first.indices { first[i] -= 0.18 * (firstGradient[i] + 0.003 * first[i]) }
            for i in second.indices { second[i] -= 0.18 * (secondGradient[i] + 0.003 * second[i]) }
            if epoch % 6 == 0 { progress(Double(epoch + 1) / Double(epochs)) }
        }
        var model = normalization
        model.kind = .deep
        model.hiddenWeights = (0..<hiddenCount).map { j in (0..<width).map { first[$0 * hiddenCount + j] } }
        model.weights = (0..<classes).map { j in (0..<hiddenStride).map { second[$0 * classes + j] } }
        let report = ModelTrainer.evaluate(heldOut) { model.probabilities($0.features) }
        progress(1)
        guard report.personal.accuracy > baseline.report.personal.accuracy else { return baseline }
        return TrainingResult(model: model, report: report, suggestion: baseline.suggestion)
    }

    private static func multiply(_ left: [Float], _ right: [Float], into result: inout [Float],
                                 rows: Int, columns: Int, shared: Int) {
        vDSP_mmul(left, 1, right, 1, &result, 1, vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(shared))
    }
}
