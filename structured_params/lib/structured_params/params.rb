# rbs_inline: enabled
# frozen_string_literal: true

module StructuredParams
  # Parameter model that supports structured objects and arrays
  #
  # This class can be used in two ways:
  # 1. Strong Parameters validation (API requests)
  # 2. Form objects (View integration with form_with/form_for)
  #
  # Strong Parameters example (API):
  #   class UserParams < StructuredParams::Params
  #     attribute :name, :string
  #     attribute :age, :integer
  #     attribute :address, :object, value_class: AddressParams
  #     attribute :hobbies, :array, value_class: HobbyParams
  #     attribute :tags, :array, value_type: :string
  #
  #     # Validate raw input before type casting (e.g., "12x" for integer fields)
  #     validates_raw :age, format: { with: /\A\d+\z/, message: 'must be numeric string' }
  #   end
  #
  #   # In controller:
  #   user_params = UserParams.new(params)
  #   if user_params.valid?
  #     User.create!(user_params.attributes)
  #   else
  #     render json: { errors: user_params.errors }
  #   end
  #
  # Form object example (View integration):
  #   class UserRegistrationForm < StructuredParams::Params
  #     attribute :name, :string
  #     attribute :email, :string
  #     validates :name, presence: true
  #     validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  #   end
  #
  #   # In controller:
  #   @form = UserRegistrationForm.new(params)
  #   if @form.valid?
  #     User.create!(@form.attributes)
  #     redirect_to user_path
  #   else
  #     render :new
  #   end
  #
  #   # In view:
  #   <%= form_with model: @form, url: users_path do |f| %>
  #     <%= f.text_field :name %>
  #     <%= f.text_field :email %>
  #   <% end %>
  # rubocop:disable-next Metrics/ClassLength
  class Params
    include ActiveModel::Model
    include ActiveModel::Attributes
    include ActiveModel::Serializers::JSON
    include AttributeMethods
    include Validations
    include I18n
    include FormObject

    # @rbs @errors: ::StructuredParams::Errors?

    class << self
      # @rbs self.@structured_attributes: Hash[Symbol, singleton(::StructuredParams::Params)]?
      # @rbs self.@model_name: ::ActiveModel::Name?

      # Override model_name for form helpers
      # By default, removes "Parameters", "Parameter", or "Form" suffix from class name
      # This allows the class to work seamlessly with Rails form helpers
      #
      # Example:
      #   UserRegistrationForm.model_name.name       # => "UserRegistration"
      #   UserRegistrationForm.model_name.param_key  # => "user_registration"
      #   UserParameters.model_name.name             # => "User"
      #   Admin::UserForm.model_name.name            # => "Admin::User"
      #: () -> ::ActiveModel::Name
      def model_name
        @model_name ||= begin
          namespace = module_parents.detect { |n| n.respond_to?(:use_relative_model_naming?) }
          # Remove suffix from the full class name (preserving namespace), unless nothing else is
          # left (Admin::Form). For an anonymous class, ActiveModel::Name raises a clear error.
          name_without_suffix = name&.sub(/(?<=[^:])(Parameters?|Form)\z/, '')
          ActiveModel::Name.new(self, namespace, name_without_suffix)
        end
      end

      # Generate permitted parameter structure for Strong Parameters
      #
      # Includes the inputs that confirmation and acceptance validators read
      # (e.g. :password_confirmation) even when they are not declared as attributes,
      # because those validators pass when the value is missing.
      #
      # Raises ArgumentError when a value_class contains itself, directly or through other
      # classes: Strong Parameters needs a finite list.
      #: () -> Array[untyped]
      def permit_attribute_names
        reject_circular_value_class do
          declared = attribute_types.map do |name, type|
            name = name.to_sym

            if type.is_a?(Type::Object) || type.is_a?(Type::Array)
              { name => type.permit_attribute_names }
            else
              name
            end
          end
          declared + undeclared_validation_inputs
        end
      end

      # Permit parameters with optional require
      #
      # For Form Objects (explicit manual permit):
      #   UserRegistrationForm.permit(params)
      #   # equivalent to:
      #   params.require(:user_registration).permit(*UserRegistrationForm.permit_attribute_names)
      #
      # For API requests (without require):
      #   UserParams.permit(params, require: false)
      #   # equivalent to:
      #   params.permit(*UserParams.permit_attribute_names)
      #
      # Raises ActionController::ParameterMissing when the required key is missing or its value is
      # not a Hash (e.g. "user=x"), so that Rails responds with 400.
      #
      #: (ActionController::Parameters params, ?require: bool) -> ActionController::Parameters
      def permit(params, require: true)
        if require
          key = model_name.param_key.to_sym
          nested = params.require(key)
          raise ActionController::ParameterMissing.new(key, params.keys) unless nested.respond_to?(:permit)

          nested.permit(*permit_attribute_names)
        else
          params.permit(*permit_attribute_names)
        end
      end

      # Get structured attributes and their classes
      #: () -> Hash[Symbol, singleton(::StructuredParams::Params)]
      def structured_attributes
        @structured_attributes ||= attribute_types.each_with_object({}) do |(name, type), hash|
          next unless structured_params_type?(type)

          hash[name] = if type.is_a?(Type::Array)
                         type.item_type.value_class
                       else
                         type.value_class
                       end
        end
      end

      private

      # Tracks the classes whose permit list is being built in this fiber
      #: [T] () { () -> T } -> T
      def reject_circular_value_class
        building = (Thread.current[:structured_params_permit_classes] ||= [])
        if building.include?(self)
          path = [*building.drop_while { |klass| klass != self }, self].map(&:inspect).join(' -> ')
          raise ArgumentError, "cannot build a permit list for a circular value_class: #{path}"
        end

        building.push(self)
        begin
          yield
        ensure
          building.pop
        end
      end

      # Inputs read by confirmation and acceptance validators that are not declared as attributes
      #: () -> Array[Symbol]
      def undeclared_validation_inputs
        inputs = validators.flat_map { |validator| validation_inputs(validator) }
        inputs.uniq.reject { |name| attribute_types.key?(name.to_s) }
      end

      #: (ActiveModel::Validator) -> Array[Symbol]
      def validation_inputs(validator)
        case validator
        when ActiveModel::Validations::ConfirmationValidator
          (validator.attributes - validates_raw_btc_map.values).map { |name| :"#{name}_confirmation" }
        when ActiveModel::Validations::AcceptanceValidator
          validator.attributes - validates_raw_btc_map.values
        else
          []
        end
      end

      # Determine if the specified type is a StructuredParams type
      #: (ActiveModel::Type::Value) -> bool
      def structured_params_type?(type)
        type.is_a?(Type::Object) ||
          (type.is_a?(Type::Array) && type.item_type_is_structured_params_object?)
      end
    end

    # Integrate validation of structured objects
    validate :validate_structured_parameters

    #: (Hash[untyped, untyped]|::ActionController::Parameters) -> void
    def initialize(params)
      processed_params = process_input_parameters(params)
      super(**processed_params)
    end

    #: () -> ::StructuredParams::Errors
    def errors
      @errors ||= Errors.new(self)
    end

    # Array element paths such as :"hobbies.0" have no reader method.
    # Return nil so that errors can be added to them; the value is only used for %{value} in messages.
    # Other dotted names still raise, so that validates :'address.city' does not silently check nil.
    #: (Symbol | String) -> untyped
    def read_attribute_for_validation(attribute)
      array_element_path?(attribute) ? nil : super
    end

    # Convert structured objects to Hash and get attributes
    #: (?symbolize: false, ?compact_mode: :none | :nil_only | :all_blank) -> Hash[String, untyped]
    #: (?symbolize: true, ?compact_mode: :none | :nil_only | :all_blank) -> Hash[Symbol, untyped]
    def attributes(symbolize: false, compact_mode: :none)
      attrs = super()

      self.class.structured_attributes.each_key do |name|
        value = attrs[name.to_s]
        attrs[name.to_s] = serialize_structured_value(value, compact_mode: compact_mode)
      end

      result = symbolize ? attrs.deep_symbolize_keys : attrs

      case compact_mode
      when :all_blank
        result.compact_blank
      when :nil_only
        result.compact
      else
        result
      end
    end

    private

    # Whether attribute is the path of an element of an array attribute (e.g. "hobbies.0")
    #: (Symbol | String) -> bool
    def array_element_path?(attribute)
      name, index, *rest = attribute.to_s.split('.')
      return false unless rest.empty? && index&.match?(/\A\d+\z/)

      self.class.attribute_types[name].is_a?(Type::Array)
    end

    # Process input parameters
    #: (untyped) -> Hash[untyped, untyped]
    def process_input_parameters(params)
      case params
      when ActionController::Parameters
        process_action_controller_parameters(params)
      when Hash
        # ActiveModel::Attributes can handle both symbol and string keys
        params
      else
        raise ArgumentError, "params must be ActionController::Parameters or Hash, got #{params.class}"
      end
    end

    #: (ActionController::Parameters) -> Hash[untyped, untyped]
    def process_action_controller_parameters(params)
      nested = require_nested_parameters?(params)
      permitted = self.class.permit(params, require: nested).to_h
      # What an overridden permit changed is unknown, so its result is used as is
      return permitted unless self.class.method(:permit).owner == Params.singleton_class

      source = nested ? params.require(self.class.model_name.param_key) : params
      DroppedValues.restore(self.class, source, permitted, self.class.permit_attribute_names)
    end

    # Execute structured parameter validation
    #: () -> void
    def validate_structured_parameters
      validate_primitive_arrays

      self.class.structured_attributes.each_key do |name|
        value = attribute(name)

        case value
        when nil then validate_castable(name)
        when Array
          validate_structured_array(name, value)
        else
          validate_structured_object(name, value)
        end
      end
    end

    #: () -> void
    def validate_primitive_arrays
      self.class.attribute_types.each do |name, type|
        next unless type.is_a?(Type::Array) && !type.item_type_is_structured_params_object?

        validate_castable(name) if attribute(name).nil?
      end
    end

    # Casting returns nil for an object or array of the wrong type
    #: (String | Symbol) -> void
    def validate_castable(name)
      errors.add(name.to_sym, :invalid) unless @attributes[name.to_s].value_before_type_cast.nil?
    end

    # Validate structured arrays
    #: (Symbol, Array[untyped]) -> void
    def validate_structured_array(attr_name, array_value)
      array_value.each_with_index do |item, index|
        next if item&.valid?(validation_context)

        error_path = format_error_path(attr_name, index)
        if item.nil?
          errors.add(error_path.to_sym, :invalid)
        else
          import_structured_errors(item.errors, error_path)
        end
      end
    end

    # Validate structured objects
    #: (Symbol, StructuredParams::Params) -> void
    def validate_structured_object(attr_name, object_value)
      return if object_value.valid?(validation_context)

      error_path = format_error_path(attr_name, nil)
      import_structured_errors(object_value.errors, error_path)
    end

    # Format error path using dot notation (always consistent)
    #: (Symbol, Integer?) -> String
    def format_error_path(attr_name, index = nil)
      path_parts = [attr_name]
      path_parts << index.to_s if index
      path_parts.join('.')
    end

    # Serialize structured values
    #: (untyped, ?compact_mode: :none | :nil_only | :all_blank) -> untyped
    def serialize_structured_value(value, compact_mode: :none)
      case value
      when Array
        result = value.map { |item| item&.attributes(symbolize: false, compact_mode: compact_mode) }

        case compact_mode
        when :all_blank
          result.compact_blank
        when :nil_only
          result.compact
        else
          result
        end
      when StructuredParams::Params
        value.attributes(symbolize: false, compact_mode: compact_mode)
      else
        value
      end
    end

    # Integrate structured parameter errors into parent errors
    #: (untyped, String) -> void
    def import_structured_errors(structured_errors, prefix)
      structured_errors.each do |error|
        # Create dotted attribute path and import with the message already resolved
        # in the child model's i18n context, so the parent model's locale does not
        # override the child's translations.
        error_attribute = "#{prefix}.#{error.attribute}"
        errors.import(error, attribute: error_attribute.to_sym, message: error.message)
      end
    end
  end
end
