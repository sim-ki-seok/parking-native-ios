import CoreVideo
import CoreGraphics

/// TFLite 5단계 번호판 인식 파이프라인
/// Android의 PlateRecognitionPipeline.java 대응
///
/// 1. Detection (YOLOv5) → 번호판 위치
/// 2. Alignment → 4개 코너 좌표
/// 3. Perspective transform → 정면 보정
/// 4. Classification → 7자리/8자리/사업자 분류
/// 5. Character recognition → 문자 인식
final class PlateRecognitionPipeline {

    struct ProcessResult {
        let text: String
        let fps: String
    }

    private let detectionModel: DHDetectionModel
    private let alignmentModel: AlignmentModel
    private let plateClassifier: PlateClassifier
    private let charModel7: CharModel7
    private let charModel8: CharModel8
    private let charModelBusiness: CharModelBusiness

    init() throws {
        detectionModel = try DHDetectionModel()
        alignmentModel = try AlignmentModel()
        plateClassifier = try PlateClassifier()
        charModel7 = try CharModel7()
        charModel8 = try CharModel8()
        charModelBusiness = try CharModelBusiness()
    }

    /// 1단계만: 번호판 검출 박스 반환 (OCR 없이)
    func detectBoxOnly(pixelBuffer: CVPixelBuffer, imageWidth: CGFloat, imageHeight: CGFloat) -> CGRect? {
        guard let detImage = ImageProcessor.resize(
            pixelBuffer: pixelBuffer,
            width: DHDetectionModel.imgWidth,
            height: DHDetectionModel.imgHeight
        ) else { return nil }

        guard let proposal = try? detectionModel.getProposal(image: detImage),
              proposal.confidence >= 0.7 else { return nil }

        let w = imageWidth
        let h = imageHeight
        let wPad = 0.01 * w
        let hPad = 0.01 * h

        let pt1X = max(0, w * CGFloat(proposal.x - 0.5 * proposal.width) - wPad)
        let pt1Y = max(0, h * CGFloat(proposal.y - 0.5 * proposal.height) - hPad)
        let pt3X = min(w, w * CGFloat(proposal.x + 0.5 * proposal.width) + wPad)
        let pt3Y = min(h, h * CGFloat(proposal.y + 0.5 * proposal.height) + hPad)

        let bw = pt3X - pt1X
        let bh = pt3Y - pt1Y
        guard bw > 0, bh > 0 else { return nil }

        return CGRect(x: pt1X, y: pt1Y, width: bw, height: bh)
    }

    /// 전체 파이프라인: 검출 → 정렬 → 분류 → 문자 인식
    func processImage(pixelBuffer: CVPixelBuffer, box: CGRect) -> ProcessResult? {
        let start = CFAbsoluteTimeGetCurrent()

        // Crop & resize for alignment (128x128)
        guard let alignImage = ImageProcessor.cropAndResize(
            pixelBuffer: pixelBuffer,
            cropRect: box,
            targetWidth: 128,
            targetHeight: 128
        ) else { return nil }

        // Alignment
        guard let coords = try? alignmentModel.getCoordinate(image: alignImage) else { return nil }
        var newCoords = [Float](repeating: 0, count: 8)
        for i in 0..<8 {
            newCoords[i] = 1.0 / (1.0 + exp(-coords[i])) * 128
        }

        // Perspective transform (256x128)
        guard let charImage = ImageProcessor.warpPerspective(
            image: alignImage,
            srcPoints: newCoords,
            outputWidth: 256,
            outputHeight: 128
        ) else { return nil }

        // Classification
        guard let classResult = try? plateClassifier.classifyWithConfidence(image: charImage) else { return nil }
        let plateType = Int(classResult.0)

        // Character recognition
        let result: String
        switch plateType {
        case PlateClassifier.class7Digit:
            guard let text = try? charModel7.getString(image: charImage) else { return nil }
            result = text
        case PlateClassifier.class8Digit:
            guard let text = try? charModel8.getString(image: charImage) else { return nil }
            result = text
        case PlateClassifier.classBusiness:
            guard let text = try? charModelBusiness.getString(image: charImage) else { return nil }
            result = text
        default:
            guard let text = try? charModel7.getString(image: charImage) else { return nil }
            result = text
        }

        let end = CFAbsoluteTimeGetCurrent()
        let fps = round((1.0 / (end - start)) * 100.0) / 100.0

        return ProcessResult(text: result, fps: "\(fps)")
    }
}
