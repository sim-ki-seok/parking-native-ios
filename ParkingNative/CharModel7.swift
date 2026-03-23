import Foundation
import CoreGraphics
import TensorFlowLite

/// 7글자 번호판 문자 인식 모델
/// 입력: NHWC [1, 128, 256, 3] BGR 0-1 정규화
/// 출력: [1, 7, 45, 1] - 7위치 x 45클래스
/// 형식: 12가3456 (숫자2 + 한글1 + 숫자4)
final class CharModel7 {
    static let charTable = [
        // 숫자 (10개: 0-9)
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        // 비사업용 (32개: 10-41)
        "가", "거", "고", "구",
        "나", "너", "노", "누",
        "다", "더", "도", "두",
        "라", "러", "로", "루",
        "마", "머", "모", "무",
        "버", "보", "부",
        "서", "소", "수",
        "어", "오", "우",
        "저", "조", "주",
        // 렌터카 (3개: 42-44)
        "하", "허", "호"
    ]

    private static let maxChars = 7
    private static let numClasses = 45

    private let interpreter: Interpreter

    init() throws {
        guard let modelPath = Bundle.main.path(forResource: "char_7digit", ofType: "tflite", inDirectory: "Models") else {
            throw ModelError.modelNotFound("char_7digit.tflite")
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

        // 출력 형태: [1, 7, 60, 1] → flatten: 7 * 60 = 420
        var result = ""
        for i in 0..<Self.maxChars {
            var maxVal: Float = -10
            var maxIdx = 0

            let range: ClosedRange<Int>
            if i == 2 {
                // 3번째 위치: 한글만 (10~44)
                range = 10...44
            } else {
                // 나머지: 숫자만 (0~9)
                range = 0...9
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
