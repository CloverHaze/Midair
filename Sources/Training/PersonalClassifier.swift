import Foundation
import Accelerate

struct PersonalClassifier: Codable, Sendable, Equatable {
    enum Kind: String, Codable { case logistic, knn, deep }

    var kind: Kind
    var center: [Float]
    var scale: [Float]
    var weights: [[Float]]
    var labels: [TrainingLabel]
    var hiddenWeights: [[Float]]? = nil

    static func vector(_ features: HandFeatures) -> [Float] {
        features.vector + [1]
    }

    func probabilities(_ features: HandFeatures) -> [Float] {
        let input = normalize(features)
        if kind == .knn {
            var votes = [Float](repeating: 0, count: TrainingLabel.allCases.count)
            let nearest = weights.indices.map { index in
                let distance = vDSP.sumOfSquares(vDSP.subtract(input, weights[index]))
                return (index, distance)
            }.sorted { $0.1 < $1.1 }.prefix(5)
            for (index, distance) in nearest { votes[labels[index].index] += 1 / (0.05 + distance) }
            let total = vDSP.sum(votes)
            return votes.map { $0 / total }
        }
        let output = hiddenWeights.map { layer in layer.map { tanh(vDSP.dot($0, input)) } + [1] } ?? input
        return Self.softmax(weights.map { vDSP.dot($0, output) })
    }

    func normalize(_ features: HandFeatures) -> [Float] {
        vDSP.multiply(vDSP.subtract(Self.vector(features), center), scale)
    }

    static func softmax(_ logits: [Float]) -> [Float] {
        let peak = logits.max() ?? 0
        let values = logits.map { exp($0 - peak) }
        let sum = vDSP.sum(values)
        return values.map { $0 / sum }
    }

    static func normalization(for rows: [TrainingRow]) -> Self {
        let vectors = rows.map { vector($0.features) }
        let width = vectors[0].count
        var center = [Float](repeating: 0, count: width)
        var scale = center
        for i in 0..<(width - 1) {
            let column = vectors.map { $0[i] }
            center[i] = vDSP.mean(column)
            let variance = vDSP.meanSquare(vDSP.add(-center[i], column))
            scale[i] = 1 / max(0.05, sqrt(variance))
        }
        scale[width - 1] = 1
        return Self(kind: .logistic, center: center, scale: scale, weights: [], labels: [])
    }

    static func fit(_ rows: [TrainingRow]) -> Self {
        var model = normalization(for: rows)
        let inputs = rows.map { model.normalize($0.features) }
        let width = model.center.count
        let labels = rows.map(\.label)
        if TrainingLabel.allCases.contains(where: { label in labels.filter { $0 == label }.count < 16 }) {
            model.kind = .knn
            model.weights = inputs
            model.labels = labels
            return model
        }

        let classes = TrainingLabel.allCases.count
        let matrix = inputs.flatMap { $0 }
        let count = inputs.count
        var transposed = [Float](repeating: 0, count: matrix.count)
        vDSP_mtrans(matrix, 1, &transposed, 1, vDSP_Length(width), vDSP_Length(count))
        var weights = [Float](repeating: 0, count: width * classes)
        var predictions = [Float](repeating: 0, count: count * classes)
        var gradients = weights
        let counts = TrainingLabel.allCases.map { label in Float(labels.filter { $0 == label }.count) }
        for _ in 0..<80 {
            vDSP_mmul(matrix, 1, weights, 1, &predictions, 1, vDSP_Length(count), vDSP_Length(classes), vDSP_Length(width))
            for i in 0..<count {
                let offset = i * classes
                let probabilities = softmax(Array(predictions[offset..<(offset + classes)]))
                let target = labels[i].index
                for j in 0..<classes {
                    predictions[offset + j] = (probabilities[j] - (j == target ? 1 : 0)) / (counts[target] * Float(classes))
                }
            }
            vDSP_mmul(transposed, 1, predictions, 1, &gradients, 1, vDSP_Length(width), vDSP_Length(classes), vDSP_Length(count))
            for i in weights.indices { weights[i] -= 0.18 * (gradients[i] + 0.005 * weights[i]) }
        }
        model.weights = (0..<classes).map { j in (0..<width).map { i in weights[i * classes + j] } }
        return model
    }
}

enum ClassifierBlender {
    static func permitsPinchStart(probabilities: [Float]?, influence: Float) -> Bool {
        guard let probabilities, probabilities.count == TrainingLabel.allCases.count,
              probabilities[TrainingLabel.none.index] >= 0.70 else { return true }
        return probabilities[TrainingLabel.none.index] * influence < 0.35
    }

    static func blend(rules: GestureScores, probabilities: [Float]?, influence: Float) -> GestureScores {
        guard influence > 0, let probabilities, probabilities.count == TrainingLabel.allCases.count,
              probabilities.max() ?? 0 >= 0.70 else { return rules }
        var result = GestureScores()
        for kind in GestureKind.allCases {
            let rule = rules[kind]
            let personal = rule >= 0.45 || kind == .pinch ? probabilities[kind.index] : 0
            result[kind] = (1 - influence) * rule + influence * personal
        }
        return result
    }
}
