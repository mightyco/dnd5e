# frozen_string_literal: true

require_relative 'result'

module Dnd5e
  module Simulation
    # Converts Result lists to plain names and back, for passing between processes.
    # Live teams reference their combat and its loggers, which cannot be serialized.
    module ResultTally
      NamedSide = Struct.new(:name)

      def self.export(results)
        results.map { |r| [r.winner&.name, r.initiative_winner&.name] }
      end

      # @param teams [Array<Core::Team>] teams to resolve names against.
      def self.restore(pairs, teams)
        by_name = teams.to_h { |team| [team.name, team] }
        pairs.map do |winner, initiative_winner|
          Result.new(winner: side(by_name, winner), initiative_winner: side(by_name, initiative_winner))
        end
      end

      def self.side(by_name, name)
        name && (by_name[name] || NamedSide.new(name))
      end
      private_class_method :side
    end
  end
end
