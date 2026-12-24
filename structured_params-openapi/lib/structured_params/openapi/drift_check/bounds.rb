# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  module OpenAPI
    class DriftCheck
      # Numeric limits as +[value, exclusive]+ pairs, so that limits written differently can be
      # compared. For integers, +> 0+ and +>= 1+ become the same pair.
      module Bounds
        class << self
          #: (Array[[Numeric, bool]], integer: bool) -> [Numeric, bool]?
          def lower(bounds, integer:)
            finite = finite_bounds(bounds)
            finite = finite.map { |value, exclusive| [exclusive ? value.floor + 1 : value.ceil, false] } if integer
            finite.max_by { |value, exclusive| [value, exclusive ? 1 : 0] }
          end

          #: (Array[[Numeric, bool]], integer: bool) -> [Numeric, bool]?
          def upper(bounds, integer:)
            finite = finite_bounds(bounds)
            finite = finite.map { |value, exclusive| [exclusive ? value.ceil - 1 : value.floor, false] } if integer
            finite.min_by { |value, exclusive| [value, exclusive ? 0 : 1] }
          end

          private

          #: (Array[[Numeric, bool]]) -> Array[untyped]
          def finite_bounds(bounds)
            bounds.select { |value, _| value.finite? }
          end
        end
      end
    end
  end
end
