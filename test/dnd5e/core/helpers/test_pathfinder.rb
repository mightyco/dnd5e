# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../../../../lib/dnd5e/core/point_2d'
require_relative '../../../../lib/dnd5e/core/tactical_grid'
require_relative '../../../../lib/dnd5e/core/helpers/pathfinder'

module Dnd5e
  module Core
    module Helpers
      class TestPathfinder < Minitest::Test
        def setup
          @grid = TacticalGrid.new
          @pathfinder = Pathfinder.new(@grid)
        end

        def test_finds_direct_path
          start = Point2D.new(0, 0)
          goal = Point2D.new(10, 0)

          path = @pathfinder.find_path(start, goal)

          assert_equal 2, path.size
          assert_equal goal, path.last
        end

        def test_finds_diagonal_path
          start = Point2D.new(0, 0)
          goal = Point2D.new(5, 5)

          path = @pathfinder.find_path(start, goal)

          assert_equal 1, path.size
          assert_equal Point2D.new(5, 5), path[0]
        end

        def test_crosses_long_open_stretches_directly
          [Point2D.new(600, 0), Point2D.new(600, 35), Point2D.new(-600, 600)].each do |goal|
            path = @pathfinder.find_path(Point2D.new(0, 0), goal)

            assert_equal 120, path.size, "to #{goal}"
            assert_equal goal, path.last
          end
        end

        def test_keeps_to_a_straight_line_when_nothing_is_in_the_way
          path = @pathfinder.find_path(Point2D.new(0, 0), Point2D.new(100, 0))

          assert(path.all? { |point| point.y.zero? })
        end

        def test_goes_around_a_wall_on_a_long_route
          wall = (-10..10).map { |i| Point2D.new(300, i * 5) }
          @grid.define_singleton_method(:traversable?) { |point, *_args| !wall.include?(point) }

          path = @pathfinder.find_path(Point2D.new(0, 0), Point2D.new(600, 0))

          assert_equal 120, path.size
          assert_empty path & wall
        end

        def test_returns_empty_if_blocked
          start = Point2D.new(0, 0)
          goal = Point2D.new(10, 0)

          # Mock traversable to block everything
          @grid.define_singleton_method(:traversable?) { |*_args| false }

          path = @pathfinder.find_path(start, goal)

          assert_empty path
        end
      end
    end
  end
end
