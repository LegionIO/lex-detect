# frozen_string_literal: true

Sequel.migration do
  change do
    create_table(:detect_memory_checkpoints) do
      primary_key :id
      String :partition_id, size: 512, null: false, unique: true
      Integer :revision, null: false
      String :inventory, text: true, null: false
      DateTime :updated_at, null: false
    end
  end
end
