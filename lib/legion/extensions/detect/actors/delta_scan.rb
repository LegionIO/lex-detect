# frozen_string_literal: true

require 'legion/extensions/detect/helpers/scan_history'

module Legion
  module Extensions
    module Detect
      module Actor
        class DeltaScan < Legion::Extensions::Actors::Every
          def runner_class
            self.class
          end

          def time
            settings_interval || 300
          end

          def run_now?
            false
          end

          def use_runner?
            false
          end

          def check_subtask?
            false
          end

          def generate_task?
            false
          end

          def action(**)
            results = Legion::Extensions::Detect::Scanner.scan
            Legion::Extensions::Detect::Helpers::ScanHistory.record(results: results, full: false)
          end

          private

          def settings_interval
            return nil unless defined?(Legion::Settings)

            Legion::Settings.dig(:extensions, :'lex-detect', :delta_interval)
          rescue StandardError => _e
            nil
          end
        end
      end
    end
  end
end
