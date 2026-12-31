# frozen_string_literal: true

require_relative '../builders/character_builder'
require_relative '../builders/monster_builder'
require_relative '../core/feat_registry'
require_relative '../core/weapon_registry'
require_relative '../core/subclass_registry'

module Dnd5e
  module Simulation
    # Builds the combatant that one member of a JSON payload describes.
    class MemberFactory
      CLASSES = %w[fighter wizard rogue barbarian paladin monk ranger cleric bard druid sorcerer warlock].freeze
      MONSTERS = %w[goblin bugbear ogre].freeze

      def initialize(level)
        @level = level
      end

      def build(cfg)
        CLASSES.include?(cfg['type']) ? build_character(cfg) : build_monster(cfg)
      end

      private

      def build_monster(cfg)
        builder = Builders::MonsterBuilder.new(name: cfg['name'])
        builder.send("as_#{cfg['type']}") if MONSTERS.include?(cfg['type'])
        builder.with_ac(cfg['ac'].to_i) if cfg['ac']
        builder.with_hp(cfg['hp'].to_i) if cfg['hp']
        builder.build
      end

      def build_character(cfg)
        builder = Builders::CharacterBuilder.new(name: cfg['name'])
        abilities = (cfg['abilities'] || {}).transform_keys(&:to_sym)
        builder.send("as_#{cfg['type']}", level: @level, abilities: abilities)
        apply_options(builder, cfg)
        apply_equipment(builder, cfg)
        apply_feats(builder, cfg['feats'])
        builder.build
      end

      def apply_options(builder, cfg)
        subclass = cfg['subclass']
        builder.with_subclass(subclass, level: @level) if subclass && subclass != ''
        builder.with_fighting_style(cfg['fightingStyle']) if cfg['fightingStyle']
        return unless cfg['maneuvers'].is_a?(Array)

        # The strategy picks maneuvers itself, so the list only selects the strategy.
        builder.with_strategy(Core::Strategies::BattleMasterStrategy.new)
      end

      # Overrides the class defaults.
      def apply_equipment(builder, cfg)
        builder.with_weapon(cfg['weapon']) if cfg['weapon']
        builder.with_armor(cfg['armor']) if cfg['armor']
        builder.with_shield if cfg['shield']
      end

      def apply_feats(builder, feats)
        return unless feats.is_a?(Array)

        feats.each { |feat| builder.with_feature(Core::FeatRegistry.create(feat)) }
      end
    end
  end
end
