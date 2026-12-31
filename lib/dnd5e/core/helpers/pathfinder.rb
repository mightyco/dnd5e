# frozen_string_literal: true

module Dnd5e
  module Core
    module Helpers
      # Finds a path to the nearest stoppable square within reach of a goal.
      module ApproachSearch
        private

        def approach(start, goal, combatant, reach)
          target_reach = effective_reach(goal, combatant, reach)
          return [] if heuristic(start, goal) <= target_reach && @grid.can_end_at?(start, combatant)

          ctx = { start: start, goal: goal, combatant: combatant, reach: target_reach,
                  open_set: [[0, start, 0]], g_scores: { start => 0 }, came_from: {} }
          reconstruct_path(ctx[:came_from], search_approach(ctx))
        end

        # If every square within reach is taken (e.g. a surrounded target), stop at the next free ring
        # instead of exhausting MAX_STEPS looking for space that is not there.
        def effective_reach(goal, combatant, reach)
          return reach if reach > 20

          (reach..40).step(5).find { |dist| ring_has_space?(goal, dist, combatant) } || reach
        end

        def ring_has_space?(goal, dist, combatant)
          (-dist..dist).step(5).any? { |offset| ring_edge_free?(goal, dist, offset, combatant) }
        end

        def ring_edge_free?(goal, dist, offset, combatant)
          [[offset, -dist], [offset, dist], [-dist, offset], [dist, offset]].any? do |dx, dy|
            @grid.can_end_at?(Point2D.new(goal.x + dx, goal.y + dy), combatant)
          end
        end

        def search_approach(ctx)
          closest = ctx[:start]
          self.class::MAX_STEPS.times do
            _, current, cost = ctx[:open_set].pop
            break unless current
            next if cost > ctx[:g_scores][current]

            closest = current if closer?(current, closest, ctx) && @grid.can_end_at?(current, ctx[:combatant])
            break if heuristic(closest, ctx[:goal]) <= ctx[:reach]

            expand_node(current, cost, ctx)
          end
          closest
        end

        def closer?(point, other, ctx)
          heuristic(point, ctx[:goal]) < heuristic(other, ctx[:goal])
        end
      end

      # An A* pathfinder for the 5ft square grid.
      class Pathfinder
        include ApproachSearch

        MAX_STEPS = 1000

        def initialize(grid)
          @grid = grid
        end

        # Returns an array of points from start to goal (exclusive of start).
        #
        # With a reach, the path ends on the nearest square within that many feet of the goal where the
        # combatant can stop. If there is none, it goes to the closest such square that was found.
        def find_path(start, goal, combatant = nil, reach: nil)
          return approach(start, goal, combatant, reach) if reach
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
            return nil if iterations > MAX_STEPS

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
          remaining = [heuristic(point, ctx[:goal]) - (ctx[:reach] || 0), 0].max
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
            next unless @grid.traversable?(neighbor, ctx[:combatant]) || (neighbor == ctx[:goal] && !ctx[:reach])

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
