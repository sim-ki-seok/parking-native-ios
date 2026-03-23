platform :ios, '16.0'
use_frameworks!

target 'ParkingNative' do
  pod 'TensorFlowLiteSwift', '~> 2.14'
  pod 'TensorFlowLiteSwift/Metal', '~> 2.14'
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
    end
  end
end
