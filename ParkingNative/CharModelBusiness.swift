import Foundation
import CoreGraphics
import TensorFlowLite

/// 사업자 번호판 문자 인식 모델
/// 입력: NHWC [1, 128, 256, 3] BGR 0-1 정규화
/// 출력: [1, 8, 32, 1] - 8위치 x 32클래스
/// 형식: [지역] + 12아3456
final class CharModelBusiness {
    static let charTable = [
        // 숫자 (10개: 0-9)
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        // 한글 (5개: 10-14)
        "아", "바", "사", "자", "배",
        // 지역 (17개: 15-31)
        "서울", "부산", "대구", "인천", "광주", "대전", "울산",
        "세종", "경기", "강원", "충북", "충남",
        "전북", "전남", "경북", "경남", "제주"
    ]

    private static let maxChars = 8
    private static let numClasses = 32

    private let interpreter: Interpreter

    init() throws {
        guard let modelPath = Bundle.main.path(forResource: "char_business", ofType: "tflite", inDirectory: "Models") else {
            throw ModelError.modelNotFound("char_business.tflite")
        }

        var options = Interpreter.Options()
        options.threadCount = 4

        interpreter = try Interpreter(modelPath: modelPath, options: options)
        try interpreter.allocateTensors()
    }

    func getString(image: CGImage) throws -> String {
        guard let floatData = ImageProcessor.toNHWC_BGR(cgImage: image) else {
            throw ModelError.preprocessingFailed
        }

        let inputData = Data(bytes: floatData, count: floatData.count * MemoryLayout<Float>.size)
        try interpreter.copy(inputData, toInputAt: 0)
        try interpreter.invoke()

        let outputTensor = try interpreter.output(at: 0)
        let output: [Float] = outputTensor.data.withUnsafeBytes { buffer in
            Array(buffer.bindMemory(to: Float.self))
        }

        var result = ""
        for i in 0..<Self.maxChars {
            var maxVal: Float = -.greatestFiniteMagnitude
            var maxIdx = 0

            let range: ClosedRange<Int>
            switch i {
            case 0:
                range = 15...31  // 지역
            case 1, 2:
                range = 0...9    // 숫자
            case 3:
                range = 10...14  // 한글
            default:
                range = 0...9    // 숫자
            }

            for j in range {
                let idx = i * Self.numClasses + j
                if output[idx] > maxVal {
                    maxVal = output[idx]
                    maxIdx = j
                }
            }
            result += Self.charTable[maxIdx]
        }

        return result
    }
}
