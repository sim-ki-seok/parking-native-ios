# parking-native-ios

iOS 네이티브 WebView 하이브리드 앱 (TFLite 번호판 인식)

## 요구사항

- Xcode 15.0+
- iOS 16.0+
- CocoaPods
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (프로젝트 파일 재생성 시)

## 설정 및 실행

### 1. CocoaPods 설치 (최초 1회)

```bash
sudo gem install cocoapods
```

또는 Homebrew:

```bash
brew install cocoapods
```

### 2. Pod 설치

```bash
cd parking-native-ios
pod install
```

### 3. 프로젝트 열기

**반드시 `.xcworkspace`로 열어야 합니다** (`.xcodeproj`로 열면 Pod 의존성을 찾지 못함):

```bash
open ParkingNative.xcworkspace
```

### 4. 빌드 및 실행

Xcode에서 실제 디바이스 선택 후 `Cmd + R`로 실행 (카메라 기능은 시뮬레이터 불가)

> **요약**: clone → `pod install` → `.xcworkspace` 열기 → 실행

## Pod 의존성

| Pod | 버전 | 용도 |
|-----|------|------|
| TensorFlowLiteSwift | ~> 2.14 | TFLite 번호판 인식 모델 추론 |
| TensorFlowLiteSwift/Metal | ~> 2.14 | GPU 가속 |

## XcodeGen (프로젝트 파일 재생성)

`project.yml` 수정 후 프로젝트 파일을 재생성해야 할 때:

```bash
xcodegen generate
pod install
```

> **주의**: `xcodegen generate` 후 `Models` 폴더 경로가 `ParkingNative/Models`가 아닌 `Models`로 잡히는 이슈가 있음. `project.pbxproj`에서 `Models` 경로를 `ParkingNative/Models`로 수동 수정 필요.

## TFLite 모델 파일

`ParkingNative/Models/` 디렉토리:

| 파일 | 용도 |
|------|------|
| license_plate_256x192.tflite | YOLOv5 번호판 검출 |
| alignment_v2.tflite | 번호판 코너 정렬 |
| plate_classifier.tflite | 7자리/8자리/사업자 분류 |
| char_7digit.tflite | 7자리 문자 인식 |
| char_8digit.tflite | 8자리 문자 인식 |
| char_business.tflite | 사업자 문자 인식 |
