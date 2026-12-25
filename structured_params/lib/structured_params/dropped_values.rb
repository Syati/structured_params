# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  # Strong Parameters drops values of the wrong type given for objects and arrays, such as
  # address: "x" or tags: "x", so nothing would be left to report. This puts them back
  # into the permitted Hash. They cannot be cast, so they become nil and Params#valid? adds
  # an :invalid error, as for a plain Hash.
  #
  # Only attributes in the permit list are restored, and hashes that were not permitted are never
  # put back into an object. Empty strings in arrays of objects are still dropped: Rails forms
  # send them for an empty selection.
  module DroppedValues
    class << self
      # +filters+ is the permit list that +permitted+ was built with
      #: (singleton(Params), ActionController::Parameters, Hash[untyped, untyped], untyped) -> Hash[untyped, untyped]
      def restore(parameter_class, source, permitted, filters)
        nested_filters(filters).each do |name, nested|
          type = parameter_class.attribute_types[name]
          raw = source[name]
          next if raw.nil?

          value = restore_value(type, raw, permitted[name], nested)
          permitted[name] = value unless value.nil?
        end
        permitted
      end

      private

      # The entries of a permit list that are objects or arrays, e.g. { "address" => [:city], "tags" => [] }
      #: (untyped) -> Hash[String, untyped]
      def nested_filters(filters)
        [filters].flatten.grep(Hash).reduce({}) { |result, filter| result.merge(filter.stringify_keys) }
      end

      #: (untyped, untyped, untyped, untyped) -> untyped
      def restore_value(type, raw, permitted, filters)
        case type
        when Type::Object then restore_object(type, raw, permitted, filters)
        when Type::Array then restore_array(type, raw, permitted, filters)
        else permitted
        end
      end

      #: (untyped, untyped, untyped, untyped) -> untyped
      def restore_array(type, raw, permitted, filters)
        return type.scalar_array?(raw) ? permitted : raw unless type.item_type_is_structured_params_object?

        item_type = type.item_type
        elements = item_type.index_keyed_hash?(raw) ? raw.values : raw
        return restore_object(item_type, raw, permitted, filters) unless elements.is_a?(::Array)

        restore_elements(item_type, elements, permitted, filters)
      end

      #: (untyped, untyped, untyped, untyped) -> untyped
      def restore_object(type, raw, permitted, filters)
        return permitted.nil? ? raw : permitted unless raw.is_a?(ActionController::Parameters)
        return permitted unless permitted.is_a?(Hash)
        # An index-keyed hash is not an object, so casting makes it nil
        return raw unless type.castable?(raw)
        # Strong Parameters keeps only the numeric keys when they are mixed with attribute names
        return permitted if type.index_keyed_hash?(permitted)

        restore(type.value_class, raw, permitted, filters)
      end

      # Strong Parameters keeps the hashes in order, so they are matched by position.
      # If their number differs, an overridden permit changed them, and its result is used as is.
      #: (untyped, ::Array[untyped], untyped, untyped) -> untyped
      def restore_elements(item_type, elements, permitted, filters)
        hashes = permitted.is_a?(Hash) ? permitted.values : Array(permitted)
        return permitted unless hashes.size == elements.grep(ActionController::Parameters).size

        hashes = hashes.each
        elements.reject { |element| element == '' }.map do |element|
          next element unless element.is_a?(ActionController::Parameters)

          restore_object(item_type, element, hashes.next, filters)
        end
      end
    end
  end
  private_constant :DroppedValues
end
