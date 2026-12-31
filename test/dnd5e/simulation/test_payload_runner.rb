# frozen_string_literal: true

require_relative '../../test_helper'
require_relative '../../../lib/dnd5e/simulation/payload_runner'

module Dnd5e
  module Simulation
    class TestPayloadRunner < Minitest::Test
      def setup
        @runner = PayloadRunner.new(limits: RunLimits.new)
      end

      def test_runs_every_combination_of_a_sweep
        result = @runner.run(payload('level' => '{{level}}', 'variables' => { 'level' => [1, 5] }))

        assert result[:is_batch]
        assert_equal([{ 'level' => 1 }, { 'level' => 5 }], result[:results].map { |r| r[:parameters] })
        assert_equal([2, 2], result[:results].map { |r| r[:data].size })
      end

      def test_builds_a_fully_equipped_character
        hero = { 'name' => 'Hero', 'type' => 'fighter', 'subclass' => 'battlemaster', 'weapon' => 'greatsword',
                 'armor' => 'plate', 'shield' => true, 'fightingStyle' => 'defense', 'feats' => ['tough'],
                 'maneuvers' => ['trip_attack'], 'abilities' => { 'strength' => 18 } }
        character = MemberFactory.new(5).build(hero)

        assert_equal 'Greatsword', character.attacks.first.name
        assert_instance_of Core::Strategies::BattleMasterStrategy, character.strategy
      end

      def test_numbers_duplicate_combatant_names
        combat = first_combat(with_goblins('count' => 5))
        expected = %w[Hero] + (1..5).map { |n| "Goblin #{n}" }

        assert_equal expected.sort, combat[:initial_positions].keys.sort
        assert_equal expected.sort, combat[:combatants].map { |c| c[:name] }.sort
      end

      def test_bows_from_weapon_registry_shoot_at_range
        assert_equal 150, Core::WeaponRegistry.create('longbow').range
        assert_equal 80, Core::WeaponRegistry.create('shortbow').range

        round_one = first_combat(archer_payload)[:rounds].first[:events]

        assert(round_one.any? { |e| e[:type] == :attack && e[:attacker] == 'Archer' })
      end

      def test_combatants_reach_each_other_from_far_away
        result = @runner.run(payload('distance' => 600))

        assert(result[:results].first[:data].none? { |combat| combat[:timeout] })
      end

      def test_every_preset_is_within_the_limits
        Dir[File.expand_path('../../../data/simulations/presets/*.json', __dir__)].each do |path|
          preset = JSON.parse(File.read(path)).merge('num_simulations' => 1)

          assert_equal 1, @runner.run(preset)[:results].first[:data].size, path
        end
      end

      def test_refuses_bad_numbers
        { 'num_simulations' => 501, 'max_rounds' => 0, 'distance' => 605, 'level' => 2.5 }.each do |field, value|
          assert_refused(/must be a whole number/, payload(field => value))
        end
      end

      def test_refuses_too_many_battles_before_expanding_the_sweep
        values = (1..100).to_a

        assert_refused(/500 battles/, payload('variables' => %w[a b c d e].to_h { |name| [name, values] }))
        assert_refused(/500 battles/, payload('num_simulations' => 300, 'variables' => { 'level' => [1, 2] }))
      end

      def test_refuses_malformed_input
        assert_refused(/not valid/, [])
        assert_refused(/not valid/, payload('variables' => [1]))
        assert_refused(/list of whole numbers/, payload('variables' => { 'level' => [{}] }))
        assert_refused(/two teams/, payload('teams' => []))
        assert_refused(/at least one combatant/, with_goblins('template' => nil, 'members' => []))
      end

      def test_refuses_bad_combatants
        assert_refused(/20 combatants/, with_goblins('count' => 20))
        assert_refused(/Count/, with_goblins('count' => '1e9'))
        assert_refused(/class or monster/, with_goblins('template' => { 'name' => 'X', 'type' => 'exit' }))
        assert_refused(/Names/, with_goblins('template' => { 'name' => '', 'type' => 'goblin' }))
        assert_refused(/ability score/, with_goblins('template' => goblin.merge('abilities' => { 'wisdom' => nil })))
        assert_refused(/too many feats/, with_goblins('template' => goblin.merge('feats' => ['tough'] * 11)))
      end

      private

      def assert_refused(reason, payload)
        error = assert_raises(RunLimits::Refused) { @runner.run(payload) }
        assert_match reason, error.message
      end

      def goblin
        { 'name' => 'Goblin', 'type' => 'goblin' }
      end

      def payload(extra = {})
        { 'num_simulations' => 2, 'teams' => [
          { 'name' => 'Heroes', 'members' => [{ 'name' => 'Hero', 'type' => 'fighter' }] },
          { 'name' => 'Monsters', 'count' => '2', 'template' => goblin }
        ] }.merge(extra)
      end

      def with_goblins(extra)
        base = payload
        base['teams'][1] = base['teams'][1].merge(extra)
        base
      end

      def first_combat(config)
        @runner.run(config)[:results].first[:data].first
      end

      def archer_payload
        run = payload('num_simulations' => 1, 'distance' => 120)
        run['teams'][0]['members'] = [{ 'name' => 'Archer', 'type' => 'fighter', 'weapon' => 'longbow' }]
        run
      end
    end
  end
end
