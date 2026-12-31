# frozen_string_literal: true

# Does one job for the site's server (server/engine.ts) and exits:
#   ruby scripts/site_engine.rb metadata
#   ruby scripts/site_engine.rb run < payload.json
# The result is JSON on stdout. Exit status 2 means the run was refused, and the result says why.

MAX_MEMORY = 1024 * 1024 * 1024
Process.setrlimit(:AS, MAX_MEMORY)

require 'json'
require_relative '../lib/dnd5e/simulation/metadata'
require_relative '../lib/dnd5e/simulation/payload_runner'

# Keeps anything the engine prints out of the result.
OUTPUT = $stdout.dup
$stdout.reopen($stderr)

INVALID = [
  Dnd5e::Simulation::RunLimits::Refused, Dnd5e::Builders::CharacterBuilder::InvalidCharacterError,
  Dnd5e::Builders::MonsterBuilder::InvalidMonsterError, ArgumentError, JSON::ParserError
].freeze

def refuse(message)
  OUTPUT.write({ error: message }.to_json)
  exit 2
end

def result
  # The schema is validated by the tests, with a gem that servers do not have.
  return Dnd5e::Simulation::Metadata.build(validate_schema: false) if ARGV.first == 'metadata'

  Dnd5e::Simulation::PayloadRunner.new(limits: Dnd5e::Simulation::RunLimits.new).run(JSON.parse($stdin.read))
end

begin
  OUTPUT.write(result.to_json)
rescue *INVALID => e
  refuse e.message
rescue NoMemoryError
  refuse 'This run needs too much memory. Try fewer battles or combatants.'
end
