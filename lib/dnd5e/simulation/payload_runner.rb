# frozen_string_literal: true

require 'json'
require 'logger'
require_relative 'json_combat_result_handler'
require_relative 'member_factory'
require_relative 'run_limits'
require_relative 'runner'
require_relative 'scenario_builder'
require_relative 'variable_expander'

module Dnd5e
  module Simulation
    # Runs a JSON payload, once per combination of its sweep variables.
    class PayloadRunner
      # @param limits [RunLimits, nil] Refuses payloads that are too large. Unlimited when nil.
      def initialize(limits: nil)
        @limits = limits
      end

      def run(payload)
        @limits&.check_sweep(payload)
        scenarios = VariableExpander.new.expand(payload)
        @limits&.check(scenarios)
        { is_batch: scenarios.length > 1, results: scenarios.map { |scenario| run_scenario(scenario) } }
      end

      private

      def run_scenario(payload)
        # Snapshots are what the replay in the UI shows.
        handler = JSONCombatResultHandler.new(capture_snapshots: true)
        Runner.new(scenario: build_scenario(payload), result_handler: handler, logger: Logger.new(nil)).run
        { parameters: payload['sweep_parameters'], data: handler.combat_data }
      end

      def build_scenario(payload)
        builder = ScenarioBuilder.new(
          num_simulations: payload['num_simulations'] || 100,
          max_rounds: payload['max_rounds'] || 100,
          distance: payload['distance'] || 30
        )
        factory = MemberFactory.new(payload['level'] || 1)
        payload['teams'].each { |team| builder.with_team(build_team(team, factory)) }
        builder.build
      end

      def build_team(cfg, factory)
        configs = cfg['template'] ? [cfg['template']] * (cfg['count'] || 1).to_i : cfg['members']
        Core::Team.new(name: cfg['name'], members: configs.map { |member| factory.build(member) })
      end
    end
  end
end
