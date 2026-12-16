Pod::Spec.new do |s|
  s.name = 'FnP2pCore'
  s.version = '0.1.0'
  s.summary = 'Independent FN P2P transport built from FeiNiuMusicP2PCore.'
  s.homepage = 'https://github.com/kuilei0926/FeiNiuMusic'
  s.license = { :type => 'Private' }
  s.author = 'FeiNiuMusic contributors'
  s.source = { :path => '.' }
  s.platform = :ios, '15.0'
  s.vendored_frameworks = 'Fnp2p.xcframework'
  s.static_framework = true
  s.module_name = 'Fnp2p'
end
