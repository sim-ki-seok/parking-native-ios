import Foundation
import CoreGraphics
import TensorFlowLite

/// 7자리/8자리/사업자 번호판 분류 모델
/// MobileNetV2 기반, 입력: NCHW [1, 3, 128, 256] RGB ImageNet 정규화
/// 출력: [1, 3] - 3클래스 (0=7자리, 1=8자리, 2=사업자)
final class PlateClassifier {
    static let class7Digit = 0
    static let class8Digit = 1
    static let classBusiness = 2

    private let interpreter: Interpreter

    init() throws {
        guard let modelPath = Bundle.main.path(forResource: "plate_classifier", ofType: "tflite", inDirectory: "Models") else {
            throw ModelError.modelNotFound("plate_classifier.tflite")
        }

        var options = Interpreter.Options()
        options.threadCount = 4

        interpreter = try Interpreter(modelPath: modelPath, options: options)
        try interpreter.allocateTensors()
    }

    func classifyWithConfidence(image: CGImage) throws -> (Float, Float) {
        guard let floatData = ImageProcessor.toNCHW_RGB_ImageNet(cgImage: image) else {
            throw ModelError.preprocessingFailed
        }

        let inputData = Data(bytes: floatData, count: floatData.count * MemoryLayout<Float>.size)
        try interpreter.copy(inputData, toInputAt: 0)
        try interpreter.invoke()

        let outputTensor = try interpreter.output(at: 0)
        let output: [Float] = outputTensor.data.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: Float.self))
        }

        // Softmax
        let exps = output.map { exp($0) }
        let sum = exps.reduce(0, +)
        let probs = exps.map { $0 / sum }

        // 최대 확률 클래스
        var maxIdx = 0
        for i in 1..<probs.count {
            if probs[i] > probs[maxIdx] { maxIdx = i }
        }

        return (Float(maxIdx), probs[maxIdx])
    }
}
