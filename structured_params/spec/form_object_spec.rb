# frozen_string_literal: true

require 'spec_helper'

# rubocop:disable-next RSpec/DescribeClass
RSpec.describe 'StructuredParams::Params as Form Object' do
  describe '.form_class?' do
    it 'returns true for classes with a Form suffix' do
      expect(UserRegistrationForm.form_class?).to be(true)
    end

    it 'returns false for classes without a Form suffix' do
      expect(UserParameter.form_class?).to be(false)
    end

    it 'returns false for anonymous classes' do
      klass = Class.new(StructuredParams::Params)

      expect(klass.form_class?).to be(false)
    end
  end

  describe '.model_name' do
    it 'removes "Form" suffix from class name' do
      expect(UserRegistrationForm.model_name.name).to eq('UserRegistration')
    end

    it 'provides proper param_key' do
      expect(UserRegistrationForm.model_name.param_key).to eq('user_registration')
    end

    it 'provides proper route_key' do
      expect(UserRegistrationForm.model_name.route_key).to eq('user_registrations')
    end
  end

  describe '#persisted?' do
    it 'returns false' do
      form = UserRegistrationForm.new({})
      expect(form.persisted?).to be(false)
    end
  end

  describe '#to_key' do
    it 'returns nil' do
      form = UserRegistrationForm.new({})
      expect(form.to_key).to be_nil
    end
  end

  describe '#to_model' do
    it 'returns self' do
      form = UserRegistrationForm.new({})
      expect(form.to_model).to eq(form)
    end
  end

  describe 'validation' do
    context 'with ActionController::Parameters' do
      let(:params) do
        ActionController::Parameters.new(
          user_registration: {
            name: 'John Doe',
            email: 'john@example.com',
            age: 25,
            terms_accepted: true,
            extra_field: 'filtered'
          }
        )
      end

      it 'requires the nested form key and filters unpermitted parameters' do
        form = UserRegistrationForm.new(params)

        expect(form).to have_attributes(
          name: 'John Doe',
          email: 'john@example.com',
          age: 25,
          terms_accepted: true
        )
        expect { form.extra_field }.to raise_error(NoMethodError)
      end

      it 'raises ParameterMissing when the nested form key is missing' do
        missing_params = ActionController::Parameters.new(other_key: {})

        expect { UserRegistrationForm.new(missing_params) }.to raise_error(ActionController::ParameterMissing)
      end

      it 'accepts already permitted form parameters without requiring again' do
        permitted_params = UserRegistrationForm.permit(params)
        form = UserRegistrationForm.new(permitted_params)

        expect(form).to have_attributes(
          name: 'John Doe',
          email: 'john@example.com',
          age: 25,
          terms_accepted: true
        )
      end

      it 'requires the nested form key even when top-level params are already permitted' do
        params.permit!
        form = UserRegistrationForm.new(params)

        expect(form).to have_attributes(
          name: 'John Doe',
          email: 'john@example.com',
          age: 25,
          terms_accepted: true
        )
      end

      it 'accepts scoped parameters without requiring again' do
        form = UserRegistrationForm.new(params[:user_registration])

        expect(form).to have_attributes(
          name: 'John Doe',
          email: 'john@example.com',
          age: 25,
          terms_accepted: true
        )
      end
    end

    context 'with flat ActionController::Parameters' do
      let(:params) do
        ActionController::Parameters.new(
          name: 'Jane Doe',
          email: 'jane@example.com',
          age: 20,
          terms_accepted: true
        )
      end

      it 'permits flat parameters without requiring a nested key' do
        form = UserRegistrationForm.new(params)

        expect(form).to have_attributes(
          name: 'Jane Doe',
          email: 'jane@example.com',
          age: 20,
          terms_accepted: true
        )
      end
    end

    context 'with anonymous params class' do
      it 'does not call form-only require logic' do
        klass = Class.new(StructuredParams::Params) do
          attribute :name, :string
        end

        params = ActionController::Parameters.new(name: 'Anonymous')
        form = klass.new(params)

        expect(form.name).to eq('Anonymous')
      end
    end

    context 'when a flat attribute name matches the model_name param_key' do
      it 'permits the flat parameters instead of requiring the colliding key as a nested wrapper' do
        params = ActionController::Parameters.new(comment: 'nice post', author: 'Bob')
        form = CommentForm.new(params)

        expect(form).to have_attributes(comment: 'nice post', author: 'Bob')
      end
    end

    context 'when a stray top-level key matches an attribute name but the real payload is nested elsewhere' do
      let(:params) do
        ActionController::Parameters.new(
          email: 'newsletter@example.com',
          registration_data: {
            name: 'Jane', email: 'jane@example.com', age: 22, terms_accepted: true
          }
        )
      end

      it 'raises ParameterMissing instead of silently building a form from the unrelated flat data' do
        expect { UserRegistrationForm.new(params) }.to raise_error(ActionController::ParameterMissing)
      end
    end

    context 'with valid parameters' do
      let(:params) do
        {
          name: 'John Doe',
          email: 'john@example.com',
          age: 25,
          terms_accepted: true
        }
      end

      it 'is valid' do
        form = UserRegistrationForm.new(params)
        expect(form).to be_valid
      end
    end

    context 'with invalid parameters' do
      let(:params) do
        {
          name: '',
          email: 'invalid-email',
          age: -5,
          terms_accepted: false
        }
      end

      it 'has errors for invalid fields' do
        form = UserRegistrationForm.new(params)
        form.valid?

        expect(form.errors[:name]).to be_present
        expect(form.errors[:email]).to be_present
        expect(form.errors[:age]).to be_present
      end
    end
  end

  describe 'class name with "Parameters" suffix' do
    it 'removes "Parameters" suffix from model_name' do
      expect(OrderParameters.model_name.name).to eq('Order')
      expect(OrderParameters.model_name.param_key).to eq('order')
    end
  end

  describe 'class name with "Parameter" suffix' do
    it 'removes "Parameter" suffix from model_name' do
      expect(PaymentParameter.model_name.name).to eq('Payment')
      expect(PaymentParameter.model_name.param_key).to eq('payment')
    end
  end

  describe 'class name without suffix' do
    it 'keeps the class name as is' do
      expect(Profile.model_name.name).to eq('Profile')
      expect(Profile.model_name.param_key).to eq('profile')
    end
  end

  describe 'class name that is only a suffix' do
    it 'keeps the name within a module' do
      stub_const('Admin::Form', Class.new(StructuredParams::Params))
      expect(Admin::Form.model_name.name).to eq('Admin::Form')
      expect(Admin::Form.model_name.param_key).to eq('admin_form')
      expect(Admin::Form.model_name.i18n_key).to eq(:'admin/form')
    end

    it 'keeps the name at the top level' do
      stub_const('Parameters', Class.new(StructuredParams::Params))
      expect(Parameters.model_name.param_key).to eq('parameters')
    end
  end

  describe 'anonymous class' do
    it 'raises the same error as ActiveModel' do
      expect { Class.new(StructuredParams::Params).model_name }
        .to raise_error(ArgumentError, /Class name cannot be blank/)
    end
  end

  describe 'nested class within module' do
    it 'keeps namespace and generates model naming keys' do
      expect(Admin::UserForm.model_name.name).to eq('Admin::User')
      expect(Admin::UserForm.model_name.param_key).to eq('admin_user')
      expect(Admin::UserForm.model_name.route_key).to eq('admin_users')
      expect(Admin::UserForm.model_name.i18n_key).to eq(:'admin/user')
    end
  end

  describe 'deeply nested class' do
    it 'keeps deep namespace and generates model naming keys' do
      expect(Api::V1::RegistrationForm.model_name.name).to eq('Api::V1::Registration')
      expect(Api::V1::RegistrationForm.model_name.param_key).to eq('api_v1_registration')
      expect(Api::V1::RegistrationForm.model_name.route_key).to eq('api_v1_registrations')
      expect(Api::V1::RegistrationForm.model_name.i18n_key).to eq(:'api/v1/registration')
    end
  end
end
