# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Detect
      def self.default_settings(**)
        { memory_traces: true }
      end
    end
  end
end

Legion::Settings.get.load_module_settings(extensions: { detect: Legion::Extensions::Detect.default_settings })
