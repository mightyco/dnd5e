# frozen_string_literal: true

require_relative 'point_2d'

module Dnd5e
  module Core
    # Occupancy and forced-movement helpers for TacticalGrid.
    module GridOccupancy
      # The dead leave their square free.
      def occupied?(point)
        @occupants[point]&.any? { |occupant| blocking?(occupant) }
      end

      # Returns true if a combatant can end a move here: 2024 rules do not allow it in another creature's space.
      def can_end_at?(point, combatant = nil)
        return free_for?(point, combatant) if combatant.nil? || squares_per_side(combatant) == 1

        footprint(point, combatant).all? { |sq| free_for?(sq, combatant) }
      end

      # Moves a combatant up to a number of feet away from a point, stopping short of anyone in the way.
      def push(combatant, from, feet)
        start = find_position(combatant)
        steps = push_squares(start, from, feet)
        landing = steps.take_while { |square| can_end_at?(square, combatant) }.last
        move(combatant, landing) if landing
      end

      # Returns true if a combatant can enter this square.
      def traversable?(point, combatant = nil)
        return !occupied?(point) unless combatant
        return passable?(point, combatant) if squares_per_side(combatant) == 1

        footprint(point, combatant).all? { |pt| passable?(pt, combatant) }
      end

      # Returns true if the square is occupied by an ally of the combatant.
      def ally_occupied?(point, combatant)
        @occupants[point]&.any? { |occupant| !occupant.equal?(combatant) && ally?(occupant, combatant) }
      end

      # Returns true if the square is occupied by the combatant itself.
      def self_occupied?(point, combatant)
        @occupants[point]&.include?(combatant)
      end

      private

      def free_for?(point, combatant)
        occupants = @occupants[point]
        occupants.nil? || occupants.all? { |occupant| occupant.equal?(combatant) || !blocking?(occupant) }
      end

      def passable?(point, combatant)
        occupants = @occupants[point]
        occupants.nil? || occupants.all? do |occupant|
          occupant.equal?(combatant) || !blocking?(occupant) || ally?(occupant, combatant)
        end
      end

      def push_squares(start, from, feet)
        dx = start.x - from.x
        dy = start.y - from.y
        length = Math.hypot(dx, dy)
        return [] if length.zero?

        5.step(feet, 5).map { |step| pushed_point(start, dx / length * step, dy / length * step) }
      end

      def pushed_point(start, offset_x, offset_y)
        Point2D.new(start.x + ((offset_x.round / 5) * 5), start.y + ((offset_y.round / 5) * 5))
      end

      def ally?(one, other)
        one.respond_to?(:team) && other.respond_to?(:team) && !other.team.nil? && one.team == other.team
      end

      def blocking?(occupant)
        statblock = occupant.respond_to?(:statblock) ? occupant.statblock : nil
        !statblock.respond_to?(:alive?) || statblock.alive?
      end
    end

    # Manages combatant occupancy and spatial queries on a 5ft square grid.
    class TacticalGrid
      include GridOccupancy

      attr_reader :occupants

      def initialize
        @occupants = {}      # Point2D => Array<Combatant>
        @position_cache = {} # Combatant => Point2D
        @terrain = {}        # Point2D => Symbol (:difficult, etc)
      end

      # Resets the grid.
      def clear
        @occupants.clear
        @position_cache.clear
        @terrain.clear
      end

      # Sets terrain type for a square.
      def set_terrain(point, type)
        @terrain[point] = type
      end

      # Returns the movement cost to enter a square.
      def movement_cost(point)
        @terrain[point] == :difficult ? 10 : 5
      end

      # Places a combatant at a specific point.
      def place(combatant, point)
        footprint(point, combatant).each do |sq|
          @occupants[sq] ||= []
          @occupants[sq] << combatant unless @occupants[sq].include?(combatant)
        end
        @position_cache[combatant] = point
      end

      # Moves a combatant to a new point.
      def move(combatant, to_point)
        remove(combatant)
        place(combatant, to_point)
      end

      # Removes a combatant from the grid.
      def remove(combatant)
        old_pos = @position_cache.delete(combatant)
        return unless old_pos

        footprint(old_pos, combatant).each { |sq| @occupants[sq]&.delete(combatant) }
      end

      # Returns all grid points a combatant occupies when its top-left is at the given origin.
      def footprint(origin, combatant)
        squares = squares_per_side(combatant)
        return [origin] if squares == 1

        (0...squares).to_a.product((0...squares).to_a).map do |dx, dy|
          Point2D.new(origin.x + (dx * 5), origin.y + (dy * 5))
        end
      end

      SQUARES_PER_SIDE = { large: 2, huge: 3, gargantuan: 4 }.freeze

      NEIGHBOR_OFFSETS = [-5, 0, 5].product([-5, 0, 5]).reject { |x, y| x.zero? && y.zero? }.freeze

      # Returns adjacent 5ft squares (orthogonal and diagonal).
      def neighbors(point)
        NEIGHBOR_OFFSETS.map do |dx, dy|
          Point2D.new(point.x + dx, point.y + dy)
        end
      end

      # Finds the current position of a combatant.
      def find_position(combatant)
        @position_cache[combatant]
      end

      # Calculates the D&D 5e/2024 distance between two entities or points.
      def distance(origin, target, a_alt: 0, b_alt: 0)
        pos_a = origin.is_a?(Point2D) ? origin : find_position(origin)
        pos_b = target.is_a?(Point2D) ? target : find_position(target)

        return 999_999 unless pos_a && pos_b

        calc_diagonal_distance(pos_a, pos_b, a_alt, b_alt)
      end

      # Returns all combatants within a certain radius of a point.
      def combatants_within(center, radius)
        @occupants.select do |pos, _list|
          distance(center, pos) <= radius
        end.values.flatten.uniq
      end

      private

      def squares_per_side(combatant)
        size = combatant.respond_to?(:statblock) ? combatant.statblock.size : :medium
        SQUARES_PER_SIDE.fetch(size, 1)
      end

      def calc_diagonal_distance(pos_a, pos_b, a_alt, b_alt)
        dx = (pos_a.x - pos_b.x).abs
        dy = (pos_a.y - pos_b.y).abs
        dz = (a_alt - b_alt).abs

        [dx, dy, dz].max
      end
    end
  end
end
