Pod::Spec.new do |s|
  s.name             = 'AceStepNative'
  s.version          = '0.1.0'
  s.summary          = 'ACE-Step GGUF native inference bridge'
  s.description      = 'ACE-Step GGUF on-device inference and hardware probe bridge.'
  s.homepage         = 'https://github.com/ghitatruongle/HUE-HERITAGE-MUSIC'
  s.license          = { :type => 'MIT' }
  s.author           = { 'GHM' => 'dev@example.com' }
  s.source           = { :path => '.' }

  s.ios.deployment_target = '16.0'
  s.osx.deployment_target = '12.0'
  s.swift_version = '5.0'
  s.static_framework = true

  s.source_files = 'Sources/Shared/**/*.{h,m,swift}'
  s.public_header_files = 'Sources/Shared/AceStepBridgeWrapper.h'

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'

  xcframework_path = File.join(__dir__, 'AceStepCore.xcframework')
  if File.exist?(xcframework_path)
    s.vendored_frameworks = 'AceStepCore.xcframework'
    s.pod_target_xcconfig = {
      'DEFINES_MODULE' => 'YES',
      'HEADER_SEARCH_PATHS' => '$(inherited) "$(PODS_TARGET_SRCROOT)/bridge"',
      'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) ACESTEP_NATIVE_AVAILABLE=1',
      'SWIFT_ACTIVE_COMPILATION_CONDITIONS' => '$(inherited) ACESTEP_NATIVE_AVAILABLE'
    }
  else
    s.pod_target_xcconfig = {
      'DEFINES_MODULE' => 'YES'
    }
  end

  s.frameworks = 'Metal', 'Accelerate', 'Foundation', 'AudioToolbox'
  s.libraries = 'c++'
end
