# frozen_string_literal: true

require 'legion/extensions/detect/local_models/result'

module Legion
  module Data
    module Model
      module Local
        module Detect
          class MemoryCheckpoint < Sequel::Model(local_data_connection).Model(:detect_memory_checkpoints)
            include Legion::Logging::Helper
            extend Legion::Data::Model::Local
          end
        end
      end
    end
  end
end
