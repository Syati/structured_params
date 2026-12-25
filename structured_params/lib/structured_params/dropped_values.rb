# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  # Strong Parameters drops values of the wrong type given for objects and arrays, such as
  # address: "x" or tags: "x", so nothing would be left to report. This puts them back
  # into the permitted Hash. They cannot be cast, so they become nil and Params#valid? adds
  # an :invalid error, as for a plain Hash.
  #
  # Hashes that were not permitted are never put back into an object. Blank strings in arrays are
  # still dropped: Rails forms send them for an empty selection.
  module DroppedValues
    class << self
      #: (singleton(Params), ActionController::Parameters, Hash[untyped, untyped]) -> Hash[untyped, untyped]
      def restore(parameter_class, source, permitted)
        parameter_class.attribute_types.each do |name, type|
          next unless type.is_a?(Type::Object) || type.is_a?(Type::Array)

          raw = source[name]
          next if raw.nil?

          value = restore_value(type, raw, permitted[name])
          permitted[name] = value unless value.nil?
        end
        permitted
      end

      private

      #: (untyped, untyped, untyped) -> untyped
      def restore_value(type, raw, permitted)
        return restore_object(type, raw, permitted) unless type.is_a?(Type::Array)
        # A valid array that is not permitted was left out on purpose
        return type.scalar_array?(raw) ? permitted : raw unless type.item_type_is_structured_params_object?

        item_type = type.item_type
        elements = item_type.index_keyed_hash?(raw) ? raw.values : raw
        return restore_object(item_type, raw, permitted) unless elements.is_a?(::Array)

        restore_elements(item_type, elements, permitted) unless permitted.nil?
      end

      #: (untyped, untyped, untyped) -> untyped
      def restore_object(type, raw, permitted)
        case raw
        when ActionController::Parameters
          return permitted unless permitted.is_a?(Hash)

          # An index-keyed hash is not an object, so casting makes it nil
          type.castable?(raw) ? restore(type.value_class, raw, permitted) : raw
        when ::Array then permitted
        else permitted.nil? ? raw : permitted
        end
      end

      # Strong Parameters keeps the hashes in order, so they are matched by position
      #: (untyped, ::Array[untyped], untyped) -> ::Array[untyped]
      def restore_elements(item_type, elements, permitted)
        hashes = permitted.is_a?(Hash) ? permitted.values : permitted.dup
        elements.reject { |element| element == '' }.map do |element|
          element.is_a?(ActionController::Parameters) ? restore_object(item_type, element, hashes.shift) : element
        end
      end
    end
  end
  private_constant :DroppedValues
end
