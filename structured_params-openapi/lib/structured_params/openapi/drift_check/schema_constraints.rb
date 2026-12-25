# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  module OpenAPI
    class DriftCheck
      # Reads the constraints of a resolved property schema (without +$ref+) into a Hash:
      # +:enum+ is an Array of cast values, +:min_length+ / +:max_length+ / +:min_items+ /
      # +:max_items+ are Integers, and +:minimum+ / +:maximum+ are Bounds pairs. A constraint
      # that is absent, or that allows everything (+minLength: 0+), has no key.
      module SchemaConstraints
        # The constraints that apply to each schema type, with their OpenAPI keywords.
        KEYWORDS = {
          string: { enum: 'enum', min_length: 'minLength', max_length: 'maxLength' },
          integer: { enum: 'enum', minimum: 'minimum', maximum: 'maximum' },
          number: { enum: 'enum', minimum: 'minimum', maximum: 'maximum' },
          boolean: { enum: 'enum' },
          array: { min_items: 'minItems', max_items: 'maxItems' }
        }.freeze #: Hash[Symbol, Hash[Symbol, String]]

        class << self
          #: (Hash[untyped, untyped], Symbol, ActiveModel::Type::Value) -> Hash[Symbol, untyped]
          def read(schema, type, attribute_type)
            constraints = {
              enum: enum(schema, type, attribute_type),
              min_length: positive(fetch(schema, 'minLength')),
              max_length: fetch(schema, 'maxLength'),
              min_items: positive(fetch(schema, 'minItems')),
              max_items: fetch(schema, 'maxItems'),
              minimum: Bounds.lower(limits(schema, 'minimum', 'exclusiveMinimum'), integer: type == :integer),
              maximum: Bounds.upper(limits(schema, 'maximum', 'exclusiveMaximum'), integer: type == :integer)
            }
            constraints.slice(*KEYWORDS.fetch(type, {}).keys).compact
          end

          # Whether the schema has a constraint of any type. Like +read+, it leaves out the ones
          # that allow everything.
          #: (Hash[untyped, untyped]) -> bool
          def any?(schema)
            sizes = [positive(fetch(schema, 'minLength')), fetch(schema, 'maxLength'),
                     positive(fetch(schema, 'minItems')), fetch(schema, 'maxItems')]
            limits = limits(schema, 'minimum', 'exclusiveMinimum') + limits(schema, 'maximum', 'exclusiveMaximum')
            lists = enum_lists(schema).reject { |list| [true, false].difference(list).empty? }

            [sizes.compact, limits, lists].any?(&:any?)
          end

          private

          # +null+ only says that the property is nullable, and a boolean enum with both values
          # allows everything. With both +const+ and +enum+, a value has to satisfy both.
          #: (Hash[untyped, untyped], Symbol, ActiveModel::Type::Value) -> Array[untyped]?
          def enum(schema, type, attribute_type)
            lists = enum_lists(schema)
            return if lists.empty?

            values = lists.map { |list| cast(list, attribute_type) }.reduce(:&).uniq
            values unless type == :boolean && values.size == 2
          end

          #: (Hash[untyped, untyped]) -> Array[Array[untyped]]
          def enum_lists(schema)
            [fetch(schema, 'enum'), [fetch(schema, 'const')]].grep(Array).map(&:compact).reject(&:empty?)
          end

          #: (Array[untyped], ActiveModel::Type::Value) -> Array[untyped]
          def cast(values, attribute_type)
            values.map { |value| attribute_type.type == :string ? value.to_s : attribute_type.cast(value) }
          end

          # OpenAPI 3.0 writes an exclusive limit as +minimum: 0, exclusiveMinimum: true+, and
          # 3.1 as +exclusiveMinimum: 0+.
          #: (Hash[untyped, untyped], String, String) -> Array[[Numeric, bool]]
          def limits(schema, keyword, exclusive_keyword)
            limit = fetch(schema, keyword)
            exclusive = fetch(schema, exclusive_keyword)
            pairs = [] #: Array[[Numeric, bool]]
            pairs << [limit, exclusive == true] if limit.is_a?(Numeric)
            pairs << [exclusive, true] if exclusive.is_a?(Numeric)
            pairs
          end

          #: (untyped) -> untyped
          def positive(value)
            value unless value == 0 # rubocop:disable Style/NumericPredicate
          end

          #: (Hash[untyped, untyped], String) -> untyped
          def fetch(schema, keyword)
            schema.fetch(keyword) { schema[keyword.to_sym] }
          end
        end
      end
    end
  end
end
