import Foundation
import CoreGraphics
import TensorFlowLite

/// YOLOv5 기반 번호판 검출 모델
/// 입력: NHWC [1, 256, 192, 3] RGB 0-1 정규화
/// 출력: [1, 3024, 6] - xCenter, yCenter, width, height, objConf, classConf
final class DHDetectionModel {
    static let imgHeight = 256
    static let imgWidth = 192
    private static let outputSize = 3024

    private let interpreter: Interpreter

    struct Proposal {
        let x: Float
        let y: Float
        let width: Float
        let height: Float
        let confidence: Float
    }

    init() throws {
        guard let modelPath = Bundle.main.path(forResource: "license_plate_256x192", ofType: "tflite", inDirectory: "Models") else {
            throw ModelError.modelNotFound("license_plate_256x192.tflite")
        }

        var options = Interpreter.Options()
        options.threadCount = 4

        interpreter = try Interpreter(modelPath: modelPath, options: options)
        try interpreter.allocateTensors()

        let inputShape = try interpreter.input(at: 0).shape
        let outputShape = try interpreter.output(at: 0).shape
        print("[DHDetectionModel] Input shape: \(inputShape)")
        print("[DHDetectionModel] Output shape: \(outputShape)")
    }

    func getProposal(image: CGImage) throws -> Proposal {
        guard let floatData = ImageProcessor.toNHWC_RGB(cgImage: image) else {
            throw ModelError.preprocessingFailed
        }

        let inputData = Data(bytes: floatData, count: floatData.count * MemoryLayout<Float>.size)
        try interpreter.copy(inputData, toInputAt: 0)
        try interpreter.invoke()

        let outputTensor = try interpreter.output(at: 0)
        let outputData = outputTensor.data
        let outputFloats: [Float] = outputData.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: Float.self))
        }

        // 최대 신뢰도 검출 찾기
        var maxConf: Float = 0
        var bestIdx = 0

        for i in 0..<Self.outputSize {
            let offset = i * 6
            let objConf = outputFloats[offset + 4]
            let classConf = outputFloats[offset + 5]
            let conf = objConf * classConf
            if conf > maxConf {
                maxConf = conf
                bestIdx = i
            }
        }

        let offset = bestIdx * 6
        let xCenter = min(max(outputFloats[offset], 0), 1)
        let yCenter = min(max(outputFloats[offset + 1], 0), 1)
        let width = min(max(outputFloats[offset + 2], 0), 1)
        let height = min(max(outputFloats[offset + 3], 0), 1)

        return Proposal(x: xCenter, y: yCenter, width: width, height: height, confidence: maxConf)
    }
}

enum ModelError: Error {
    case modelNotFound(String)
    case preprocessingFailed
    case inferenceFailed
}
