require_relative "../fastlane/lib/build_support"

# Checks everything about a delivery that can be checked without secrets:
#   bundle exec ruby ci/preflight.rb "Stepic Release" 1.221 450
# Version and build number are typed by hand to catch a wrong commit. The lane
# checks later that App Store Connect does not have the build yet.
module Preflight
  CONFIGURATIONS = {
    "Stepic Production" => "Production Release",
    "Stepic Release" => "Release Release",
  }.freeze
  TARGETS = %w[Stepic StickerPackExtension StepicWidgetExtension].freeze

  module_function

  def check!(root, scheme, version, build)
    plan = BuildSupport::Plan.new(
      project_path: File.join(root, "Stepic.xcodeproj"),
      scheme: scheme,
      schemes: CONFIGURATIONS.transform_values { TARGETS },
      configurations: CONFIGURATIONS,
    )
    plan.validate_app_store_version!
    if [plan.version, plan.build_number] != [version, build]
      raise BuildSupport::Error, "#{scheme} in this commit is #{plan.version} (#{plan.build_number}), not #{version} (#{build})"
    end

    BuildSupport.read_release_notes(File.join(root, "fastlane/release-notes.txt"))
    plan
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    plan = Preflight.check!(File.expand_path("..", __dir__), *ARGV.values_at(0, 1, 2))
    puts "#{plan.scheme} #{plan.version} (#{plan.build_number}) is ready for the delivery"
  rescue BuildSupport::Error => e
    abort("::error::#{e.message}")
  end
end
