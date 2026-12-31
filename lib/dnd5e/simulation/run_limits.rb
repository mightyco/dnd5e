# frozen_string_literal: true

require_relative 'member_factory'

module Dnd5e
  module Simulation
    # Refuses payloads that are malformed or would take too long on a shared server.
    class RunLimits
      # The message is written for the person who asked for the run.
      class Refused < StandardError; end

      BATTLES = 500
      COMBATANTS = 20
      NAME_LENGTH = 60
      FEATS = 10
      # Distance is capped because the pathfinder gives up, slowly, on long open stretches.
      RANGES = {
        'num_simulations' => 1..BATTLES, 'max_rounds' => 1..100, 'distance' => 0..120, 'level' => 1..20,
        'count' => 1..COMBATANTS, 'ac' => 1..40, 'hp' => 1..2000, 'ability score' => 1..30
      }.freeze
      TYPES = (MemberFactory::CLASSES + MemberFactory::MONSTERS).freeze

      # Has to pass before the sweep is expanded, because the number of combinations multiplies.
      def check_sweep(payload)
        refuse('The simulation is not valid') unless payload.is_a?(Hash)
        variables = payload['variables'] || {}
        refuse('Sweep variables are not valid') unless variables.is_a?(Hash)
        variables.each { |name, values| check_variable(name, values) }
        refuse_battles if variables.values.map(&:size).inject(1, :*) > BATTLES
      end

      def check(scenarios)
        scenarios.each { |scenario| check_scenario(scenario) }
        refuse_battles if scenarios.sum { |scenario| scenario['num_simulations'] || 100 } > BATTLES
      end

      private

      def refuse(message)
        raise Refused, message
      end

      def refuse_battles
        refuse("A run can have up to #{BATTLES} battles, counting every combination of a sweep")
      end

      def check_variable(name, values)
        valid = values.is_a?(Array) && values.any? && values.all? do |value|
          value.is_a?(Integer) || (value.is_a?(String) && value.length <= NAME_LENGTH)
        end
        refuse("Values of #{name[0, NAME_LENGTH]} must be a list of whole numbers or short texts") unless valid
      end

      def check_scenario(scenario)
        %w[num_simulations max_rounds distance level].each { |field| check_number(field, scenario[field]) }
        members = teams_of(scenario).flat_map { |team| check_team(team) }
        refuse("A battle can have up to #{COMBATANTS} combatants") if members.size > COMBATANTS
        members.uniq.each { |member| check_member(member) }
      end

      def teams_of(scenario)
        teams = scenario['teams']
        return teams if teams.is_a?(Array) && teams.size == 2 && teams.all?(Hash)

        refuse('A simulation needs two teams')
      end

      # Missing values get a default. Only fields the engine converts itself may be text.
      def check_number(field, value, text: false)
        return if value.nil?

        number = text ? Integer(value, exception: false) : value
        range = RANGES.fetch(field)
        return if number.is_a?(Integer) && range.cover?(number)

        refuse("#{field.tr('_', ' ').capitalize} must be a whole number from #{range.min} to #{range.max}")
      end

      def check_team(team)
        check_name(team['name'])
        check_number('count', team['count'], text: true)
        members = team['template'] ? [team['template']] * (team['count'] || 1).to_i : team['members']
        return members if members.is_a?(Array) && members.any?

        refuse('Each team needs at least one combatant')
      end

      def check_member(member)
        refuse('A combatant is not valid') unless member.is_a?(Hash)
        check_name(member['name'])
        %w[ac hp].each { |field| check_number(field, member[field], text: true) }
        check_abilities(member['abilities'] || {})
        check_choices(*member.values_at('name', 'type', 'feats'))
      end

      def check_choices(name, type, feats)
        refuse("Choose a class or monster for #{name}") unless TYPES.include?(type)
        refuse("#{name} has too many feats") if Array(feats).size > FEATS
      end

      def check_abilities(abilities)
        refuse('Ability scores are not valid') unless abilities.is_a?(Hash)
        abilities.each_value do |score|
          refuse('Fill in every ability score') if score.nil?
          check_number('ability score', score)
        end
      end

      def check_name(name)
        return if name.is_a?(String) && name.length.between?(1, NAME_LENGTH)

        refuse("Names must be 1 to #{NAME_LENGTH} characters")
      end
    end
  end
end
