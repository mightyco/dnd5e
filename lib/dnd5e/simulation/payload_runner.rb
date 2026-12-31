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
        build_teams(payload).each { |team| builder.with_team(team) }
        builder.build
      end

      def build_teams(payload)
        factory = MemberFactory.new(payload['level'] || 1)
        rosters = number_duplicates(payload['teams'].map { |team| roster(team) })
        payload['teams'].zip(rosters).map do |team, members|
          Core::Team.new(name: team['name'], members: members.map { |member| factory.build(member) })
        end
      end

      def roster(team)
        team['template'] ? [team['template']] * (team['count'] || 1).to_i : team['members']
      end

      # The results refer to combatants by name, so every name has to be different.
      def number_duplicates(rosters)
        totals = rosters.flatten.map { |member| member['name'] }.tally
        taken = totals.keys.to_set
        rosters.map { |members| members.map { |member| unique_member(member, totals, taken) } }
      end

      def unique_member(member, totals, taken)
        name = member['name']
        return member if name.nil? || totals[name] == 1

        number = (1..).find { |n| taken.add?("#{name} #{n}") }
        member.merge('name' => "#{name} #{number}")
      end
    end
  end
end
