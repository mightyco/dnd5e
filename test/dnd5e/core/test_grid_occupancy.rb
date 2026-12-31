# frozen_string_literal: true

require_relative '../../test_helper'
require_relative '../../../lib/dnd5e/core/tactical_grid'

module Dnd5e
  module Core
    class TestGridOccupancy < Minitest::Test
      def setup
        @grid = TacticalGrid.new
        @hero = Builders::CharacterBuilder.new(name: 'Hero').as_fighter(level: 1).build
        @goblin = Builders::MonsterBuilder.new(name: 'Goblin').as_goblin.build
        @origin = Point2D.new(0, 0)
      end

      def test_cannot_end_on_living_creature_but_dead_leave_square_free
        @grid.place(@hero, @origin)

        refute @grid.can_end_at?(@origin, @goblin)
        assert @grid.can_end_at?(@origin, @hero)

        @hero.statblock.take_damage(@hero.statblock.hit_points)

        assert @grid.can_end_at?(@origin, @goblin)
      end

      def test_large_creature_occupies_its_full_footprint
        ogre = Builders::MonsterBuilder.new(name: 'Ogre').as_ogre.build
        @grid.place(ogre, @origin)

        refute @grid.can_end_at?(Point2D.new(5, 5), @hero)
        assert @grid.occupied?(Point2D.new(5, 5))
      end

      def test_push_stops_short_of_occupied_square
        blocker = Builders::MonsterBuilder.new(name: 'Blocker').as_goblin.build
        @grid.place(@hero, @origin)
        @grid.place(@goblin, Point2D.new(5, 0))
        @grid.place(blocker, Point2D.new(15, 0))

        @grid.push(@goblin, @origin, 15)

        assert_equal Point2D.new(10, 0), @grid.find_position(@goblin)
      end
    end
  end
end
