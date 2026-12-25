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
          minimum: 'numericality', maximum: 'numericality'
        }.freeze #: Hash[Symbol, String]

        # See ValidatorConstraints for +items+.
        #: (Hash[untyped, untyped], ValidatorConstraints, Symbol, ActiveModel::Type::Value, ?items: bool) -> void
        def initialize(schema, validations, type, attribute_type, items: false)
          @type = type
          @names = items ? %i[enum] : SchemaConstraints::KEYWORDS.fetch(type, {}).keys
          @expected = SchemaConstraints.read(schema, type, attribute_type)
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
              yield :unsupported, "#{keyword(name)} cannot be compared, because the #{VALIDATIONS.fetch(name)} " \
                                  'validation is conditional, allows blank values or is computed at run time'
              next
            end

            next if implied_by_presence?(name, @expected[name], @actual[name])

            kind, message = compare(name, @expected[name], @actual[name])
            yield kind, message if kind && message
          end
        end

        private

        #: (Symbol) -> bool
        def undetermined?(name)
          return true if @validations.undetermined.include?(name)

          # A conditional +presence+ may be what enforces +minLength: 1+.
          minimum_size?(name) && @expected[name] == 1 && !@actual.key?(name) && @validations.presence.nil?
        end

        # A validation that cannot be read only rejects more values, so what the others already
        # reject is a mismatch in any case.
        #: (Symbol) -> bool
        def stricter_than_schema?(name)
          expected = @expected[name]
          actual = @actual[name]
          return false if actual.nil? || implied_by_presence?(name, expected, actual)
          return @expected.empty? if expected.nil? # an enum may stand for a range, and the other way round

          !same?(name, expected, @validations.tightest(name, [expected, actual]))
        end

        # For integers, +enum: [1, 2, 3]+ and +1..3+ say the same thing.
        #: () -> void
        def drop_equivalent_range
          return unless @type == :integer
          return unless range_equals_enum?(@expected, @actual) || range_equals_enum?(@actual, @expected)

          @expected = {}
          @actual = {}
        end

        #: (Hash[Symbol, untyped], Hash[Symbol, untyped]) -> bool
        def range_equals_enum?(range, enum)
          return false unless range.keys.sort == %i[maximum minimum]
          return false unless enum.keys - limits_implied_by_enum(enum) == %i[enum]

          minimum, maximum = range.values_at(:minimum, :maximum).map(&:first)
          values = integers(enum.fetch(:enum))
          values.minmax == [minimum, maximum] && values.size == maximum - minimum + 1
        end

        # Members that are not integers, such as +1.5+, never match an integer attribute.
        #: (Array[untyped]) -> Array[Numeric]
        def integers(values)
          values.grep(Numeric).select { |value| (value % 1).zero? }.uniq(&:to_i)
        end

        # A limit that every enum value satisfies adds nothing, so the other side may leave it out.
        #: () -> void
        def drop_limits_implied_by_enum
          [[@expected, @actual], [@actual, @expected]].each do |constraints, others|
            (limits_implied_by_enum(constraints) - others.keys).each { |name| constraints.delete(name) }
          end
        end

        #: (Hash[Symbol, untyped]) -> Array[Symbol]
        def limits_implied_by_enum(constraints)
          values = constraints[:enum]
          return [] unless values&.all?(Numeric)

          (constraints.keys & %i[minimum maximum]).select do |name|
            values.all? { |value| within?(name, value, *constraints[name]) }
          end
        end

        #: (Symbol, untyped, untyped, bool) -> bool
        def within?(name, value, limit, exclusive)
          return !exclusive if value == limit

          name == :minimum ? value > limit : value < limit
        end

        # +presence+ already rejects +""+ and +[]+, so a minimum of 1 adds nothing on either side.
        #: (Symbol, untyped, untyped) -> bool
        def implied_by_presence?(name, expected, actual)
          return false unless minimum_size?(name) && @validations.presence

          [expected, actual].all? { |value| [nil, 1].include?(value) }
        end

        #: (Symbol) -> bool
        def minimum_size?(name)
          %i[min_length min_items].include?(name)
        end

        #: (Symbol, untyped, untyped) -> [Symbol, String]?
        def compare(name, expected, actual)
          return if same?(name, expected, actual)

          schema = "schema #{keyword(name)} #{format_value(name, expected)}"
          validation = "#{VALIDATIONS.fetch(name)} validation #{format_value(name, actual)}"
          if actual.nil?
            [:missing_constraint, "#{schema} has no matching #{VALIDATIONS.fetch(name)} validation"]
          elsif expected.nil?
            [:unexpected_constraint, "#{validation} has no matching schema #{keyword(name)}"]
          else
            [:constraint_mismatch, "#{schema} does not match #{validation}"]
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
          when :minimum, :maximum then format_limit(name, *value) if value
          else value.to_s
          end.to_s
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
