# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  # Custom errors collection that handles nested attribute names
  class Errors < ActiveModel::Errors
    # Override to_hash to maintain compatibility with ActiveModel::Errors by default
    # Add structured option to get nested structure for dot-notation attributes
    #: (?bool, ?structured: false) -> Hash[Symbol, Array[String]]
    #: (?bool, structured: bool) -> Hash[Symbol, untyped]
    # rubocop:disable-next Style/OptionalBooleanParameter
    def to_hash(full_messages = false, structured: false)
      if structured
        attribute_messages_hash = build_attribute_messages_hash(full_messages)
        build_nested_hash({}, attribute_messages_hash)
      else
        # Use default ActiveModel::Errors behavior
        super(full_messages)
      end
    end

    # Override as_json to support structured option
    # This maintains compatibility with ActiveModel::Errors while adding structured functionality
    #: (?{ ?full_messages: bool, ?structured: bool }?) -> Hash[Symbol, untyped]
    def as_json(options = nil)
      options ||= {}
      to_hash(options.fetch(:full_messages, false),
              structured: options.fetch(:structured, false))
    end

    # Override messages to support structured option
    # This maintains compatibility with ActiveModel::Errors while adding structured functionality
    #: (?structured: bool) -> Hash[Symbol, untyped]
    def messages(structured: false)
      hash = to_hash(false, structured: structured)
      hash.default = [].freeze
      hash.freeze
      hash
    end

    private

    # Build a hash with attribute names as keys and their error messages as values
    # This is used for to_hash(structured: true)
    #: (bool) -> Hash[Symbol, Array[String]]
    # rubocop:disable-next Style/OptionalBooleanParameter
    def build_attribute_messages_hash(full_messages = false)
      message_method = full_messages ? :full_message : :message

      group_by_attribute.transform_values do |error_list|
        error_list.map(&message_method)
      end
    end

    # Build a nested hash structure from flat dot-notation keys
    # Converts "address.postal_code" to {address: {postal_code: value}}
    #
    # When an attribute has both its own errors and nested ones, its own go under :base,
    # where errors added to :base of the nested object already are:
    # {address: {base: ["is invalid"], postal_code: ["can't be blank"]}}
    #: (Hash[untyped, untyped], Hash[Symbol, Array[String]], ?String) -> Hash[Symbol, untyped]
    def build_nested_hash(target_hash, flat_hash, separator = '.')
      flat_hash.each_with_object(target_hash) do |(key, value), result|
        # Navigate/create nested structure and use symbols for keys
        *prefix, last = key.to_s.split(separator).map(&:to_sym)
        parent = prefix.reduce(result) { |hash, k| nested_node(hash, k) }
        add_messages(parent, last, value)
      end
    end

    # Get the nested hash at key, moving messages already there to :base
    #: (Hash[Symbol, untyped], Symbol) -> Hash[Symbol, untyped]
    def nested_node(hash, key)
      node = hash[key]
      return node if node.is_a?(Hash)

      hash[key] = node ? { base: node } : {}
    end

    # Add messages at key, or to its :base if key already holds nested errors
    #: (Hash[Symbol, untyped], Symbol, Array[String]) -> void
    def add_messages(hash, key, messages)
      node = hash[key]
      return add_messages(node, :base, messages) if node.is_a?(Hash)

      hash[key] = node ? node + messages : messages
    end
  end
end
