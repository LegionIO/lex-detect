# frozen_string_literal: true

require 'legion/logging'
require 'legion/settings'
require 'legion/extensions/detect/version'
require 'legion/extensions/detect/catalog'
require 'legion/extensions/detect/scanner'
require 'legion/extensions/detect/installer'
require 'legion/extensions/detect/formatters'
require_relative 'detect/runners/task_observer'
require_relative 'detect/runners/cancel_task'

module Legion
  module Extensions
    module Detect
      extend Legion::Logging::Helper
      extend Legion::Settings::Helper
      extend Legion::Extensions::Core if Legion::Extensions.const_defined?(:Core, false)

      class << self
        def default_settings(**)
          { enabled: true, full_delay: 2.0, delta_interval: 300, memory_traces: true }
        end

        def data_required?
          false
        end

        def remote_invocable?
          false
        end

        def scan
          Scanner.scan
        end

        def missing
          results = scan
          results.each_with_object([]) do |detection, gems|
            detection[:installed].each do |gem_name, installed|
              gems << gem_name unless installed || gems.include?(gem_name)
            end
          end
        end

        def install_missing!(dry_run: false)
          Installer.install(missing, dry_run: dry_run)
        end

        def catalog
          CATALOG
        end

        def format_results(format: :json, detections: nil)
          results = detections || scan
          Formatters.format(results, format: format)
        end
      end

      if defined?(Legion::Extensions::Actors)
        require_relative 'detect/actors/full_scan'
        require_relative 'detect/actors/delta_scan'
        require_relative 'detect/actors/observer_tick'
      end

      if defined?(Legion::Data::Local)
        Legion::Data::Local.register_migrations(
          name: :detect,
          path: File.join(__dir__, 'detect', 'local_migrations')
        )
      end
    end
  end
end
