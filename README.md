# lex-detect

Environment-aware extension discovery for [LegionIO](https://github.com/LegionIO).

Scans your local environment (macOS apps, Homebrew packages, environment variables, open ports, config files) and recommends which `lex-*` extensions to install.

## Installation

```bash
gem install lex-detect
```

## Usage

```ruby
require 'legion/extensions/detect'

# Full scan — returns array of detection results
results = Legion::Extensions::Detect.scan
# => [{ name: 'Claude', extensions: ['lex-llm-anthropic'],
#        matched_signals: ['app:Claude.app'], installed: { 'lex-llm-anthropic' => true } }, ...]

# Just the missing gems
missing = Legion::Extensions::Detect.missing
# => ['lex-slack', 'lex-todoist']

# Install all missing
Legion::Extensions::Detect.install_missing!
# => { installed: ['lex-slack', 'lex-todoist'], failed: [] }

# Dry run
Legion::Extensions::Detect.install_missing!(dry_run: true)

# View the catalog
Legion::Extensions::Detect.catalog
```

## Local environment changes

The host runs `FullScan` two seconds after startup and `DeltaScan` every five
minutes by default. The first returns all results. The second returns `added`
and `removed` by catalog name. Calling `Detect.scan` directly only reads the
environment.

Configure both timers in seconds with `extensions.detect.full_delay` and
`extensions.detect.delta_interval`. Move any existing
`extensions.lex-detect.delta_interval` setting to `extensions.detect.delta_interval`.

When the host binds Memory to an active local agent, the actors also report
catalog additions, installation changes and removals in a single sensory trace
tagged `detect` and `environment`. Reports contain catalog names, extension IDs,
installed IDs and a revision. They exclude paths, matched signals, environment
values and human identities. These observations describe the machine and
cannot serve as human feedback.

Detect keeps a checkpoint per agent in local SQLite alongside its existing
scan results. An unchanged scan after restart leaves inventory rows intact
and adds no trace. A failed write leaves the previous checkpoint in place
so the next scan can retry. Without
local SQLite or a Memory client with an active `Trace.bound_agent_id`, the
actors still return scan results and skip Memory delivery.

To disable trace delivery while keeping inventory scans, set
`extensions.detect.memory_traces` to `false` in the host settings.

### Local goal verification

For an existing goal, the host can call
`Legion::Extensions::Detect::Helpers::EnvironmentChanges.current_for_goal(agent_id:, topic:)`.
The topic must match a catalog name exactly, ignoring letter case. If the
active agent's latest confirmed inventory lists at least one installed
integration for that entry, the result contains `action: :verify_installation`
and an opaque `revision`. A change to the agent's inventory changes the
revision, including after removal and reinstallation.

The lookup returns `nil` when a match is missing, the local store or Memory
binding is unavailable, or either extension or trace delivery is disabled.
It runs no scan, contacts no service and exposes no path, signal or user
identity. Only the host can decide whether the proposed check is relevant
and permitted. An observation cannot authorize a tool or establish a human
preference.

## Detection Catalog

| Name | Extensions | Signal Types |
|------|-----------|-------------|
| Claude | lex-llm-anthropic | app, brew_cask, brew_formula, env |
| OpenAI | lex-llm-openai | app, brew_cask, env |
| Ollama | lex-llm-ollama | brew_formula, port |
| Slack | lex-slack | app, brew_cask |
| Microsoft Teams | lex-microsoft_teams | app, brew_cask |
| Todoist | lex-todoist | app, brew_cask |
| GitHub | lex-github | app, brew_formula, brew_cask, env |
| Consul | lex-consul | brew_formula, port |
| Vault | lex-vault | brew_formula, port, env |
| Nomad | lex-nomad | brew_formula, port |
| Terraform | lex-tfe | brew_formula, file |
| RabbitMQ | legion-transport | brew_formula, port, env |
| Redis | lex-redis, legion-cache | brew_formula, port, env |
| Memcached | legion-cache | brew_formula, port |
| PostgreSQL | legion-data | brew_formula, port, env |
| MySQL | legion-data | brew_formula, port |
| Chef | lex-chef | app, file |
| S3 / AWS | lex-s3 | brew_formula, env, file |
| Elasticsearch | lex-elasticsearch | brew_formula, port |
| InfluxDB | lex-influxdb | brew_formula, port |

## License

MIT
