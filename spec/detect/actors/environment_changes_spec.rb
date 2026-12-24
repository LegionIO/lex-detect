# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'legion/extensions/agentic/memory/trace/client'

RSpec.describe 'Detect environment changes' do
  let(:full) { Legion::Extensions::Detect::Actor::FullScan.allocate }
  let(:delta) { Legion::Extensions::Detect::Actor::DeltaScan.allocate }
  let(:memory) { Legion::Extensions::Agentic::Memory::Trace }
  let(:client) { memory::Client.new }
  let(:local) { Legion::Data::Local }
  let(:slack) do
    { name: 'Slack', extensions: ['lex-slack'], installed: { 'lex-slack' => false },
      matched_signals: ['file:/synthetic/private', 'env:EXAMPLE'], extra: 'discard this value' }
  end
  let(:redis) do
    { name: 'Redis', extensions: %w[lex-redis legion-cache], installed: { 'lex-redis' => true, 'legion-cache' => false },
      matched_signals: ['port:1234'] }
  end
  let(:results) { [slack] }

  around do |example|
    Dir.mktmpdir('detect-test-') do |directory|
      @database = File.join(directory, 'test.sqlite3')
      local.setup(database: @database)
      example.run
    ensure
      memory.bind_maintenance!(boot: nil) if memory.respond_to?(:bind_maintenance!)
      local.shutdown
    end
  end

  before do
    allow(Legion::Extensions::Detect::Scanner).to receive(:scan) { results }
  end

  # Released Memory 0.2.5 already provides the scoped SQLite client. For
  # that version supply only the host binding, never a simulated trace store.
  def bind(agent:)
    if Gem.loaded_specs.fetch('lex-agentic-memory').version < Gem::Version.new('0.2.8')
      allow(memory).to receive(:bound_agent_id).and_return(agent)
    else
      expect(memory.bind_maintenance!(boot: { agent_id: agent, generation: Object.new.freeze })).to be(true)
      expect(memory.bound_agent_id).to eq(agent)
    end
  end

  def traces(agent: 'machine-a')
    client.retrieve_by_type(type: :sensory, agent_id: agent).fetch(:traces).sort_by { |row| row.dig(:content_payload, :revision) }
  end

  describe 'local goal context' do
    let(:reader) { Legion::Extensions::Detect::Helpers::EnvironmentChanges }
    let(:query) { { agent_id: 'machine-a', topic: 'Slack' } }

    before { bind(agent: query[:agent_id]) }

    it 'suggests only a verification step and an opaque revision, never a preference or scan details' do
      expect(reader.current_for_goal(**query)).to be_nil
      full.action
      expect(reader.current_for_goal(**query)).to be_nil

      slack[:installed]['lex-slack'] = true
      delta.action
      result = reader.current_for_goal(**query, topic: 'sLaCk')
      expect(result).to match(action: :verify_installation, revision: /\A[0-9a-f]{64}\z/)
      expect(result).to be_frozen
      expect(result[:revision]).to be_frozen
      expect(reader.current_for_goal(**query, agent_id: 'machine-b')).to be_nil
      expect(reader.current_for_goal(**query, topic: 'Redis')).to be_nil
      expect(traces.length).to eq(2)
    end

    it 'rejects unrelated, partial or malformed topics before looking up a local connection' do
      expect(reader).not_to receive(:local_data_connection)
      expect(memory).not_to receive(:bound_agent_id)
      [nil, :Slack, '', 'Slack task', 'lex-slack', 'slack/notes', "Slack\0", 'Slack'.encode('UTF-16')].each do |topic|
        expect(reader.current_for_goal(**query, topic: topic)).to be_nil
      end
    end

    it 'reads without scanning or recording, survives a restart and changes revision on reinstallation' do
      results.replace([redis])
      full.action
      options = query.merge(topic: 'Redis')
      first = reader.current_for_goal(**options)
      expect(first).to include(action: :verify_installation)
      delta.action
      local.shutdown
      expect(reader.current_for_goal(**options)).to be_nil
      local.setup(database: @database)
      bind(agent: 'machine-a')
      expect(reader.current_for_goal(**options)).to eq(first)
      expect(traces.size).to eq(1)

      results.clear
      delta.action
      expect(reader.current_for_goal(**options)).to be_nil
      results << redis
      delta.action
      expect(Legion::Extensions::Detect::Scanner).not_to receive(:scan)
      expect(memory::Client).not_to receive(:new)
      expect(reader.current_for_goal(**options).fetch(:revision)).not_to eq(first[:revision])
    end

    it 'respects both opt-outs and does not serve a checkpoint across a change of owner or connection' do
      slack[:installed]['lex-slack'] = true
      full.action
      expect(reader.current_for_goal(**query)).to include(action: :verify_installation)
      [{ detect: { enabled: false } }, { detect: { memory_traces: false } }, { agentic: { memory: { enabled: false } } }].each do |policy|
        Legion::Settings.with_overlay(extensions: policy) { expect(reader.current_for_goal(**query)).to be_nil }
      end
      allow(memory).to receive(:bound_agent_id).and_return('machine-a', 'machine-b', 'machine-a')
      expect(reader.current_for_goal(**query)).to be_nil
      allow(reader).to receive(:local_data_connection).and_return(local.connection, Object.new)
      expect(reader.current_for_goal(**query)).to be_nil
    end

    it 'does not rely on an unavailable or unbound optional Memory client' do
      slack[:installed]['lex-slack'] = true
      full.action
      allow(memory).to receive(:bound_agent_id).and_return(nil)
      expect(reader.current_for_goal(**query)).to be_nil
      expect(reader.current_for_goal(**query, agent_id: nil)).to be_nil
      hide_const('Legion::Extensions::Agentic::Memory')
      expect(reader.current_for_goal(**query)).to be_nil
    end

    it 'ignores malformed, ambiguous and mismatched inventory and redacts parse errors' do
      slack[:installed]['lex-slack'] = true
      full.action
      model = Legion::Data::Model::Local::Detect::MemoryCheckpoint.on(database: local.connection)
      row = model.where(partition_id: 'machine-a')
      item = { name: 'Slack', extensions: ['lex-slack'], installed: ['lex-slack'] }
      invalid = [nil, {}, [[]], [item, item], [item.merge(installed: ['other'])], [item.merge(extensions: ['other'])], [item.merge(raw: 'signal')]]
      invalid.each do |inventory|
        row.update(inventory: Legion::JSON.dump(inventory))
        expect(reader.current_for_goal(**query)).to be_nil
      end
      row.update(inventory: 'not-json-private-marker')
      expect(reader).to receive(:handle_exception) do |error, **options|
        expect(error.message).not_to include('private-marker')
        expect(options).to include(level: :warn, operation: :detect_goal_context)
      end
      expect(reader.current_for_goal(**query)).to be_nil
    end
  end

  it 'reads both actor timers from the canonical extension settings' do
    expect(full.delay).to eq(2.0)
    expect(delta.time).to eq(300)
    Legion::Settings.with_overlay(extensions: { detect: { full_delay: 0, delta_interval: 25 } }) do
      expect(full.delay).to eq(0)
      expect(delta.time).to eq(25)
    end
    Legion::Settings.with_overlay(extensions: { detect: { full_delay: -1, delta_interval: 0 } }) do
      expect { full.delay }.to raise_error(ArgumentError, /full_delay/)
      expect { delta.time }.to raise_error(ArgumentError, /delta_interval/)
    end
  end

  it 'keeps unchanged inventory rows across both actor runs and an unrelated change' do
    results << redis
    full.action
    rows = Legion::Data::Model::Local::Detect::Result.on(database: local.connection)
    initial = rows.order(:id).all
    results.reverse!
    full.action
    delta.action
    expect(rows.order(:id).all).to eq(initial)
    slack[:installed]['lex-slack'] = true
    delta.action
    expect(rows.first(name: 'Redis')).to eq(initial.last)
    expect(rows.first(name: 'Slack')[:id]).to eq(initial.first[:id])
    expect(rows.first(name: 'Slack')[:installed]).not_to eq(initial.first[:installed])
  end

  it 'emits one scoped sensory observation containing only catalog data' do
    bind(agent: 'machine-a')
    results << redis
    expect(full.action).to eq(results)
    expect(traces.size).to eq(1)
    row = traces.first
    expect(row).to include(partition_id: 'machine-a', domain_tags: %w[detect environment], trace_type: :sensory)
    expect(row[:content_payload]).to eq(
      source: 'lex-detect', revision: 1, changed: [], removed: [],
      added: [{ name: 'Slack', extensions: ['lex-slack'], installed: [] },
              { name: 'Redis', extensions: %w[lex-redis legion-cache], installed: ['lex-redis'] }]
    )
    expect(traces(agent: 'machine-b')).to be_empty
    expect(client.retrieve_by_type(type: :episodic, agent_id: 'machine-a')[:count]).to eq(0)
    results.reverse!
    slack[:matched_signals] = ['another synthetic signal']
    expect(delta.action).to eq(added: [], removed: [])
    expect(traces.size).to eq(1)
  end

  it 'preserves actor returns and records installation changes, removal and reappearance once each' do
    bind(agent: 'machine-a')
    expect(delta.action).to eq(added: [slack], removed: [])
    slack[:installed]['lex-slack'] = true
    expect(delta.action).to eq(added: [], removed: [])
    results.clear
    expect(delta.action).to eq(added: [], removed: [slack.slice(:name, :extensions, :matched_signals)])
    expect(full.action).to eq([])
    results << slack
    expect(delta.action).to eq(added: [slack], removed: [])
    reports = traces.map { |row| row[:content_payload] }
    expect(reports.map { |item| item[:revision] }).to eq([1, 2, 3, 4])
    expect(reports[1][:changed]).to eq([{ name: 'Slack', extensions: ['lex-slack'], installed: ['lex-slack'] }])
    expect(reports[2][:removed]).to eq(['Slack'])
    expect(reports[3][:added]).to eq(reports[1][:changed])
  end

  it 'keeps independent checkpoints across restarts and active agent changes' do
    bind(agent: 'machine-a')
    full.action
    local.shutdown
    local.setup(database: @database)
    bind(agent: 'machine-a')
    full.action
    bind(agent: 'machine-b')
    full.action
    expect(delta.action).to eq(added: [], removed: [])
    expect(traces.size).to eq(1)
    expect(traces(agent: 'machine-b').size).to eq(1)
    rows = Legion::Data::Model::Local::Memory::Trace.on(database: local.connection)
    expect(rows.select_map(:partition_id)).to contain_exactly('machine-a', 'machine-b')
  end

  it 'rolls back an unconfirmed write and retries without replaying the public delta' do
    bind(agent: 'machine-a')
    allow(memory::Client).to receive(:new).and_return(client)
    allow(client).to(receive(:store_trace).and_wrap_original { |method, **args| method.call(**args).except(:trace_id) })
    expect(full.action).to eq(results)
    expect(traces).to be_empty
    allow(client).to receive(:store_trace).and_call_original
    2.times { expect(delta.action).to eq(added: [], removed: []) }
    expect(traces.map { |row| row.dig(:content_payload, :revision) }).to eq([1])
  end

  it 'does not commit if the active agent changes during delivery' do
    allow(memory).to receive(:bound_agent_id).and_return('machine-a', 'machine-a', 'machine-b')
    full.action
    expect(traces).to be_empty
    expect(traces(agent: 'machine-b')).to be_empty
  end

  it 'keeps the local scan when either plugin opts out or the host unbinds' do
    bind(agent: 'machine-a')
    Legion::Settings.with_overlay(extensions: { detect: { memory_traces: false } }) { expect(full.action).to eq(results) }
    Legion::Settings.with_overlay(extensions: { agentic: { memory: { enabled: false } } }) do
      expect(delta.action).to eq(added: [], removed: [])
    end
    allow(memory).to receive(:bound_agent_id).and_return(nil)
    expect(full.action).to eq(results)
    expect(traces).to be_empty
  end

  it 'does not call an older unscoped client or require Memory at runtime' do
    legacy = Module.new
    legacy.const_set(:Client, memory::Client)
    expect(memory::Client).not_to receive(:new)
    stub_const('Legion::Extensions::Agentic::Memory::Trace', legacy)
    expect(full.action).to eq(results)
    hide_const('Legion::Extensions::Agentic::Memory')
    expect(delta.action).to eq(added: [], removed: [])
  end

  it 'ignores unrecognized names and extension values without reporting a removal' do
    bind(agent: 'machine-a')
    full.action
    results.replace([slack.merge(name: '/synthetic/private')])
    delta.action
    results.replace([slack.merge(extensions: ['untrusted-value'])])
    delta.action
    expect(traces.size).to eq(1)
  end
end
