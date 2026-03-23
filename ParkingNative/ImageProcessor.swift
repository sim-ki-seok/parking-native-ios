import CoreImage
import CoreGraphics
import Accelerate
import UIKit

enum ImageProcessor {

    // sRGB 색공간 (모든 모델이 sRGB 기준으로 학습됨)
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    // CIContext 재사용 (매 프레임마다 생성하지 않음)
    private static let sharedCIContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
    ])

    // MARK: - CVPixelBuffer → CGImage

    static func cgImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        return sharedCIContext.createCGImage(ciImage, from: ciImage.extent,
                                             format: .RGBA8,
                                             colorSpace: sRGBColorSpace)
    }

    // MARK: - Resize

    static func resize(pixelBuffer: CVPixelBuffer, width: Int, height: Int) -> CGImage? {
        guard let cgImage = cgImage(from: pixelBuffer) else { return nil }
        return resize(cgImage: cgImage, width: width, height: height)
    }

    static func resize(cgImage: CGImage, width: Int, height: Int) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: sRGBColorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    // MARK: - Crop and Resize

    static func cropAndResize(pixelBuffer: CVPixelBuffer, cropRect: CGRect, targetWidth: Int, targetHeight: Int) -> CGImage? {
        guard let cgImage = cgImage(from: pixelBuffer) else { return nil }
        return cropAndResize(cgImage: cgImage, cropRect: cropRect, targetWidth: targetWidth, targetHeight: targetHeight)
    }

    static func cropAndResize(cgImage: CGImage, cropRect: CGRect, targetWidth: Int, targetHeight: Int) -> CGImage? {
        guard let cropped = cgImage.cropping(to: cropRect) else { return nil }
        return resize(cgImage: cropped, width: targetWidth, height: targetHeight)
    }

    // MARK: - Perspective Transform

    static func warpPerspective(image: CGImage, srcPoints: [Float], outputWidth: Int, outputHeight: Int) -> CGImage? {
        let ciImage = CIImage(cgImage: image)

        // srcPoints: [x0,y0, x1,y1, x2,y2, x3,y3]
        // Core Image의 좌표계는 좌하단이 원점이므로 y 좌표를 뒤집어야 함
        let imageHeight = CGFloat(image.height)

        let topLeft = CIVector(x: CGFloat(srcPoints[0]), y: imageHeight - CGFloat(srcPoints[1]))
        let topRight = CIVector(x: CGFloat(srcPoints[2]), y: imageHeight - CGFloat(srcPoints[3]))
        let bottomRight = CIVector(x: CGFloat(srcPoints[4]), y: imageHeight - CGFloat(srcPoints[5]))
        let bottomLeft = CIVector(x: CGFloat(srcPoints[6]), y: imageHeight - CGFloat(srcPoints[7]))

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(topLeft, forKey: "inputTopLeft")
        filter.setValue(topRight, forKey: "inputTopRight")
        filter.setValue(bottomRight, forKey: "inputBottomRight")
        filter.setValue(bottomLeft, forKey: "inputBottomLeft")

        guard let outputImage = filter.outputImage else { return nil }

        // 출력 크기로 리사이즈
        let scaleX = CGFloat(outputWidth) / outputImage.extent.width
        let scaleY = CGFloat(outputHeight) / outputImage.extent.height
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        return sharedCIContext.createCGImage(scaled, from: CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight),
                                             format: .RGBA8,
                                             colorSpace: sRGBColorSpace)
    }

    // MARK: - Pixel Data Extraction

    /// CGImage에서 RGBA 픽셀 데이터를 추출합니다 (sRGB 색공간).
    static func getPixelData(from cgImage: CGImage) -> [UInt8]? {
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var pixelData = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let context = CGContext(
            data: &pixelData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: sRGBColorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue // RGBX (알파 무시)
        ) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelData
    }

    // MARK: - Model Input Conversion

    /// NHWC RGB 형식의 float 배열로 변환 (0-1 정규화)
    static func toNHWC_RGB(cgImage: CGImage) -> [Float]? {
        guard let pixels = getPixelData(from: cgImage) else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var result = [Float](repeating: 0, count: height * width * 3)
        var idx = 0
        for y in 0..<height {
            for x in 0..<width {
                let pixelIdx = (y * width + x) * 4
                result[idx] = Float(pixels[pixelIdx]) / 255.0     // R
                result[idx + 1] = Float(pixels[pixelIdx + 1]) / 255.0 // G
                result[idx + 2] = Float(pixels[pixelIdx + 2]) / 255.0 // B
                idx += 3
            }
        }
        return result
    }

    /// NHWC BGR 형식의 float 배열로 변환 (0-1 정규화)
    static func toNHWC_BGR(cgImage: CGImage) -> [Float]? {
        guard let pixels = getPixelData(from: cgImage) else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var result = [Float](repeating: 0, count: height * width * 3)
        var idx = 0
        for y in 0..<height {
            for x in 0..<width {
                let pixelIdx = (y * width + x) * 4
                result[idx] = Float(pixels[pixelIdx + 2]) / 255.0 // B
                result[idx + 1] = Float(pixels[pixelIdx + 1]) / 255.0 // G
                result[idx + 2] = Float(pixels[pixelIdx]) / 255.0     // R
                idx += 3
            }
        }
        return result
    }

    /// NCHW RGB 형식의 float 배열로 변환 (0-1 정규화)
    static func toNCHW_RGB(cgImage: CGImage) -> [Float]? {
        guard let pixels = getPixelData(from: cgImage) else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        let planeSize = height * width
        var result = [Float](repeating: 0, count: planeSize * 3)

        for y in 0..<height {
            for x in 0..<width {
                let pixelIdx = (y * width + x) * 4
                let spatialIdx = y * width + x
                result[spatialIdx] = Float(pixels[pixelIdx]) / 255.0                     // R
                result[planeSize + spatialIdx] = Float(pixels[pixelIdx + 1]) / 255.0     // G
                result[2 * planeSize + spatialIdx] = Float(pixels[pixelIdx + 2]) / 255.0 // B
            }
        }
        return result
    }

    /// NCHW RGB 형식 + ImageNet 정규화
    static func toNCHW_RGB_ImageNet(cgImage: CGImage) -> [Float]? {
        guard let pixels = getPixelData(from: cgImage) else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        let planeSize = height * width
        var result = [Float](repeating: 0, count: planeSize * 3)

        let mean: [Float] = [0.485, 0.456, 0.406]
        let std: [Float] = [0.229, 0.224, 0.225]

        for y in 0..<height {
            for x in 0..<width {
                let pixelIdx = (y * width + x) * 4
                let spatialIdx = y * width + x
                result[spatialIdx] = (Float(pixels[pixelIdx]) / 255.0 - mean[0]) / std[0]                     // R
                result[planeSize + spatialIdx] = (Float(pixels[pixelIdx + 1]) / 255.0 - mean[1]) / std[1]     // G
                result[2 * planeSize + spatialIdx] = (Float(pixels[pixelIdx + 2]) / 255.0 - mean[2]) / std[2] // B
            }
        }
        return result
    }

    // MARK: - CGImage → UIImage

    static func cgImageToUIImage(_ cgImage: CGImage) -> UIImage {
        UIImage(cgImage: cgImage)
    }
}
