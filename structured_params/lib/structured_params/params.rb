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
    include AttributeMethods
    include Validations
    include I18n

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
          # Remove suffix from the full class name (preserving namespace)
          name_without_suffix = name.sub(/(Parameters?|Form)$/, '')
          ActiveModel::Name.new(self, namespace, name_without_suffix)
        end
      end

      # Generate permitted parameter structure for Strong Parameters
      #: () -> Array[untyped]
      def permit_attribute_names
        attribute_types.map do |name, type|
          name = name.to_sym

          if type.is_a?(Type::Object) || type.is_a?(Type::Array)
            { name => type.permit_attribute_names }
          else
            name
          end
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
      #: (ActionController::Parameters params, ?require: bool) -> ActionController::Parameters
      def permit(params, require: true)
        if require
          key = model_name.param_key.to_sym
          params.require(key).permit(*permit_attribute_names)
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

      #: () -> bool
      def form_class?
        name&.end_with?('Form') || false
      end

      private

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

    # Form object support for Rails helpers.
    #: () -> bool
    def persisted?
      false
    end

    #: () -> nil
    def to_key
      nil
    end

    #: () -> self
    def to_model
      self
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
      self.class.permit(params, require: require_nested_parameters?(params)).to_h
    end

    # Whether to call params.require(param_key) before permitting.
    #
    # Only ever true for Form-suffixed classes (form_class?); non-Form
    # Params/Parameters subclasses always permit the top level directly.
    #
    # - A value nested under the model's param_key (e.g. params[:user_registration])
    #   always wins, even if params were already permitted higher up, since that
    #   inner key still needs to be require()'d out.
    # - Otherwise, params that are already permitted, or whose shape looks flat
    #   (see flat_parameters?), are used as-is without requiring.
    # - Anything else falls through to true, so params.require raises
    #   ActionController::ParameterMissing instead of guessing which keys
    #   belong to this form.
    #: (ActionController::Parameters) -> bool
    def require_nested_parameters?(params)
      return false unless self.class.form_class?
      return true if matches_model_name?(params)
      return false if params.permitted?
      return false if flat_parameters?(params)

      true
    end

    #: (ActionController::Parameters) -> bool
    def matches_model_name?(params)
      key = self.class.model_name.param_key
      return false unless params.key?(key)

      params[key].is_a?(ActionController::Parameters)
    end

    # Only treat params as already-flat attributes when none of the top-level
    # values are themselves nested. A nested value under some other key means
    # the request shape is ambiguous, so we fall through to raising
    # ParameterMissing instead of silently guessing which keys belong here.
    #: (ActionController::Parameters) -> bool
    def flat_parameters?(params)
      return false if params.values.any?(ActionController::Parameters)

      attribute_keys_present?(params)
    end

    #: (ActionController::Parameters) -> bool
    def attribute_keys_present?(params)
      params.keys.any? { |key| self.class.attribute_types.key?(key.to_s) }
    end

    # Execute structured parameter validation
    #: () -> void
    def validate_structured_parameters
      self.class.structured_attributes.each_key do |name|
        value = attribute(name)

        case value
        when nil
          # Casting returns nil for a value of the wrong type
          errors.add(name.to_sym, :invalid) unless @attributes[name.to_s].value_before_type_cast.nil?
        when Array
          validate_structured_array(name, value)
        else
          validate_structured_object(name, value)
        end
      end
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
