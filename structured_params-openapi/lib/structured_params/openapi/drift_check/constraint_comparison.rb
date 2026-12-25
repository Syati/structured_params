# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  module OpenAPI
    class DriftCheck
      # Compares the constraints of one property schema with the validations of its attribute.
      class ConstraintComparison
        # @rbs @type: Symbol
        # @rbs @names: Array[Symbol]
        # @rbs @expected: Hash[Symbol, untyped]
        # @rbs @actual: Hash[Symbol, untyped]
        # @rbs @validations: ValidatorConstraints

        VALIDATIONS = {
          enum: 'inclusion', min_length: 'length', max_length: 'length', min_items: 'length', max_items: 'length',
          minimum: 'numeric limit', maximum: 'numeric limit'
        }.freeze #: Hash[Symbol, String]

        LIMITS = %i[minimum maximum].freeze #: Array[Symbol]

        #: (Hash[untyped, untyped], ValidatorConstraints) -> void
        def initialize(schema, validations)
          @type = validations.type
          @names = validations.items ? %i[enum] : SchemaConstraints::KEYWORDS.fetch(@type, {}).keys
          @expected = SchemaConstraints.read(schema, @type, validations.attribute_type)
          @validations = validations
          @actual = @validations.to_h
          drop_equivalent_range
          drop_limits_implied_by_enum
        end

        # Yields the kind and message of each finding; the kind is +:unsupported+ for a
        # constraint that cannot be compared.
        #: () { (Symbol, String) -> void } -> void
        def each_finding
          @names.each do |name|
            if undetermined?(name) && !stricter_than_schema?(name)
              yield :unsupported, "#{keyword(name)} cannot be compared, because a validation that may set it is " \
                                  'conditional, allows blank values, is computed at run time or uses a range that ' \
                                  'cannot be compared'
              next
            end

            next if implied_by_presence?(name)

            kind, message = compare(name, @expected[name], @actual[name])
            yield kind, message if kind && message
          end
        end

        private

        #: (Symbol) -> bool
        def undetermined?(name)
          return true if @validations.undetermined.include?(name) || other_form_undetermined?(name)

          # A conditional +presence+ may be what enforces +minLength: 1+.
          minimum_size?(name) && @expected[name] == 1 && !@actual.key?(name) && @validations.presence.nil?
        end

        # An +inclusion+ that cannot be read may be the range that the schema writes as limits, and
        # for integers, limits that cannot be read may be the schema's enum.
        #: (Symbol) -> bool
        def other_form_undetermined?(name)
          return false if !@expected.key?(name) || @actual.key?(name)

          others = { minimum: %i[enum], maximum: %i[enum], enum: (LIMITS if @type == :integer) }[name]
          unread = Array(others) - @actual.keys
          unread.any? && (unread - @validations.undetermined).empty?
        end

        # A validation that cannot be read only rejects more values, so what the others already
        # reject is a mismatch in any case.
        #: (Symbol) -> bool
        def stricter_than_schema?(name)
          expected = @expected[name]
          actual = @actual[name]
          return false if actual.nil? || implied_by_presence?(name)
          return @expected.empty? if expected.nil? # an enum may stand for a range, and the other way round

          !same?(name, expected, @validations.tightest(name, [expected, actual]))
        end

        # For integers, +enum: [1, 2, 3]+ and +1..3+ say the same thing, as do +const: 5+ and
        # +equal_to: 5+ for any number.
        #: () -> void
        def drop_equivalent_range
          return unless range_equals_enum?(@expected, @actual) || range_equals_enum?(@actual, @expected)

          @expected = {}
          @actual = {}
        end

        #: (Hash[Symbol, untyped], Hash[Symbol, untyped]) -> bool
        def range_equals_enum?(range, enum)
          values = enum.fetch(:enum, [])
          return false unless range.keys.sort == LIMITS.sort && enum.keys - limits_implied_by(values, enum) == %i[enum]

          same_values?(values, *range.values_at(*LIMITS))
        end

        #: (Array[untyped], [untyped, bool], [untyped, bool]) -> bool
        def same_values?(values, minimum, maximum)
          return minimum == maximum && minimum == [values.first, false] if values.uniq.one?

          @type == :integer && integers(values) == (minimum.first..maximum.first)
        end

        # The integers among +values+ as a range, unless some are missing in between. Members that
        # are not integers, such as +1.5+, never match an integer attribute.
        #: (Array[untyped]) -> Range[Integer]?
        def integers(values)
          values = values.grep(Numeric).select { |value| (value % 1).zero? }.map(&:to_i).uniq
          first, last = values.minmax
          first..last if first && last && values.size == last - first + 1
        end

        # A limit that every value of either enum satisfies adds nothing, so the other side may
        # leave it out. A difference between the enums is reported on its own.
        #: () -> void
        def drop_limits_implied_by_enum
          enums = [@expected[:enum], @actual[:enum]].compact
          [[@expected, @actual], [@actual, @expected]].each do |constraints, others|
            implied = enums.flat_map { |values| limits_implied_by(values, constraints) }
            (implied - others.keys).each { |name| constraints.delete(name) }
          end
        end

        #: (Array[untyped], Hash[Symbol, untyped]) -> Array[Symbol]
        def limits_implied_by(values, constraints)
          constraints.keys.select do |name|
            values.all? { |value| within?(name, value, constraints[name]) }
          end - %i[enum]
        end

        #: (Symbol, untyped, untyped) -> bool
        def within?(name, value, limit)
          case name
          when :min_length then value.is_a?(String) && value.length >= limit
          when :max_length then value.is_a?(String) && value.length <= limit
          when :minimum, :maximum then value.is_a?(Numeric) && within_bound?(name, value, *limit)
          else false
          end
        end

        #: (Symbol, untyped, untyped, bool) -> bool
        def within_bound?(name, value, limit, exclusive)
          return !exclusive if value == limit

          name == :minimum ? value > limit : value < limit
        end

        # +presence+ already rejects +""+ and +[]+, so a minimum of 1 adds nothing on either side.
        #: (Symbol) -> bool
        def implied_by_presence?(name)
          return false unless minimum_size?(name) && @validations.presence

          [@expected[name], @actual[name]].all? { |value| [nil, 1].include?(value) }
        end

        #: (Symbol) -> bool
        def minimum_size?(name)
          SchemaConstraints::MINIMUM_SIZES.include?(name)
        end

        #: (Symbol, untyped, untyped) -> [Symbol, String]?
        def compare(name, expected, actual)
          return if same?(name, expected, actual)

          schema = "schema #{keyword(name)}"
          validation = "#{VALIDATIONS.fetch(name)} validation"
          if actual.nil?
            [:missing_constraint, "#{schema} #{format_value(name, expected)} has no matching #{validation}"]
          elsif expected.nil?
            [:unexpected_constraint, "#{validation} #{format_value(name, actual)} has no matching #{schema}"]
          else
            [:constraint_mismatch, "#{schema} #{format_value(name, expected)} does not match " \
                                   "#{validation} #{format_value(name, actual)}"]
          end
        end

        # Enum values are compared with +==+, as +inclusion+ does, and regardless of their order.
        #: (Symbol, untyped, untyped) -> bool
        def same?(name, expected, actual)
          return expected == actual if expected.nil? || actual.nil? || name != :enum

          expected.all? { |value| actual.include?(value) } && actual.all? { |value| expected.include?(value) }
        end

        #: (Symbol) -> String
        def keyword(name)
          SchemaConstraints::KEYWORDS.fetch(@type).fetch(name)
        end

        #: (Symbol, untyped) -> String
        def format_value(name, value)
          case name
          when :enum then value.inspect
          when :minimum, :maximum then format_limit(name, *value)
          else value.to_s
          end
        end

        #: (Symbol, untyped, bool) -> String
        def format_limit(name, value, exclusive)
          value = value.to_s('F') if value.is_a?(BigDecimal)
          "(#{name == :minimum ? '>' : '<'}#{'=' unless exclusive} #{value})"
        end
      end
    end
  end
end
