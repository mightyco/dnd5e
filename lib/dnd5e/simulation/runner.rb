# frozen_string_literal: true

require_relative '../core/team_combat'
require_relative 'silent_combat_result_handler'
require_relative 'simulation_combat_result_handler'
require_relative 'scenario'
require_relative 'parallel_execution'

require 'logger'

module Dnd5e
  module Simulation
    # Runs the simulation by executing the scenario multiple times and aggregating results.
    class Runner
      include ParallelExecution

      attr_reader :scenario, :results, :result_handler, :logger

      def initialize(scenario:, result_handler:, logger: Logger.new($stdout), workers: nil)
        @scenario = scenario
        @results = []
        @result_handler = result_handler
        @logger = logger
        @workers = workers || default_workers
        @logger.formatter = proc do |_severity, _datetime, _progname, msg|
          "#{msg}\n"
        end
      end

      def run_battle
        scenario = build_battle_scenario

        begin
          scenario.run_combat
        rescue Core::CombatTimeoutError => e
          @logger.warn "Combat timed out: #{e.message}"
          @result_handler.handle_timeout if @result_handler.respond_to?(:handle_timeout)
        end

        record_battle_result
      end

      def build_battle_scenario
        new_teams = create_teams
        scenario = Core::TeamCombat.new(
          teams: new_teams,
          max_rounds: @scenario.max_rounds,
          distance: @scenario.distance
        )
        scenario.add_observer(@result_handler) if @result_handler.respond_to?(:update)
        scenario
      end

      def record_battle_result
        return unless @result_handler.respond_to?(:results) && @result_handler.results.any?

        @results << @result_handler.results.last
      end

      def run
        count = @scenario.num_simulations
        return run_parallel(count) if parallel?(count)

        count.times { run_battle }
      end

      def export_json(path)
        return unless @result_handler.respond_to?(:to_json)

        File.write(path, @result_handler.to_json)
      end

      def generate_report
        puts 'Simulation Report'
        puts '-----------------'

        print_sample_results
        print_detailed_report
      end

      private

      def print_sample_results
        # Support both old and new handlers
        results_source = @result_handler.respond_to?(:results) ? @result_handler.results : @results

        return unless results_source.any?

        puts 'Sample Results:'
        winners = results_source.group_by { |r| r.winner.name }
        winners.each_value do |results|
          sample_result = results.sample
          puts "  Winner: #{sample_result.winner.name}, Initiative Winner: #{sample_result.initiative_winner.name}"
        end
        puts '-----------------'
      end

      def print_detailed_report
        if @result_handler.respond_to?(:generate_report)
          puts @result_handler.generate_report(@scenario.num_simulations)
        elsif @result_handler.respond_to?(:report)
          # The handler's report method logs to its own logger AND returns the string.
          # We avoid 'puts' here to prevent duplicate output since the handler logs it.
          @result_handler.report(@scenario.num_simulations)
        end
      end

      def create_teams
        # Create new instances of teams and their members
        @scenario.teams.map do |team|
          new_members = team.members.map { |m| clone_member(m) }
          Core::Team.new(name: team.name, members: new_members)
        end
      end

      def clone_member(member)
        stat = member.statblock.deep_copy
        stat.hit_points = stat.max_hp

        # Character uses features: [], Monster uses features: [] in options
        features = member.feature_manager.features
        member.class.new(
          name: member.name, statblock: stat, strategy: member.strategy,
          attacks: member.attacks, features: features
        )
      end
    end
  end
end
