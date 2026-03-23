import Foundation
import CoreGraphics
import TensorFlowLite

/// 코너 포인트 회귀 모델 (Perspective 보정용)
/// 입력: NCHW [1, 3, 128, 128] RGB 0-1 정규화
/// 출력: [1, 8] - 4개 코너의 x,y 좌표
final class AlignmentModel {
    private let interpreter: Interpreter

    init() throws {
        guard let modelPath = Bundle.main.path(forResource: "alignment_v2", ofType: "tflite", inDirectory: "Models") else {
            throw ModelError.modelNotFound("alignment_v2.tflite")
        }

        var options = Interpreter.Options()
        options.threadCount = 4

        interpreter = try Interpreter(modelPath: modelPath, options: options)
        try interpreter.allocateTensors()
    }

    func getCoordinate(image: CGImage) throws -> [Float] {
        guard let floatData = ImageProcessor.toNCHW_RGB(cgImage: image) else {
            throw ModelError.preprocessingFailed
        }

        let inputData = Data(bytes: floatData, count: floatData.count * MemoryLayout<Float>.size)
        try interpreter.copy(inputData, toInputAt: 0)
        try interpreter.invoke()

        let outputTensor = try interpreter.output(at: 0)
        let result: [Float] = outputTensor.data.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: Float.self))
        }

        return result
    }
}
