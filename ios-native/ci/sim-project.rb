# Arma un proyecto de Xcode con la app y la extensión, igual que las arma
# xtool, para abrirla en el iPhone simulado de la Mac de GitHub.
require 'xcodeproj'
include Xcodeproj::Project::Object

root = File.expand_path('..', __dir__)
dir = File.join(root, 'sim')
Dir.mkdir(dir) unless Dir.exist?(dir)
File.write(File.join(dir, 'stub.c'), "// vacío\n")
proj = Xcodeproj::Project.new(File.join(dir, 'Sim.xcodeproj'))
pkg = proj.new(XCLocalSwiftPackageReference)
pkg.relative_path = '..'
proj.root_object.package_references << pkg
stub = proj.new_file('stub.c')

make = lambda do |type, name, product, bundle, info, ents|
  t = proj.new_target(type, name, :ios, '17.0')
  t.source_build_phase.add_file_reference(stub)
  dep = proj.new(XCSwiftPackageProductDependency)
  dep.product_name = product
  t.package_product_dependencies << dep
  bf = proj.new(PBXBuildFile)
  bf.product_ref = dep
  t.frameworks_build_phase.files << bf
  t.build_configurations.each do |c|
    c.build_settings.merge!(
      'PRODUCT_BUNDLE_IDENTIFIER' => bundle, 'INFOPLIST_FILE' => File.join('..', info),
      'GENERATE_INFOPLIST_FILE' => 'YES', 'PRODUCT_NAME' => name,
      # Firma de mentira: sin ella el simulador no les da la carpeta compartida a los widgets.
      'CODE_SIGN_ENTITLEMENTS' => File.join('..', ents), 'CODE_SIGN_IDENTITY' => '-', 'CODE_SIGN_STYLE' => 'Manual',
      'TARGETED_DEVICE_FAMILY' => '1',
      'MARKETING_VERSION' => '1.0', 'CURRENT_PROJECT_VERSION' => '1', 'SWIFT_VERSION' => '5.0',
      'ASSETCATALOG_COMPILER_APPICON_NAME' => '')
  end
  t
end
app = make.call(:application, 'GymTrackSim', 'GymTrackNative', 'com.rsantiago21.gymtrack.nativo', 'Info.plist', 'GymTrack.entitlements')
ext = make.call(:app_extension, 'GymTrackWidgetsSim', 'GymTrackWidgets', 'com.rsantiago21.gymtrack.nativo.GymTrackWidgets', 'Widgets-Info.plist', 'Widgets.entitlements')
# Los mismos recursos que copia xtool a la raíz de la app.
%w[ejercicios voz Arranque/Assets.car].each do |f|
  next unless File.exist?(File.join(root, f))
  ref = proj.main_group.new_reference("../#{f}")
  ref.last_known_file_type = %w[ejercicios voz].include?(f) ? 'folder' : 'file'
  app.resources_build_phase.add_file_reference(ref)
end
# La lista de botones de la pantalla bloqueada: la misma que copia xtool, no la
# que arma Xcode, para probar la app tal como queda en el iPhone.
lista = proj.main_group.new_reference('../AppIntents/Metadata.appintents')
lista.last_known_file_type = 'folder'
[app, ext].each do |t|
  t.resources_build_phase.add_file_reference(lista)
  t.build_configurations.each { |c| c.build_settings['ENABLE_APP_INTENTS_METADATA_GENERATION'] = 'NO' }
end
app.add_dependency(ext)
embed = app.new_copy_files_build_phase('Embed App Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(ext.product_reference)
# Las pruebas que tocan la app (Recorrido.swift).
ui = proj.new_target(:ui_test_bundle, 'GymTrackUI', :ios, '17.0')
ui.source_build_phase.add_file_reference(proj.new_file('../ci/Recorrido.swift'))
ui.add_dependency(app)
ui.build_configurations.each do |c|
  c.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => 'com.rsantiago21.gymtrack.pruebas', 'GENERATE_INFOPLIST_FILE' => 'YES',
    'PRODUCT_NAME' => 'GymTrackUI', 'TEST_TARGET_NAME' => 'GymTrackSim', 'SWIFT_VERSION' => '5.0', 'CODE_SIGN_IDENTITY' => '-', 'CODE_SIGN_STYLE' => 'Manual', 'TARGETED_DEVICE_FAMILY' => '1')
end
proj.save
scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, ui, launch_target: true)
scheme.save_as(proj.path, 'GymTrackSim')
