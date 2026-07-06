# frozen_string_literal: true

require_relative '../../test_helper'
require_relative '../../../lib/dnd5e/core/tactical_grid'
require_relative '../../../lib/dnd5e/core/helpers/pathfinder'
require_relative '../../../lib/dnd5e/core/point_2d'

module Dnd5e
  module Core
    class TestPathfindingSpec14 < Minitest::Test
      class MockStatblock
        attr_reader :size

        def initialize(size)
          @size = size
        end
      end

      MockUnit = Struct.new(:name, :statblock, :team)

      def setup
        @grid = TacticalGrid.new
        @pathfinder = Helpers::Pathfinder.new(@grid)
        @medium_unit = MockUnit.new('Medium', MockStatblock.new(:medium), nil)
        @large_unit = MockUnit.new('Large', MockStatblock.new(:large), nil)
        @huge_unit = MockUnit.new('Huge', MockStatblock.new(:huge), nil)
      end

      def test_large_creature_footprint
        assert_equal 4, @grid.footprint(Point2D.new(0, 0), @large_unit).size
      end

      def test_huge_creature_footprint
        assert_equal 9, @grid.footprint(Point2D.new(0, 0), @huge_unit).size
      end

      def test_large_creature_blocked_by_1x1_obstacle
        wall = MockUnit.new('Wall', MockStatblock.new(:medium), nil)
        @grid.place(wall, Point2D.new(5, 5))

        # A medium creature can squeeze past (0,5)
        assert @grid.traversable?(Point2D.new(0, 5), @medium_unit)

        # A large creature needs 2x2. At (0,0), it occupies (0,0),(5,0),(0,5),(5,5)
        # So (0,0) is NOT traversable for Large if (5,5) is blocked
        refute @grid.traversable?(Point2D.new(0, 0), @large_unit)
      end

      # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
      def test_large_creature_pathfinding
        # Wall from y=0 to y=10 at x=10
        @grid.place(MockUnit.new('Wall', MockStatblock.new(:medium), nil), Point2D.new(10, 0))
        @grid.place(MockUnit.new('Wall', MockStatblock.new(:medium), nil), Point2D.new(10, 5))
        @grid.place(MockUnit.new('Wall', MockStatblock.new(:medium), nil), Point2D.new(10, 10))

        start = Point2D.new(0, 5)
        goal = Point2D.new(20, 5)

        path = @pathfinder.find_path(start, goal, @large_unit)

        refute_empty path, 'Should find a path around'

        # Ensure none of the path points put the large creature overlapping the wall
        path.each do |pt|
          footprint = @grid.footprint(pt, @large_unit)

          footprint.each do |fp|
            refute @grid.occupied?(fp), "Path point #{pt.x},#{pt.y} overlaps wall at #{fp.x},#{fp.y}"
          end
        end
      end
      # rubocop:enable Metrics/AbcSize, Metrics/MethodLength
    end
  end
end
