import UIKit

/// 번호판 검출 바운딩 박스를 표시하는 오버레이 뷰
/// Android의 DetectionOverlayView.java 대응
class DetectionOverlayView: UIView {

    private var boxRect: CGRect?
    private var imageWidth: CGFloat = 0
    private var imageHeight: CGFloat = 0

    private let boxPaint: UIColor = .green

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    func setDetectionBox(_ box: CGRect, imageWidth: CGFloat, imageHeight: CGFloat) {
        self.boxRect = box
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        DispatchQueue.main.async { self.setNeedsDisplay() }
    }

    func clearDetectionBox() {
        boxRect = nil
        DispatchQueue.main.async { self.setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              let box = boxRect,
              imageWidth > 0, imageHeight > 0 else { return }

        let viewW = bounds.width
        let viewH = bounds.height

        // 이미지 좌표 → 뷰 좌표 변환 (resizeAspectFill 기준)
        let scaleX = viewW / imageWidth
        let scaleY = viewH / imageHeight
        let scale = max(scaleX, scaleY)

        let offsetX = (viewW - imageWidth * scale) / 2
        let offsetY = (viewH - imageHeight * scale) / 2

        let drawRect = CGRect(
            x: box.origin.x * scale + offsetX,
            y: box.origin.y * scale + offsetY,
            width: box.width * scale,
            height: box.height * scale
        )

        ctx.setStrokeColor(boxPaint.cgColor)
        ctx.setLineWidth(4)
        ctx.stroke(drawRect)
    }
}
