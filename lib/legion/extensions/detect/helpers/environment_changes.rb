# frozen_string_literal: true

require 'legion/logging'
require 'legion/settings'
require 'legion/extensions/detect/catalog'
require 'legion/data/helper'
require 'legion/json/helper'

module Legion
  module Extensions
    module Detect
      module Helpers
        module EnvironmentChanges
          extend Legion::Data::Helper
          extend Legion::JSON::Helper
          extend Legion::Logging::Helper
          extend Legion::Settings::Helper

          # Memory is an optional host plugin. Older clients can accept and
          # ignore agent_id, so require the live binding before any write.
          def self.record(database:, results:, **)
            return unless settings[:memory_traces] == true && settings[:enabled] == true
            return unless defined?(Legion::Extensions::Agentic::Memory::Trace.bound_agent_id)
            return unless defined?(Legion::Extensions::Agentic::Memory::Trace::Client)
            return if Legion::Extensions::Agentic::Memory.settings[:enabled] == false

            agent_id = Legion::Extensions::Agentic::Memory::Trace.bound_agent_id
            return unless agent_id

            inventory = project(results: results)
            return unless inventory

            require 'legion/extensions/detect/local_models/memory_checkpoint'
            checkpoints = Legion::Data::Model::Local::Detect::MemoryCheckpoint.on(database: database)
            # One local trace and its checkpoint commit together. A refused
            # write leaves the scan intact and the same change eligible again.
            database.transaction(savepoint: true) do
              prior = checkpoints.first(partition_id: agent_id)
              payload = changes(inventory: inventory, prior: prior)
              next unless payload

              unless deliver(database: database, agent_id: agent_id, payload: payload)
                log.warn('Environment notification deferred because local Memory did not confirm delivery')
                raise Sequel::Rollback
              end
              fields = { inventory: json_dump(inventory), revision: payload[:revision], updated_at: Time.now }
              checkpoints.insert_conflict(target: :partition_id, update: fields).insert(fields.merge(partition_id: agent_id))
            end
          rescue Sequel::Error, Legion::JSON::ParseError, IOError, SystemCallError => e
            handle_exception(e, level: :warn, operation: :record_environment_change)
          end

          # Construct every label from the catalog. Never copy signal strings,
          # paths, environment data or additional fields from a scan.
          def self.project(results:)
            entries = results.to_h { |row| [row[:name], row] }
            flags = [true, false]
            inventory = Legion::Extensions::Detect::CATALOG.filter_map do |rule|
              item = entries[rule[:name]]
              next unless item

              extensions = rule[:extensions]
              next unless item[:extensions] == extensions && item[:installed].is_a?(Hash)
              next unless extensions.all? { |name| flags.include?(item[:installed][name]) }

              { name: rule[:name], extensions: extensions, installed: extensions.select { |name| item[:installed][name] } }
            end
            inventory if inventory.size == results.size
          end

          def self.changes(inventory:, prior:)
            previous = prior ? json_load(prior[:inventory]) : []
            before = previous.to_h { |item| [item[:name], item] }
            added, changed = inventory.reject { |item| before[item[:name]] == item }.partition { |item| !before.key?(item[:name]) }
            removed = before.keys - inventory.map { |item| item[:name] }
            removed &= Legion::Extensions::Detect::CATALOG.map { |rule| rule[:name] }
            return if added.empty? && changed.empty? && removed.empty?

            { source: 'lex-detect', revision: prior ? prior[:revision] + 1 : 1, added: added, changed: changed, removed: removed }
          end

          def self.deliver(database:, agent_id:, payload:)
            return false unless local_data_connection.equal?(database) && Legion::Extensions::Agentic::Memory::Trace.bound_agent_id == agent_id

            result = Legion::Extensions::Agentic::Memory::Trace::Client.new.store_trace(
              type: :sensory, content_payload: payload, agent_id: agent_id, domain_tags: %w[detect environment]
            )
            result.is_a?(Hash) && result[:success] == true && result[:trace_id].is_a?(String) && !result[:trace_id].strip.empty? &&
              local_data_connection.equal?(database) && Legion::Extensions::Agentic::Memory::Trace.bound_agent_id == agent_id
          end

          private_class_method :project, :changes, :deliver
        end
      end
    end
  end
end
