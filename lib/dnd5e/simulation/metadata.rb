# frozen_string_literal: true

require_relative '../core/feat_registry'
require_relative '../core/schema_registry'
require_relative '../core/subclass_registry'
require_relative '../core/weapon_registry'
require_relative 'member_factory'

module Dnd5e
  module Simulation
    # The choices the UI offers when someone builds a scenario.
    module Metadata
      FIGHTING_STYLES = %w[archery defense dueling great_weapon_fighting protection two_weapon_fighting].freeze
      MANEUVERS = %w[menacing_attack trip_attack pushing_attack precision_attack].freeze

      module_function

      def build(validate_schema: true)
        combatants.merge(equipment).merge(
          feats: Core::FeatRegistry.all_keys, fighting_styles: FIGHTING_STYLES, maneuvers: MANEUVERS,
          ui_schema: Core::SchemaRegistry.load_ui_schema(validate: validate_schema)
        )
      end

      def combatants
        classes = MemberFactory::CLASSES
        monsters = MemberFactory::MONSTERS
        subclasses = classes.to_h { |name| [name.to_sym, []] }.merge(Core::SubclassRegistry.all_by_class)
        { classes: classes, subclasses: subclasses, monsters: monsters,
          types: { classes: classes, monsters: monsters } }
      end

      def equipment
        { weapons: Core::WeaponRegistry.all_keys, armor: Core::ArmorRegistry.all_keys - ['shield'],
          shields: ['shield'] }
      end
    end
  end
end
