# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  # Provides i18n-aware human_attribute_name resolution for nested dot-notation
  # attributes (e.g. "hobbies.0.name").
  #
  # When included in a Params subclass, overrides +human_attribute_name+ so that
  # each segment of the path is resolved by the corresponding nested model class,
  # ensuring that child-model translations are respected instead of falling back
  # to the parent model's i18n context.
  #
  # == i18n keys
  #
  # You can customize how array indices and object nesting are rendered by
  # defining the following keys in your locale file:
  #
  #   ja:
  #     activemodel:
  #       errors:
  #         nested_attribute:
  #           array:  "%{parent} %{index} 番目の%{child}"
  #           array_item: "%{parent} %{index} 番目"
  #           object: "%{parent}の%{child}"
  #
  # If the class overrides +i18n_scope+, the keys are looked up in that scope first,
  # then in +activemodel+.
  #
  # Without these keys the defaults are (with array_index_base: 0):
  #   array  → "<parent> <index> <child>"   (e.g. "Hobbies 0 Name")
  #   array_item → "<parent> <index>"       (e.g. "Hobbies 0", an error on the element itself)
  #   object → "<parent> <child>"           (e.g. "Address Postal code")
  #
  # With array_index_base: 1 (human-friendly):
  #   array  → "Hobbies 1 Name"
  #
  # == Labelling array elements
  #
  # Define +item_label+ on the element class to show it instead of the index in
  # +full_messages+. A blank label falls back to the index.
  #
  #   class HobbyParams < StructuredParams::Params
  #     attribute :name, :string
  #     attribute :level, :integer
  #
  #     def item_label = name
  #   end
  #   # => "Hobbies Tennis Level is not included in the list"
  #
  # The formats are array_labeled (parent, label, child) and array_item_labeled
  # (parent, label); +index+ is available in both. Without these keys the parts are
  # joined with spaces; array and array_item are not used for labelled elements.
  module I18n
    extend ActiveSupport::Concern

    # Values are interpolated, never embedded, so that "%{...}" in a label is kept as is.
    DEFAULT_FORMATS = {
      array: '%<parent>s %<index>s %<child>s',
      array_labeled: '%<parent>s %<label>s %<child>s',
      array_item: '%<parent>s %<index>s',
      array_item_labeled: '%<parent>s %<label>s',
      object: '%<parent>s %<child>s'
    }.freeze #: Hash[Symbol, String]
    private_constant :DEFAULT_FORMATS

    class_methods do # rubocop:disable Metrics/BlockLength
      # Override human_attribute_name to resolve nested dot-notation paths.
      #
      # Flat attributes (no dot) are delegated to the default ActiveModel
      # behaviour unchanged.
      #
      # Example (en default, array_index_base: 0):
      #   human_attribute_name(:'hobbies.0.name') # => "Hobbies 0 Name"
      #
      # Example with i18n (ja) and array_index_base: 1:
      #   human_attribute_name(:'hobbies.0.name') # => "趣味 1 番目の名前"
      #
      # Pass the instance as +:base+ (as +full_messages+ does) to use the +item_label+ of array elements.
      #
      #: (Symbol | String, ?Hash[untyped, untyped]) -> String
      def human_attribute_name(attribute, options = {})
        parts = attribute.to_s.split('.')
        return super if parts.length == 1
        return super unless structured_attributes.key?(parts.first)

        *parent, last = parts
        if last.match?(/\A\d+\z/)
          parent_label = human_attribute_name(parent.join('.'), options.slice(:locale, :base))
          return build_nested_label(parent_label, parts, nil, options)
        end

        resolve_nested_human_attribute_name(parts, options)
      end

      private

      # Walk +parts+ (e.g. ["hobbies", "0", "name"]) and build a human-readable
      # label by delegating each segment to the appropriate nested class.
      #
      # Only +:locale+ is forwarded to inner +human_attribute_name+ calls.
      # Options such as +:default+ are specific to the outer call (e.g. from
      # +full_messages+) and must not bleed into individual segment lookups,
      # where they would replace the segment's own translation fallback.
      #
      #: (Array[String], Hash[untyped, untyped]) -> String
      def resolve_nested_human_attribute_name(parts, options)
        label = nil
        klass = self
        inner_opts = options.slice(:locale)

        attr_segments(parts).each do |item_path, attr|
          human = klass&.human_attribute_name(attr, inner_opts) || attr.humanize
          label = build_nested_label(label, item_path, human, options)
          klass &&= klass.structured_attributes[attr]
        end

        label || parts.last.humanize
      end

      # item_label of the array element at +item_path+ (e.g. ["hobbies", "0"]), or nil
      # if +base+ is not given, there is no such element, or the label is blank.
      #
      #: (Array[String], untyped) -> String?
      def item_label_at(item_path, base)
        return unless base.is_a?(self)

        item = item_path.reduce(base) { |node, part| nested_value(node, part) }
        # Not respond_to?: ActiveModel's serializes the whole item when the method is missing
        item.item_label.to_s.presence if item.class.method_defined?(:item_label)
      end

      # Element of an array, or the cast value of a structured attribute
      #: (untyped, String) -> untyped
      def nested_value(node, part)
        case node
        when Array then node[part.to_i]
        # Same reader as validation, so that indices match even if the public one is overridden
        when Params then node.send(:attribute, part) if node.class.structured_attributes.key?(part)
        end
      end

      # Convert a parts array into (item_path_or_nil, attr) pairs, where item_path
      # is the path of the array element that has attr.
      #
      #   attr_segments(["hobbies", "0", "name"])
      #   #=> [[nil, "hobbies"], [["hobbies", "0"], "name"]]
      #   attr_segments(["address", "postal_code"])
      #   #=> [[nil, "address"], [nil, "postal_code"]]
      #
      #: (Array[String]) -> Array[[Array[String]?, String]]
      def attr_segments(parts)
        item_path = nil
        parts.each_with_index.with_object([]) do |(part, i), segments|
          if part.match?(/\A\d+\z/)
            item_path = parts[0..i]
          else
            segments << [item_path, part]
            item_path = nil
          end
        end
      end

      # Combine +parent+ (accumulated label so far), the array element at +item_path+
      # (nil if not in an array), and the +child+ attribute label (nil for the element
      # itself) into a single label string.
      #
      # Uses the i18n keys under errors.nested_attribute in +i18n_scope+, then in
      # activemodel (see StructuredParams::I18n for the list).
      #
      # The index value passed to the i18n template is adjusted by
      # +StructuredParams.configuration.array_index_base+:
      #   * +0+ (default) – raw 0-based Ruby index (e.g. 0, 1, 2, …)
      #   * +1+           – human-friendly 1-based index (e.g. 1, 2, 3, …)
      #
      # The +locale:+ key from +options+ is forwarded to ::I18n.t so that an
      # explicit locale passed to human_attribute_name is honoured.
      #
      #: (String?, Array[String]?, String?, Hash[untyped, untyped]) -> String
      def build_nested_label(parent, item_path, child, options)
        return child.to_s if parent.nil?

        values = { parent: parent, child: child, **item_values(item_path, options[:base]) }.compact
        format = nested_format(values)

        ::I18n.t(
          :"#{i18n_scope}.errors.nested_attribute.#{format}",
          default: [:"activemodel.errors.nested_attribute.#{format}", DEFAULT_FORMATS[format]],
          **values,
          **options.slice(:locale)
        )
      end

      #: (Array[String]?, untyped) -> Hash[Symbol, untyped]
      def item_values(item_path, base)
        return {} unless item_path

        {
          index: item_path.last.to_i + StructuredParams.configuration.array_index_base,
          label: item_label_at(item_path, base)
        }
      end

      #: (Hash[Symbol, untyped]) -> Symbol
      def nested_format(values)
        return :object unless values.key?(:index)
        return values.key?(:label) ? :array_labeled : :array if values.key?(:child)

        values.key?(:label) ? :array_item_labeled : :array_item
      end
    end
  end
end
