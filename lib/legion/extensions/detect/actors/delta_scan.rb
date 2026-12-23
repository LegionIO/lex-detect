# frozen_string_literal: true

require 'legion/extensions/detect/helpers/scan_history'
require 'legion/settings/helper'

module Legion
  module Extensions
    module Detect
      module Actor
        class DeltaScan < Legion::Extensions::Actors::Every
          include Legion::Settings::Helper

          def runner_class
            self.class
          end

          def time
            seconds = settings[:delta_interval]
            return seconds if (seconds.is_a?(Integer) || seconds.is_a?(Float)) && seconds.positive? && seconds.to_f.finite?

            raise ArgumentError, 'extensions.detect.delta_interval must be a finite positive number of seconds'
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
            Legion::Extensions::Detect::Helpers::ScanHistory.record(results: results)
          end
        end
      end
    end
  end
end
