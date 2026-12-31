# frozen_string_literal: true

module Dnd5e
  module Core
    module Helpers
      # An A* pathfinder for the 5ft square grid.
      class Pathfinder
        def initialize(grid)
          @grid = grid
        end

        # Returns an array of points from start to goal (exclusive of start).
        def find_path(start, goal, combatant = nil)
          return [] if start == goal

          # node structure: [priority, current_point, g_score], sorted so that the best one is last
          open_set = [[0, start, 0]]
          g_scores = { start => 0 }
          came_from = {}

          final_point = perform_search(start, goal, combatant, open_set, g_scores, came_from)
          return [] unless final_point

          reconstruct_path(came_from, final_point)
        end

        private

        # rubocop:disable-next Metrics/MethodLength, Metrics/ParameterLists
        def perform_search(start, goal, combatant, open_set, g_scores, came_from)
          iterations = 0
          while open_set.any?
            iterations += 1
            return nil if iterations > 1000

            _, current, current_g = open_set.pop

            return current if current == goal
            # A stale entry (a cheaper route was found later) cannot improve any neighbor.
            next if current_g > g_scores[current] || out_of_bounds?(current, start)

            ctx = { start: start, goal: goal, combatant: combatant,
                    open_set: open_set, g_scores: g_scores, came_from: came_from }
            expand_node(current, current_g, ctx)
          end
          nil
        end

        def reconstruct_path(came_from, current)
          path = []
          while came_from.key?(current)
            path.unshift(current)
            current = came_from[current]
          end
          path
        end

        def out_of_bounds?(current, start)
          (current.x - start.x).abs > 1000 || (current.y - start.y).abs > 1000
        end

        def enqueue(open_set, node)
          index = open_set.bsearch_index { |other| other[0] <= node[0] } || open_set.size
          open_set.insert(index, node)
        end

        # Open ground has many routes of equal cost. Trying the ones nearest the goal first, and then
        # the ones nearest the straight line, finds one of them without exploring the rest.
        # The three values share one integer because comparing arrays is slow.
        def priority(point, cost, ctx)
          remaining = heuristic(point, ctx[:goal])
          offset = [line_offset(point, ctx[:start], ctx[:goal]), 0xFFFFFF].min
          ((((cost + remaining) << 14) | remaining) << 24) | offset
        end

        # Grows with the distance between the point and the line from start to goal.
        def line_offset(point, start, goal)
          dx = goal.x - start.x
          dy = goal.y - start.y
          (((point.x - goal.x) * dy) - ((point.y - goal.y) * dx)).abs
        end

        # rubocop:disable-next Metrics/AbcSize
        def expand_node(current, current_g, ctx)
          @grid.neighbors(current).each do |neighbor|
            # Compare costs first: it is much cheaper than the occupancy check.
            tentative_g = current_g + @grid.movement_cost(neighbor)
            next unless tentative_g < ctx[:g_scores].fetch(neighbor, 1_000_000)
            next unless @grid.traversable?(neighbor, ctx[:combatant]) || neighbor == ctx[:goal]

            ctx[:came_from][neighbor] = current
            ctx[:g_scores][neighbor] = tentative_g
            enqueue(ctx[:open_set], [priority(neighbor, tentative_g, ctx), neighbor, tentative_g])
          end
        end

        # Chebyshev distance for 8-way movement on a 5ft grid (D&D 5e style).
        def heuristic(point_a, point_b)
          dx = (point_a.x - point_b.x).abs
          dy = (point_a.y - point_b.y).abs
          [dx, dy].max
        end
      end
    end
  end
end
