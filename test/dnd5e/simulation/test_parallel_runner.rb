# frozen_string_literal: true

require_relative '../../test_helper'
require_relative '../../../lib/dnd5e/builders'
require_relative '../../../lib/dnd5e/core/combat_statistics'
require_relative '../../../lib/dnd5e/core/team'
require_relative '../../../lib/dnd5e/simulation/runner'
require_relative '../../../lib/dnd5e/simulation/scenario_builder'
require_relative '../../../lib/dnd5e/simulation/json_combat_result_handler'

module Dnd5e
  module Simulation
    class TestParallelRunner < Minitest::Test
      BATTLES = 61

      def test_every_battle_is_merged_into_the_handler
        runner = run_with(SimulationCombatResultHandler.new, workers: 3)

        assert_equal BATTLES, runner.results.size
        assert_equal BATTLES, runner.result_handler.results.size
      end

      def test_win_counts_are_summed_across_workers
        runner = run_with(SimulationCombatResultHandler.new, workers: 3)

        assert_equal BATTLES, runner.result_handler.battle_wins.values.sum
        assert_equal BATTLES, runner.result_handler.initiative_wins.values.sum
      end

      def test_results_refer_to_the_scenario_teams
        runner = run_with(SilentCombatResultHandler.new, workers: 2)

        assert(runner.results.all? { |r| runner.scenario.teams.include?(r.winner) })
      end

      def test_combat_statistics_and_json_handlers_merge
        stats = run_with(Core::CombatStatistics.new, workers: 2).result_handler
        json = run_with(JSONCombatResultHandler.new, workers: 2).result_handler

        assert_equal BATTLES, stats.battle_wins.values.sum
        assert_equal BATTLES, json.combat_data.size
      end

      def test_workers_roll_independently_and_srand_reproduces_the_run
        first, second = Array.new(2) do
          srand(99)
          run_with(JSONCombatResultHandler.new, workers: 2).result_handler.to_json
        end

        assert_equal first, second
        combats = JSON.parse(first)

        refute_equal combats.first(31), combats.last(30)
      end

      def test_worker_failure_is_raised_in_the_parent
        error = assert_raises(ForkPool::WorkerError) { ForkPool.map(['boom']) { |job| Integer(job) } }

        assert_match(/ArgumentError: .*boom/, error.message)
      end

      private

      def run_with(handler, workers:)
        runner = Runner.new(scenario: scenario, result_handler: handler, logger: Logger.new(nil), workers: workers)
        runner.run
        runner
      end

      def scenario
        hero = Builders::CharacterBuilder.new(name: 'Hero').as_fighter(level: 1).build
        goblin = Builders::MonsterBuilder.new(name: 'Goblin').as_goblin.build
        ScenarioBuilder.new(num_simulations: BATTLES)
                       .with_team(Core::Team.new(name: 'Heroes', members: [hero]))
                       .with_team(Core::Team.new(name: 'Goblins', members: [goblin]))
                       .build
      end
    end
  end
end
