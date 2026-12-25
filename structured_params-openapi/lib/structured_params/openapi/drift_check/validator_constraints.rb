# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  module OpenAPI
    class DriftCheck
      # Reads the validations of one attribute into the same form as SchemaConstraints.
      # +validates_raw+ validations are included.
      class ValidatorConstraints
        # @rbs @type: Symbol
        # @rbs @items: bool
        # @rbs @attribute_type: ActiveModel::Type::Value
        # @rbs @validators: Array[[untyped, bool]]
        # @rbs @found: Hash[Symbol, Array[untyped]]

        # Options that let a validation be skipped as a whole.
        CONDITIONS = %i[if unless on except_on].freeze #: Array[Symbol]

        # Constraints that a blank value would violate.
        REJECTING_BLANK = %i[enum min_length min_items].freeze #: Array[Symbol]

        # Options of the numericality and comparison validators: the constraints they set, and
        # whether the limit is exclusive.
        LIMITS = {
          greater_than: [%i[minimum], true],
          greater_than_or_equal_to: [%i[minimum], false],
          less_than: [%i[maximum], true],
          less_than_or_equal_to: [%i[maximum], false],
          equal_to: [%i[minimum maximum], false]
        }.freeze #: Hash[Symbol, [Array[Symbol], bool]]

        class << self
          # Whether the attribute has a validation that may set a constraint. See +initialize+ for +items+.
          #: (singleton(StructuredParams::Params), Symbol, ?items: bool) -> bool
          def any?(parameter_class, attribute, items: false)
            [attribute, :"#{attribute}_before_type_cast"].any? do |name|
              parameter_class._validators.fetch(name, []).any? do |validator|
                next validator.kind == :inclusion if items

                %i[inclusion length].include?(validator.kind) ||
                  (%i[numericality comparison].include?(validator.kind) &&
                    [*LIMITS.keys, :in].intersect?(validator.options.keys))
              end
            end
          end
        end

        # Constraints whose validation is conditional or computed at run time, so its effect
        # cannot be read from the class.
        attr_reader :undetermined #: Array[Symbol]

        # +type+ is the schema type. With +items+, an array attribute is read as its elements:
        # +type+ and +attribute_type+ are those of the elements, and only +:enum+ is meaningful,
        # because +inclusion+ is the one standard validation that applies to each element.
        #: (singleton(StructuredParams::Params), Symbol, Symbol, ActiveModel::Type::Value, ?items: bool) -> void
        def initialize(parameter_class, attribute, type, attribute_type, items: false)
          @type = type
          @items = items
          @attribute_type = attribute_type
          @undetermined = []
          @found = Hash.new { |hash, key| hash[key] = [] }
          @validators = { attribute => false, :"#{attribute}_before_type_cast" => true }.flat_map do |name, raw|
            parameter_class._validators.fetch(name, []).map { |validator| [validator, raw] }
          end
          @validators.each { |validator, raw| read(validator, raw) }
        end

        #: () -> Hash[Symbol, untyped]
        def to_h
          @found.to_h { |name, values| [name, tightest(name, values)] }.compact
        end

        # Whether +presence+ rejects blank values: +true+, +false+, or +nil+ when it is conditional.
        # +allow_nil+ still rejects +""+ and +[]+.
        #: () -> bool?
        def presence
          validators = @validators.map(&:first).select do |validator|
            validator.kind == :presence && !validator.options[:allow_blank]
          end
          return true if validators.any? { |validator| !conditional?(validator) }

          validators.empty? ? false : nil
        end

        # Several validations of the same attribute all have to pass, so the strictest one counts.
        #: (Symbol, Array[untyped]) -> untyped
        def tightest(name, values)
          case name
          when :enum then values.reduce { |left, right| left.select { |value| right.include?(value) } }
          when :minimum then Bounds.lower(values, integer: @type == :integer)
          when :maximum then Bounds.upper(values, integer: @type == :integer)
          when :min_length, :min_items then values.max
          else values.min
          end
        end

        private

        #: (untyped, bool) -> void
        def read(validator, raw)
          case validator.kind
          when :inclusion then read_inclusion(validator, raw)
          when :length then read_length(validator)
          when :numericality, :comparison then read_limits(validator)
          end
        end

        #: (untyped, bool) -> void
        def read_inclusion(validator, raw)
          members = validator.options[:in] || validator.options[:within]
          case members
          when Range then numeric? && !@items ? read_range(validator, members) : undetermine(:enum)
          when Enumerable then add_enum(validator, member_values(members, raw), raw)
          else undetermine(:enum)
          end
        end

        # +inclusion+ looks at the keys of a Hash. A Hash or a Set looks values up with +eql?+, so
        # +Set[1.0]+ never includes the integer 1. Members like that are left out, because the
        # comparison uses +==+.
        #: (untyped, bool) -> Array[untyped]
        def member_values(members, raw)
          values = (members.is_a?(Hash) ? members.keys : members.to_a).compact
          return values if raw || !(members.is_a?(Hash) || members.is_a?(Set))

          values.reject do |value|
            cast = cast(value)
            cast == value && !cast.eql?(value)
          end
        end

        # Some types raise for a value they do not support, such as a Symbol for +:float+. Such a
        # value never matches the attribute, so it is kept as it is and shows up as a mismatch.
        #: (untyped) -> untyped
        def cast(value)
          @attribute_type.cast(value)
        rescue NoMethodError, TypeError, ArgumentError
          value
        end

        # +validates_raw+ compares the input before the cast, so +"1"+ there stands for 1.
        #: (untyped, Array[untyped], bool) -> void
        def add_enum(validator, values, raw)
          values = values.map { |value| cast(value) } if raw
          add(validator, :enum, values) unless any_boolean?(values)
        end

        # +inclusion: { in: [true, false] }+ is how Rails requires a boolean, not a constraint.
        #: (Array[untyped]) -> bool
        def any_boolean?(values)
          @type == :boolean && [true, false].all? { |value| values.include?(value) }
        end

        #: (untyped) -> void
        def read_length(validator)
          names = @type == :array ? %i[min_items max_items] : %i[min_length max_length]
          names.zip(%i[minimum maximum]).each do |name, option|
            validator.options.values_at(option, :is).compact.each { |value| add_length(validator, name, value) }
          end
        end

        #: (untyped, Symbol, untyped) -> void
        def add_length(validator, name, value)
          return undetermine(name) unless value.is_a?(Numeric)
          return if REJECTING_BLANK.include?(name) ? value <= 0 : value == Float::INFINITY # allows every length

          add(validator, name, value)
        end

        #: (untyped) -> void
        def read_limits(validator)
          return unless numeric?

          LIMITS.each do |option, (names, exclusive)|
            next unless validator.options.key?(option)

            names.each { |name| add_limit(validator, name, validator.options[option], exclusive) }
          end
          read_range(validator, validator.options[:in]) if validator.options.key?(:in)
        end

        #: (untyped, untyped) -> void
        def read_range(validator, range)
          return undetermine(:minimum, :maximum) unless range.is_a?(Range)

          add_limit(validator, :minimum, range.begin, false) if range.begin
          add_limit(validator, :maximum, range.end, range.exclude_end?) if range.end
        end

        #: (untyped, Symbol, untyped, bool) -> void
        def add_limit(validator, name, value, exclusive)
          value.is_a?(Numeric) ? add(validator, name, [value, exclusive]) : undetermine(name)
        end

        #: (untyped, Symbol, untyped) -> void
        def add(validator, name, value)
          return undetermine(name) if conditional?(validator) || lets_blank_through?(validator, name)

          @found[name] << value
        end

        #: (*Symbol) -> void
        def undetermine(*names)
          @undetermined |= names
        end

        #: (untyped) -> bool
        def conditional?(validator)
          CONDITIONS.any? { |option| validator.options.key?(option) }
        end

        # +allow_blank+ accepts +""+ or +[]+ although the constraint does not, unless +presence+
        # rejects it anyway. For a boolean, +false+ is blank. A blank input for the other types is
        # cast to +nil+, and a blank array has no elements to violate anything.
        #: (untyped, Symbol) -> bool
        def lets_blank_through?(validator, name)
          return false unless validator.options[:allow_blank] && REJECTING_BLANK.include?(name)

          !@items && %i[string array boolean].include?(@attribute_type.type) && !presence
        end

        #: () -> bool
        def numeric?
          %i[integer number].include?(@type)
        end
      end
    end
  end
end
