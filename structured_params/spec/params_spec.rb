# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StructuredParams::Params do
  describe '.permit_attribute_names' do
    subject(:permit_attribute_names) do
      UserParameter.permit_attribute_names
    end

    it {
      expect(permit_attribute_names).to eq([:name, :email, :age,
                                            { address: %i[postal_code prefecture city street] },
                                            { hobbies: %i[name level years_experience] },
                                            { tags: [] }])
    }
  end

  describe '.permit_attribute_names with a circular value_class' do
    before do
      stub_const('NodeParams', Class.new(described_class))
      stub_const('TreeParams', Class.new(described_class))
      TreeParams.attribute :name, :string
      TreeParams.attribute :root, :object, value_class: NodeParams
      NodeParams.attribute :name, :string
    end

    it 'raises when a class contains itself' do
      NodeParams.attribute :children, :array, value_class: NodeParams

      expect { NodeParams.new(ActionController::Parameters.new(name: 'a')) }
        .to raise_error(ArgumentError, /circular value_class: NodeParams -> NodeParams\z/)
    end

    it 'raises when a class contains itself through another class' do
      NodeParams.attribute :tree, :object, value_class: TreeParams

      expect { TreeParams.permit_attribute_names }
        .to raise_error(ArgumentError, /circular value_class: TreeParams -> NodeParams -> TreeParams\z/)
    end

    it 'raises the same error again on the next call' do
      NodeParams.attribute :children, :array, value_class: NodeParams

      2.times do
        expect { NodeParams.permit_attribute_names }.to raise_error(ArgumentError, /: NodeParams -> NodeParams\z/)
      end
    end

    it 'accepts a class used by two attributes' do
      TreeParams.attribute :other, :object, value_class: NodeParams

      expect(TreeParams.permit_attribute_names).to eq([:name, { root: [:name] }, { other: [:name] }])
    end

    it 'still accepts a Hash' do
      NodeParams.attribute :children, :array, value_class: NodeParams

      expect(NodeParams.new(children: [{ name: 'b' }]).children.first.name).to eq('b')
    end
  end

  describe '.new' do
    let(:valid_params) do
      {
        name: 'Tanaka Taro',
        email: 'tanaka@example.com',
        age: 30,
        address: {
          postal_code: '123-4567',
          prefecture: 'Tokyo',
          city: 'Shibuya-ku',
          street: 'Saka 1-2-3'
        },
        hobbies: [
          { name: 'programming', level: 3, years_experience: 10 },
          { name: 'Web', level: 2, years_experience: 5 }
        ],
        tags: %w[Ruby Rails Web]
      }
    end

    context 'with valid parameters' do
      subject(:user_param) { build(:user_parameter, **valid_params) }

      it {
        expect(user_param).to have_attributes(
          name: 'Tanaka Taro',
          email: 'tanaka@example.com',
          age: 30
        )
      }

      context 'with object parameters' do
        subject(:address) { user_param.address }

        it { is_expected.to be_instance_of(AddressParameter) }

        it {
          expect(address).to have_attributes(
            postal_code: '123-4567',
            prefecture: 'Tokyo',
            city: 'Shibuya-ku',
            street: 'Saka 1-2-3'
          )
        }
      end

      context 'with object array parameters' do
        subject(:hobbies) { user_param.hobbies }

        it { is_expected.to be_an(Array) }
        it { is_expected.to contain_exactly(HobbyParameter, HobbyParameter) }
        it { expect(hobbies[0]).to have_attributes(name: 'programming', level: 3, years_experience: 10) }
        it { expect(hobbies[1]).to have_attributes(name: 'Web', level: 2, years_experience: 5) }
      end

      context 'with array of strings' do
        subject { user_param.tags }

        it { is_expected.to eq(%w[Ruby Rails Web]) }
      end
    end

    context 'with ActionController::Parameters' do
      subject(:user_param) { UserParameter.new(action_controller_params) }

      let(:action_controller_params) do
        ActionController::Parameters.new(valid_params.merge(unpermitted: 'value'))
      end

      it 'filters unpermitted parameters' do
        expect(user_param.name).to eq('Tanaka Taro')
        expect { user_param.unpermitted }.to raise_error(NoMethodError)
      end
    end

    context 'with index-keyed hash nested in another index-keyed hash' do
      subject(:company) { company_class.new(ActionController::Parameters.new(organizations: organizations)) }

      let(:company_class) do
        Class.new(described_class) do
          def self.name = 'CompanyParameter'

          attribute :organizations, :array, value_class: OrganizationParameter
        end
      end
      let(:organizations) do
        { '0' => { team: { '0' => { name: 'a' }, '3' => { name: 'b', unpermitted: 'x' } } },
          '2' => { team: { '0' => { name: 'c' } } } }
      end

      it 'casts every level to an array' do
        expect(company.organizations.map { |org| org.team.map(&:name) }).to eq([%w[a b], %w[c]])
      end
    end

    context 'with invalid parameter type' do
      it 'raises ArgumentError' do
        expect { UserParameter.new('invalid') }.to raise_error(ArgumentError)
      end
    end
  end

  describe '#valid?' do
    context 'with valid object parameters' do
      subject(:user_param) { build(:user_parameter) }

      it { is_expected.to be_valid }
    end

    context 'with invalid parent parameters' do
      subject(:user_param) do
        build(:user_parameter,
              name: '',
              email: 'invalid-email',
              age: -1)
      end

      it 'returns false and includes parent validation errors' do
        expect(user_param).not_to be_valid
        expect(user_param.errors[:name]).to include("can't be blank")
        expect(user_param.errors[:email]).to include('is invalid')
        expect(user_param.errors[:age]).to include('must be greater than 0')
      end
    end

    context 'with index-keyed hash containing an invalid item' do
      subject(:user_param) do
        UserParameter.new(
          ActionController::Parameters.new(
            hobbies: {
              '0' => { name: 'programming', level: 3, years_experience: 10 },
              '5' => { name: '', level: 2, years_experience: 5 }
            }
          )
        )
      end

      it 'uses the position in the cast array for the error path' do
        expect(user_param).not_to be_valid
        expect(user_param.errors[:'hobbies.1.name']).to include("can't be blank")
        expect(user_param.errors.attribute_names).not_to include(:'hobbies.5.name')
      end
    end

    context 'with nested values of the wrong type' do
      subject(:user_param) { UserParameter.new(params) }

      where(:case_name, :params, :error_key) do
        [
          ['array for object (Parameters)', ActionController::Parameters.new(address: [{ city: 'a' }]), :address],
          ['array for object (Hash)', { address: [{ city: 'a' }] }, :address],
          ['indexed hash for object', ActionController::Parameters.new(address: { '0' => { city: 'a' } }), :address],
          ['empty array for object', { address: [] }, :address],
          ['string for object', { address: 'x' }, :address],
          ['string for array', { hobbies: 'x' }, :hobbies],
          ['empty string for object', { address: '' }, :address],
          ['empty string for array', { hobbies: '' }, :hobbies],
          ['instance of another class', { address: HobbyParameter.new(name: 'a') }, :address],
          ['nil element', { hobbies: [nil] }, :'hobbies.0'],
          ['string element after a hash', { hobbies: [{ name: 'a' }, 'x'] }, :'hobbies.1']
        ]
      end
      with_them do
        it 'adds an invalid error instead of raising' do
          expect(user_param).not_to be_valid
          expect(user_param.errors.of_kind?(error_key, :invalid)).to be(true)
          expect(user_param.errors[error_key]).to eq(['is invalid'])
        end
      end

      context 'when Strong Parameters drops them' do
        let(:company_class) do
          Class.new(described_class) do
            def self.name = 'CompanyParameter'

            attribute :user, :object, value_class: UserParameter
            attribute :users, :array, value_class: UserParameter
          end
        end

        where(:case_name, :input, :error_key) do
          [
            ['string for object', { user: 'x' }, :user],
            ['false for object', { user: false }, :user],
            ['indexed hash of strings for object', { user: { '0' => 'x' } }, :user],
            ['string for array', { users: 'x' }, :users],
            ['string element', { users: ['x'] }, :'users.0'],
            ['nil element', { users: [nil] }, :'users.0'],
            ['array element', { users: [[{ name: 'a' }]] }, :'users.0'],
            ['string element after a hash', { users: [{ name: 'a' }, 'x'] }, :'users.1'],
            ['string in an indexed hash', { users: { '0' => { name: 'a' }, '1' => 'x' } }, :'users.1'],
            ['string for object in an object', { user: { address: 'x' } }, :'user.address'],
            ['string element in an object', { user: { hobbies: ['x'] } }, :'user.hobbies.0'],
            ['string for primitive array', { user: { tags: 'x' } }, :'user.tags'],
            ['hash for primitive array', { user: { tags: { a: 'x' } } }, :'user.tags'],
            ['hash in a primitive array', { user: { tags: ['x', { a: 1 }] } }, :'user.tags'],
            ['array in a primitive array', { user: { tags: [['x']] } }, :'user.tags'],
            ['string for object in a single hash for an array', { users: { address: 'x' } }, :'users.0.address'],
            ['string for object in an array', { users: ['x', { address: 'x' }] }, :'users.1.address'],
            ['string for object in an indexed hash', { users: { '3' => { address: 'x' } } }, :'users.0.address']
          ]
        end
        with_them do
          it 'adds the same invalid error as for a Hash' do
            [ActionController::Parameters.new(input), input.deep_stringify_keys].each do |params|
              company = company_class.new(params)
              expect(company).not_to be_valid
              expect(company.errors[error_key]).to eq(['is invalid'])
            end
          end
        end

        it 'reports them in form params' do
          form_class = Class.new(described_class) do
            def self.name = 'SignupForm'

            attribute :address, :object, value_class: AddressParameter
          end
          form = form_class.new(ActionController::Parameters.new(signup: { address: 'x' }))

          expect(form).not_to be_valid
          expect(form.errors[:address]).to eq(['is invalid'])
        end

        it 'ignores empty strings in arrays of objects, which forms send for an empty selection' do
          user_param = UserParameter.new(ActionController::Parameters.new(hobbies: ['', { name: 'a' }]))
          expect(user_param.hobbies.map(&:name)).to eq(['a'])
        end

        context 'with an overridden permit_attribute_names' do
          let(:filters) { [] }
          let(:user_class) do
            list = filters
            Class.new(UserParameter) do
              define_singleton_method(:name) { 'UserParameter' }
              define_singleton_method(:permit_attribute_names) { list }
            end
          end

          where(:case_name, :filters, :input, :attributes) do
            [
              ['valid values left out', [:name],
               { name: 'a', address: { city: 'a' }, hobbies: [{ name: 'a' }], tags: ['a'] }, { 'name' => 'a' }],
              ['values of the wrong type left out', [:name],
               { name: 'a', address: 'x', hobbies: ['x'], tags: 'x' }, { 'name' => 'a' }],
              ['lists that do not describe objects', [{ address: [], hobbies: [] }],
               { address: { city: 'a' }, hobbies: [{ name: 'a' }] }, {}],
              ['object narrowed', [{ address: [:city] }],
               { address: { city: 'a', prefecture: 'b' } }, { 'address' => { 'city' => 'a' } }],
              ['array narrowed', [{ hobbies: [:name] }],
               { hobbies: [{ name: 'a', level: 3 }] }, { 'hobbies' => [{ 'name' => 'a' }] }],
              ['indexed hash narrowed', [{ hobbies: [:name] }],
               { hobbies: { '0' => { name: 'a', level: 3 } } }, { 'hobbies' => [{ 'name' => 'a' }] }]
            ]
          end
          with_them do
            it 'does not put back or report what the list leaves out' do
              user_param = user_class.new(ActionController::Parameters.new(input))
              user_param.valid?

              compacted = user_param.attributes(compact_mode: :nil_only)
              expect(compacted).to eq(attributes)
              expect(user_param.errors.attribute_names).not_to include(:address, :hobbies, :'hobbies.0', :tags)
            end
          end

          it 'does not report what a nested list leaves out' do
            company_class.define_singleton_method(:permit_attribute_names) { [{ user: [:name] }, { users: [:name] }] }
            attributes = { name: 'a', address: 'x', tags: 'x' }
            company = company_class.new(ActionController::Parameters.new(user: attributes, users: [attributes]))
            company.valid?

            expect(company.errors.attribute_names.grep(/address|tags/)).to be_empty
          end

          it 'accepts a Hash or a Symbol as a nested list' do
            company_class.define_singleton_method(:permit_attribute_names) { [{ user: { address: :city } }] }
            wrong = company_class.new(ActionController::Parameters.new(user: { address: 'x' }))
            wrong.valid?
            valid = company_class.new(ActionController::Parameters.new(user: { address: { city: 'a' } }))

            expect(wrong.errors[:'user.address']).to eq(['is invalid'])
            expect(valid.user.address.city).to eq('a')
          end

          it 'keeps the filtered value of a plain attribute' do
            company_class.attribute :meta
            company_class.define_singleton_method(:permit_attribute_names) { [{ meta: [:a] }] }
            company = company_class.new(ActionController::Parameters.new(meta: { a: 1, admin: true }))

            expect(company.meta).to eq('a' => 1)
          end
        end

        context 'with an overridden permit' do
          let(:params) do
            ActionController::Parameters.new(address: 'x', tags: 'x',
                                             hobbies: [{ name: 'a', level: 1 }, 'x', { name: 'b', level: 2 }])
          end
          let(:user_class) do
            Class.new(UserParameter) do
              def self.name = 'UserParameter'

              def self.permit(params, require: true)
                super.tap { |permitted| permitted[:hobbies] = permitted[:hobbies].reverse }
              end
            end
          end

          it 'uses its result as is' do
            user_param = user_class.new(params)
            user_param.valid?

            expect(user_param.hobbies.map(&:name)).to eq(%w[b a])
            expect(user_param.errors.attribute_names.grep(/\A(address|tags|hobbies\.2)/)).to be_empty
          end

          it 'uses its result as is in a subclass' do
            user_param = Class.new(user_class).new(params)
            user_param.valid?

            expect(user_param.errors.attribute_names.grep(/\A(address|tags)/)).to be_empty
          end
        end

        it 'does not raise for numeric keys mixed with attribute names' do
          mixed = { '0' => { name: 'a' }, address: 'x', tags: 'x' }
          company = company_class.new(ActionController::Parameters.new(user: mixed, users: mixed))

          expect(company).not_to be_valid
          expect(company.errors[:user]).to eq(['is invalid'])
          expect(company.users.map(&:name)).to eq(['a'])
        end

        it 'does not report a blank string for a plain attribute' do
          user_param = UserParameter.new(ActionController::Parameters.new(age: ''))
          user_param.valid?
          expect(user_param.errors.of_kind?(:age, :invalid)).to be(false)
        end

        it 'does not report plain attributes' do
          user_param = UserParameter.new(ActionController::Parameters.new(name: { a: 1 }))
          user_param.valid?
          expect(user_param.errors.of_kind?(:name, :invalid)).to be(false)
          expect(user_param.name).to be_nil
        end

        it 'accepts primitive arrays, including the blank string of an empty selection' do
          [[], [''], ['a']].each do |tags|
            user_param = UserParameter.new(ActionController::Parameters.new(tags: tags))
            user_param.valid?
            expect(user_param.errors[:tags]).to be_empty
            expect(user_param.tags).to eq(tags)
          end
        end

        it 'keeps null for plain attributes only in the permitted keys' do
          params = ActionController::Parameters.new(name: nil, address: nil, tags: nil)
          expect(UserParameter.permit(params, require: false).keys).to eq(['name'])
        end
      end

      it 'serializes them as nil' do
        attributes = UserParameter.new(address: 'x', hobbies: [nil]).attributes
        expect(attributes).to include('address' => nil, 'hobbies' => [nil])
      end

      it 'drops nil elements when serializing with a compact_mode' do
        user_param = UserParameter.new(hobbies: [nil, { name: 'a' }])
        expect(user_param.attributes(compact_mode: :nil_only)['hobbies']).to eq([{ 'name' => 'a' }])
        expect(user_param.attributes(compact_mode: :all_blank)['hobbies']).to eq([{ 'name' => 'a' }])
      end

      it 'does not add an error for nil or an empty array' do
        user_param = UserParameter.new(address: nil, hobbies: [])
        user_param.valid?
        expect(user_param.errors.attribute_names).not_to include(:address, :hobbies)
      end

      it 'propagates the element error through every level' do
        company_class = Class.new(described_class) do
          def self.name = 'CompanyParameter'

          attribute :organizations, :array, value_class: OrganizationParameter
        end
        company = company_class.new(organizations: [{ team: [{ name: 'a' }, nil] }])

        expect(company).not_to be_valid
        expect(company.errors.to_hash).to eq('organizations.0.team.1': ['is invalid'])
        expect(company.errors.full_messages).to eq(['Organizations 0 Team 1 is invalid'])
        expect(company.errors.to_hash(false, structured: true))
          .to eq(organizations: { '0': { team: { '1': ['is invalid'] } } })
      end
    end

    context 'with validates on a dotted name' do
      where(:attribute) { %i[address.city address.0 hobbies.0.name unknown.0] }
      with_them do
        it 'raises instead of silently validating nil' do
          klass = Class.new(UserParameter) { def self.name = 'DottedParameter' }
          klass.validates attribute, length: { maximum: 1 }
          expect { klass.new(address: { city: 'Shibuya' }).valid? }.to raise_error(NoMethodError)
        end
      end
    end

    context 'with errors on both an array and its elements' do
      it 'keeps both in the structured format' do
        klass = Class.new(described_class) do
          def self.name = 'TeamParameter'

          attribute :hobbies, :array, value_class: HobbyParameter
          validates :hobbies, length: { minimum: 3 }
        end
        team = klass.new(hobbies: [nil])
        team.valid?

        expect(team.errors.to_hash(false, structured: true)).to eq(
          hobbies: { base: ['is too short (minimum is 3 characters)'], '0': ['is invalid'] }
        )
      end
    end

    context 'with a validation context' do
      let(:owner_class) do
        item_class = Class.new(described_class) do
          def self.name = 'ItemParameter'

          attribute :name, :string
          validates :name, presence: true, on: :create
        end
        Class.new(described_class) do
          def self.name = 'OwnerParameter'

          attribute :items, :array, value_class: item_class
        end
      end

      it 'passes the context to array elements' do
        owner = owner_class.new(items: [{ name: nil }])
        expect(owner.valid?).to be(true)
        expect(owner.valid?(:create)).to be(false)
      end
    end

    context 'with invalid object single object' do
      subject(:user_param) do
        build(:user_parameter,
              name: '', # blank
              address: {
                postal_code: 'invalid', # invalid format
                prefecture: '', # blank
                city: 'Shibuya-ku',
                street: 'Saka 1-2-3'
              })
      end

      it 'returns false and includes object validation errors' do
        expect(user_param).not_to be_valid
        expect(user_param.errors[:name]).to include("can't be blank")
        expect(user_param.errors[:'address.postal_code']).to include('is invalid')
        expect(user_param.errors[:'address.prefecture']).to include("can't be blank")
      end
    end

    context 'with invalid object array objects' do
      subject(:user_param) do
        build(:user_parameter,
              hobbies: [
                { name: '', level: 5, years_experience: -1 }, # all invalid
                { name: 'valid hobby', level: 2, years_experience: 3 } # valid
              ])
      end

      it 'returns false and includes array validation errors with index' do
        expect(user_param).not_to be_valid
        expect(user_param.errors[:'hobbies.0.name']).to include("can't be blank")
        expect(user_param.errors[:'hobbies.0.level']).to include('is not included in the list')
        expect(user_param.errors[:'hobbies.0.years_experience']).to include('must be greater than or equal to 0')
      end
    end
  end

  describe '#attributes' do
    subject(:attributes) do
      build(:user_parameter, **user_param_attributes).attributes(symbolize: symbolize, compact_mode: compact_mode)
    end

    let(:user_param_attributes) { attributes_for(:user_parameter) }
    let(:compact_mode) { :none }

    context 'when symbolize: false' do
      let(:symbolize) { false }

      it { is_expected.to eq user_param_attributes.deep_stringify_keys }
    end

    context 'with symbolize: true' do
      let(:symbolize) { true }

      it { is_expected.to eq user_param_attributes.deep_symbolize_keys }
    end

    context 'with compact_mode: :nil_only' do
      let(:symbolize) { false }
      let(:compact_mode) { :nil_only }

      context 'with nil values' do
        let(:user_param_attributes) do
          {
            name: 'Tanaka Taro',
            email: nil,
            age: 30,
            address: {
              postal_code: '123-4567',
              prefecture: nil,
              city: 'Shibuya-ku',
              street: nil
            },
            hobbies: [
              { name: 'programming', level: 3, years_experience: nil },
              { name: nil, level: 2, years_experience: 5 }
            ],
            tags: %w[Ruby Rails Web]
          }
        end

        let(:expected_result) do
          {
            'name' => 'Tanaka Taro',
            'age' => 30,
            'address' => {
              'postal_code' => '123-4567',
              'city' => 'Shibuya-ku'
            },
            'hobbies' => [
              { 'name' => 'programming', 'level' => 3 },
              { 'level' => 2, 'years_experience' => 5 }
            ],
            'tags' => %w[Ruby Rails Web]
          }
        end

        it 'removes nil values recursively' do
          expect(attributes).to eq(expected_result)
        end
      end

      context 'with symbolize: true and compact_mode: :nil_only' do
        let(:symbolize) { true }
        let(:compact_mode) { :nil_only }

        let(:user_param_attributes) do
          {
            name: 'Tanaka Taro',
            email: nil,
            age: 30,
            address: {
              postal_code: '123-4567',
              prefecture: nil,
              city: 'Shibuya-ku',
              street: nil
            },
            hobbies: nil,
            tags: nil
          }
        end

        let(:expected_result) do
          {
            name: 'Tanaka Taro',
            age: 30,
            address: {
              postal_code: '123-4567',
              city: 'Shibuya-ku'
            }
          }
        end

        it 'symbolizes keys and removes nil values recursively' do
          expect(attributes).to eq(expected_result)
        end
      end
    end

    context 'with compact_mode: :all_blank' do
      let(:symbolize) { false }
      let(:compact_mode) { :all_blank }

      context 'with blank values' do
        let(:user_param_attributes) do
          {
            name: 'Tanaka Taro',
            email: '',
            age: 30,
            address: {
              postal_code: '123-4567',
              prefecture: nil,
              city: 'Shibuya-ku',
              street: ''
            },
            hobbies: [
              { name: 'programming', level: 3, years_experience: nil },
              { name: '', level: 2, years_experience: 5 }
            ],
            tags: %w[Ruby Rails Web]
          }
        end

        let(:expected_result) do
          {
            'name' => 'Tanaka Taro',
            'age' => 30,
            'address' => {
              'postal_code' => '123-4567',
              'city' => 'Shibuya-ku'
            },
            'hobbies' => [
              { 'name' => 'programming', 'level' => 3 },
              { 'level' => 2, 'years_experience' => 5 }
            ],
            'tags' => %w[Ruby Rails Web]
          }
        end

        it 'removes blank values (nil, empty string, etc.) recursively' do
          expect(attributes).to eq(expected_result)
        end
      end
    end
  end

  describe '#as_json' do
    subject(:user_param) do
      UserParameter.new(name: 'a', address: { city: 'Tokyo' }, hobbies: [{ name: 'x' }], tags: %w[t])
    end

    it 'returns the same content as attributes' do
      expect(user_param.as_json).to eq(user_param.attributes)
    end

    it 'does not include internal state after validation' do
      user_param.valid?
      expect(user_param.as_json).to eq(user_param.attributes)
    end

    it 'converts nested values to JSON types' do
      klass = Class.new(described_class) do
        def self.name = 'EventParameter'

        attribute :on, :date
        attribute :days, :array, value_type: :date
      end
      expect(klass.new(on: '2026-01-02', days: ['2026-01-03']).as_json)
        .to eq('on' => '2026-01-02', 'days' => ['2026-01-03'])
    end

    it 'supports only and except' do
      expect(user_param.as_json(only: %i[name tags])).to eq('name' => 'a', 'tags' => %w[t])
      expect(user_param.as_json(except: %i[address hobbies]).keys).to eq(%w[name email age tags])
    end

    it 'works inside another Hash' do
      expect({ user: user_param }.as_json).to eq('user' => user_param.attributes)
    end
  end

  describe 'raw validations' do
    describe '#valid?' do
      context 'when value matches raw format' do
        subject(:params) { StrictAgeParameter.new(age: '12') }

        it 'is valid' do
          expect(params).to be_valid
        end
      end

      context 'when value fails raw format but would be castable' do
        subject(:params) { StrictAgeParameter.new(age: '12x') }

        it 'adds validation error on raw input' do
          expect(params).not_to be_valid
          expect(params.errors[:age]).to include('must be numeric string')
        end
      end
    end
  end

  describe '.human_attribute_name' do
    context 'with flat attribute (no dot notation)' do
      it 'delegates to default ActiveModel behavior' do
        expect(UserParameter.human_attribute_name(:name)).to eq('Name')
        expect(UserParameter.human_attribute_name(:email)).to eq('Email')
      end
    end

    context 'with nested object attribute (address.postal_code)' do
      it 'delegates leaf attribute to nested class' do
        # AddressParameter.human_attribute_name('postal_code') => "Postal code"
        expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('Address Postal code')
      end
    end

    context 'with array attribute (hobbies.0.name)' do
      it 'includes index and delegates leaf to nested class' do
        # default en: "Hobbies 0 Name"
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('Hobbies 0 Name')
      end

      it 'reflects different indices correctly' do
        expect(UserParameter.human_attribute_name(:'hobbies.2.level')).to eq('Hobbies 2 Level')
      end
    end

    context 'with nested array path (team.1.name)' do
      it 'resolves array nesting in one path' do
        expect(OrganizationParameter.human_attribute_name(:'team.1.name')).to eq('Team 1 Name')
      end
    end

    context 'with deep nested path (team.1.organization.name)' do
      it 'resolves array and object nesting levels' do
        expect(
          OrganizationParameter.human_attribute_name(:'team.1.organization.name')
        ).to eq('Team 1 Organization Name')
      end
    end

    context 'with i18n overrides' do
      include_context 'with ja locale'

      let(:ja_overrides) do
        {
          activemodel: {
            errors: {
              nested_attribute: {
                array: '%<parent>s %<index>s 番目の%<child>s',
                object: '%<parent>sの%<child>s'
              }
            }
          }
        }
      end

      it 'formats array nested attribute in Japanese' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 番目の名前')
      end

      it 'formats higher index correctly' do
        expect(UserParameter.human_attribute_name(:'hobbies.2.level')).to eq('趣味 2 番目のレベル')
      end

      it 'formats object nested attribute in Japanese' do
        expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('住所の郵便番号')
      end

      it 'formats nested array attribute in Japanese' do
        expect(OrganizationParameter.human_attribute_name(:'team.1.name')).to eq('チーム 1 番目の名前')
      end

      it 'formats deep nested attribute in Japanese' do
        expect(OrganizationParameter.human_attribute_name(:'team.1.organization.name')).to eq('チーム 1 番目の組織の名称')
      end
    end
  end

  describe 'i18n full_message for array errors' do
    subject(:user_param) do
      build(:user_parameter, hobbies: [{ name: '', level: 5, years_experience: -1 }])
    end

    before { user_param.valid? }

    context 'with default (en) locale' do
      it 'includes index in full_message' do
        full_messages = user_param.errors.map(&:full_message)
        expect(full_messages).to include('Hobbies 0 Name can\'t be blank')
      end
    end

    context 'with i18n overrides (ja)' do
      include_context 'with ja locale'

      let(:ja_overrides) do
        {
          activemodel: {
            errors: {
              nested_attribute: {
                array: '%<parent>s %<index>s 番目の%<child>s'
              },
              models: {
                hobby: {
                  attributes: {
                    name: { blank: 'は必須です' },
                    years_experience: { greater_than_or_equal_to: 'は0以上にしてください' }
                  }
                }
              }
            }
          },
          errors: { format: '%<attribute>s%<message>s' }
        }
      end

      it 'uses child model i18n for message body' do
        full_messages = user_param.errors.map(&:full_message)
        expect(full_messages).to include('趣味 0 番目の名前は必須です')
      end

      it 'uses child model i18n for years_experience message' do
        full_messages = user_param.errors.map(&:full_message)
        expect(full_messages).to include('趣味 0 番目の経験年数は0以上にしてください')
      end
    end
  end

  describe 'edge cases' do
    subject(:user_param) { build(:user_parameter, **params) }

    context 'with nil object values' do
      let(:params) do
        {
          name: 'Tanaka Taro',
          email: 'tanaka@example.com',
          age: 30,
          address: nil,
          hobbies: nil,
          tags: nil
        }
      end

      it { is_expected.to be_valid }

      it 'handles nil values gracefully' do
        expect(user_param.address).to be_nil
        expect(user_param.hobbies).to be_nil
        expect(user_param.tags).to be_nil
      end
    end

    context 'with empty arrays' do
      let(:params) do
        {
          name: 'Tanaka Taro',
          email: 'tanaka@example.com',
          age: 30,
          hobbies: [],
          tags: []
        }
      end

      it { is_expected.to be_valid }

      it 'handles empty arrays gracefully' do
        expect(user_param.hobbies).to eq([])
        expect(user_param.tags).to eq([])
      end
    end
  end
end
