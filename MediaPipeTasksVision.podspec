Pod::Spec.new do |s|
  s.name             = 'MediaPipeTasksVision'
  s.version          = '1.0.0'
  s.summary          = 'MediaPipe Tasks Vision Framework (Custom 1.0.0)'
  s.homepage         = 'https://github.com/sieutotu/mediapipe'
  s.license          = { :type => 'Apache 2.0' }
  s.author           = { 'MediaPipe' => 'mediapipe@google.com' }
  s.platform         = :ios, '15.0'
  s.source           = { :git => 'https://github.com/sieutotu/mediapipe.git', :branch => 'sieutt/mediapipe_ios_ffi' }
  s.vendored_frameworks = 'Frameworks/MediaPipeTasksVision.xcframework'
  s.libraries        = 'c++'
end
