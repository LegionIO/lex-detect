# frozen_string_literal: true

require 'legion/data/local'
require 'legion/data/helper'
require 'legion/json/helper'
require 'legion/logging'
require 'legion/extensions/detect/helpers/environment_changes'

module Legion
  module Extensions
    module Detect
      module Helpers
        module ScanHistory
          extend Legion::Data::Helper
          extend Legion::JSON::Helper
          extend Legion::Logging::Helper

          # The scan has already finished. Keep the existing local inventory
          # and public name-based delta separate from what Memory may receive.
          def self.record(results:, **)
            delta = { added: results, removed: [] }
            return delta unless local_data_connected?

            database = local_data_connection
            require 'legion/extensions/detect/local_models/result'
            rows = Legion::Data::Model::Local::Detect::Result.on(database: database)
            current = results.map { |item| encode(item: item) }
            database.transaction(mode: :immediate) do
              previous = rows.select(:id, :name, :extensions, :matched_signals, :installed).order(:id).all
              delta = differences(results: results, previous: previous)
              persist(rows: rows, current: current, previous: previous)
              inventory = results.map { |item| item.slice(:name, :extensions, :installed) }
              Legion::Extensions::Detect::Helpers::EnvironmentChanges.record(database: database, results: inventory)
            end
            delta
          rescue Sequel::Error, Legion::JSON::ParseError, IOError, SystemCallError => e
            handle_exception(e, level: :warn, operation: :record_detection)
            delta
          end

          def self.differences(results:, previous:)
            before = previous.map { |item| item[:name] }
            after = results.map { |item| item[:name] }
            removed = previous.filter_map do |item|
              next if after.include?(item[:name])

              { name: item[:name], extensions: json_load(item[:extensions]), matched_signals: json_load(item[:matched_signals]) }
            end
            { added: results.reject { |item| before.include?(item[:name]) }, removed: removed }
          end

          def self.encode(item:)
            { name: item[:name], extensions: json_dump(item[:extensions]), matched_signals: json_dump(item[:matched_signals]),
              installed: json_dump(item[:installed]) }
          end

          def self.persist(rows:, current:, previous:)
            now = Time.now
            pending = current.to_h { |item| [item[:name], item] }
            previous.each do |row|
              item = pending.delete(row[:name])
              if item.nil?
                rows.where(id: row[:id]).delete
              elsif row.except(:id) != item
                rows.where(id: row[:id]).update(item.merge(scanned_at: now, updated_at: now))
              end
            end
            rows.multi_insert(pending.values.map { |item| item.merge(scanned_at: now, created_at: now, updated_at: now) }) if pending.any?
          end

          private_class_method :differences, :encode, :persist
        end
      end
    end
  end
end
