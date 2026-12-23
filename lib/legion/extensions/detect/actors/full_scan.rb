# frozen_string_literal: true

require 'legion/extensions/detect/helpers/scan_history'

module Legion
  module Extensions
    module Detect
      module Actor
        class FullScan < Legion::Extensions::Actors::Once
          def runner_class
            self.class
          end

          def delay
            2.0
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
            Legion::Extensions::Detect::Helpers::ScanHistory.record(results: results, full: true)
            transition_catalog
            results
          end

          private

          def transition_catalog
            return unless defined?(Legion::Extensions::Catalog)

            Legion::Extensions::Catalog.transition('lex-detect', :running)
          rescue StandardError => _e
            nil
          end
        end
      end
    end
  end
end
