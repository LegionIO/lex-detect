# frozen_string_literal: true

require 'legion/extensions/detect/helpers/scan_history'
require 'legion/settings/helper'

module Legion
  module Extensions
    module Detect
      module Actor
        class FullScan < Legion::Extensions::Actors::Once
          include Legion::Settings::Helper

          def runner_class
            self.class
          end

          def delay
            seconds = settings[:full_delay]
            return seconds if (seconds.is_a?(Integer) || seconds.is_a?(Float)) && !seconds.negative? && seconds.to_f.finite?

            raise ArgumentError, 'extensions.detect.full_delay must be a finite nonnegative number of seconds'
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
            Legion::Extensions::Catalog.transition('lex-detect', :running) if defined?(Legion::Extensions::Catalog)
            results
          end
        end
      end
    end
  end
end
