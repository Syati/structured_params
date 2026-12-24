# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StructuredParams::I18n do
  # Reset global configuration after each example to avoid test pollution
  after { StructuredParams.reset_configuration! }

  describe '.human_attribute_name' do
    describe 'flat attributes (without dot notation)' do
      it 'delegates to the default ActiveModel implementation' do
        expect(UserParameter.human_attribute_name(:name)).to eq('Name')
        expect(UserParameter.human_attribute_name(:email)).to eq('Email')
        expect(UserParameter.human_attribute_name(:age)).to eq('Age')
      end

      it 'returns the same result for String and Symbol' do
        expect(UserParameter.human_attribute_name('name')).to eq('Name')
        expect(UserParameter.human_attribute_name(:name)).to eq('Name')
      end

      it 'accepts an options hash without raising errors' do
        expect { UserParameter.human_attribute_name(:name, {}) }.not_to raise_error
      end
    end

    describe 'nested object attributes (parent.child)' do
      it 'concatenates parent and child human_attribute_name' do
        expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('Address Postal code')
        expect(UserParameter.human_attribute_name(:'address.prefecture')).to eq('Address Prefecture')
        expect(UserParameter.human_attribute_name(:'address.city')).to eq('Address City')
      end

      it 'returns the same result for String input' do
        expect(UserParameter.human_attribute_name('address.postal_code')).to eq('Address Postal code')
      end
    end

    describe 'array element itself (parent.index)' do
      it 'joins parent and index by default' do
        expect(UserParameter.human_attribute_name(:'hobbies.0')).to eq('Hobbies 0')
      end

      it 'uses the default label in full messages' do
        user_param = UserParameter.new(hobbies: [nil])
        user_param.valid?
        expect(user_param.errors.full_messages_for(:'hobbies.0')).to eq(['Hobbies 0 is invalid'])
      end
    end

    describe 'nested array attributes (parent.index.child)' do
      it 'joins parent, index, and child labels with spaces by default' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('Hobbies 0 Name')
        expect(UserParameter.human_attribute_name(:'hobbies.0.level')).to eq('Hobbies 0 Level')
        expect(UserParameter.human_attribute_name(:'hobbies.0.years_experience')).to eq('Hobbies 0 Years experience')
      end

      it 'reflects different indices as-is' do
        expect(UserParameter.human_attribute_name(:'hobbies.1.name')).to eq('Hobbies 1 Name')
        expect(UserParameter.human_attribute_name(:'hobbies.5.level')).to eq('Hobbies 5 Level')
        expect(UserParameter.human_attribute_name(:'hobbies.10.name')).to eq('Hobbies 10 Name')
      end
    end

    describe 'fallback for attributes missing in child classes' do
      it 'returns a humanized attribute name' do
        expect(UserParameter.human_attribute_name(:'address.unknown_field')).to eq('Address Unknown field')
        expect(UserParameter.human_attribute_name(:'hobbies.0.unknown_field')).to eq('Hobbies 0 Unknown field')
      end
    end

    describe 'when dotted attributes are not structured attributes' do
      it 'delegates to super (ActiveModel default)' do
        # :name は structured_attribute ではないので super に委譲
        # ActiveModel はドット区切りの末尾セグメントを humanize して返す
        expect(UserParameter.human_attribute_name(:'name.something')).to eq('Something')
      end
    end
  end

  describe 'custom i18n format keys' do
    describe 'array format key (activemodel.errors.nested_attribute.array)' do
      context 'when the array format key is configured' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          {
            activemodel: {
              errors: {
                nested_attribute: {
                  array: '%<parent>s %<index>s 番目の%<child>s'
                }
              }
            }
          }
        end

        it 'builds labels using the configured format' do
          expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 番目の名前')
          expect(UserParameter.human_attribute_name(:'hobbies.3.level')).to eq('趣味 3 番目のレベル')
          expect(UserParameter.human_attribute_name(:'hobbies.10.years_experience')).to eq('趣味 10 番目の経験年数')
        end

        it 'uses default space-separated format when object format key is missing' do
          # activemodel.errors.nested_attribute.object is not configured
          expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('住所 郵便番号')
        end
      end

      context 'when the array format key is not configured' do
        it 'uses the default space-separated format' do
          expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('Hobbies 0 Name')
        end
      end
    end

    describe 'array item format key (activemodel.errors.nested_attribute.array_item)' do
      include_context 'with ja locale'

      let(:ja_overrides) do
        { activemodel: { errors: { nested_attribute: { array_item: '%<parent>s %<index>s 番目' } } } }
      end

      it 'builds labels using the configured format' do
        expect(UserParameter.human_attribute_name(:'hobbies.0')).to eq('趣味 0 番目')
      end

      it 'is used in full messages' do
        user_param = UserParameter.new(hobbies: [nil])
        user_param.valid?
        expect(user_param.errors.full_messages_for(:'hobbies.0')).to contain_exactly(start_with('趣味 0 番目'))
      end
    end

    describe 'object format key (activemodel.errors.nested_attribute.object)' do
      context 'when the object format key is configured' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          {
            activemodel: {
              errors: {
                nested_attribute: {
                  object: '%<parent>sの%<child>s'
                }
              }
            }
          }
        end

        it 'builds labels using the configured format' do
          expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('住所の郵便番号')
          expect(UserParameter.human_attribute_name(:'address.prefecture')).to eq('住所の都道府県')
        end

        it 'uses default space-separated format when array format key is missing' do
          # activemodel.errors.nested_attribute.array is not configured
          expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 名前')
        end
      end

      context 'when the object format key is not configured' do
        it 'uses the default space-separated format' do
          expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('Address Postal code')
        end
      end
    end

    describe 'when the class overrides i18n_scope' do
      include_context 'with ja locale'

      let(:param_class) do
        Class.new(UserParameter) do
          def self.name = 'ScopedUserParameter'
          def self.i18n_scope = :structured_params
        end
      end

      let(:ja_overrides) do
        {
          activemodel: {
            errors: { nested_attribute: { array: 'AM %<parent>s %<index>s %<child>s',
                                          object: 'AM %<parent>s %<child>s' } }
          },
          structured_params: {
            attributes: { user: { hobbies: '趣味', address: '住所' } },
            errors: { nested_attribute: { array: '%<parent>s %<index>s 番目の%<child>s' } }
          }
        }
      end

      it 'uses the format in that scope' do
        expect(param_class.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 番目の名前')
      end

      it 'falls back to the activemodel format' do
        expect(param_class.human_attribute_name(:'address.postal_code')).to eq('AM 住所 郵便番号')
      end

      it 'falls back to the default format when neither scope has the key' do
        expect(param_class.human_attribute_name(:'hobbies.0')).to eq('趣味 0')
      end

      context 'when array elements have a label' do
        let(:labeled_class) do
          item_class = Class.new(HobbyParameter) do
            def self.name = 'HobbyParameter'
            def item_label = name
          end
          Class.new(param_class) { attribute :hobbies, :array, value_class: item_class }
        end
        let(:param) { labeled_class.new(hobbies: [{ name: 'Tennis' }]) }

        let(:ja_overrides) do
          {
            activemodel: {
              errors: { nested_attribute: { array_labeled: 'AM %<parent>s %<label>s %<child>s',
                                            array_item_labeled: 'AM %<parent>s %<label>s' } }
            },
            structured_params: {
              attributes: { user: { hobbies: '趣味' } },
              errors: { nested_attribute: { array_labeled: '%<parent>s「%<label>s」の%<child>s' } }
            }
          }
        end

        it 'uses the labeled format in that scope' do
          expect(labeled_class.human_attribute_name(:'hobbies.0.name', base: param)).to eq('趣味「Tennis」の名前')
        end

        it 'falls back to the activemodel labeled format' do
          expect(labeled_class.human_attribute_name(:'hobbies.0', base: param)).to eq('AM 趣味 Tennis')
        end
      end
    end

    describe 'using value_class i18n translations' do
      context 'when parent and value_class define the same attribute name differently' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          {
            activemodel: {
              attributes: {
                user: { name: 'ユーザー名' },
                hobby: { name: 'ホビー名' }
              },
              errors: {
                nested_attribute: {
                  array: '%<parent>s %<index>s 番目の%<child>s'
                }
              }
            }
          }
        end

        it 'uses value_class (HobbyParameter) translation for hobbies.0.name' do
          result = UserParameter.human_attribute_name(:'hobbies.0.name')
          expect(result).to eq('趣味 0 番目のホビー名')
        end

        it 'does not use the parent class (UserParameter) translation for the same attribute' do
          result = UserParameter.human_attribute_name(:'hobbies.0.name')
          expect(result).not_to include('ユーザー名')
        end
      end
    end

    describe 'when both array and object keys are configured' do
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

      it 'uses array format for array attributes' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 番目の名前')
      end

      it 'uses object format for object attributes' do
        expect(UserParameter.human_attribute_name(:'address.postal_code')).to eq('住所の郵便番号')
      end
    end
  end

  describe 'explicit locale: option threading' do
    include_context 'with ja locale'

    let(:ja_overrides) do
      {
        activemodel: {
          errors: {
            nested_attribute: {
              array: '%<parent>s %<index>s 番目の%<child>s',
              array_item: '%<parent>s %<index>s 番目',
              object: '%<parent>sの%<child>s'
            }
          }
        }
      }
    end

    context 'when locale: :ja is passed while the current locale is :en' do
      it 'resolves array attribute labels in ja' do
        I18n.with_locale(:en) do
          expect(UserParameter.human_attribute_name(:'hobbies.0.name', locale: :ja)).to eq('趣味 0 番目の名前')
        end
      end

      it 'resolves array element labels in ja' do
        I18n.with_locale(:en) do
          expect(UserParameter.human_attribute_name(:'hobbies.0', locale: :ja)).to eq('趣味 0 番目')
        end
      end

      it 'resolves object attribute labels in ja' do
        I18n.with_locale(:en) do
          expect(UserParameter.human_attribute_name(:'address.postal_code', locale: :ja)).to eq('住所の郵便番号')
        end
      end
    end

    context 'when locale: :en is passed while the current locale is :ja' do
      it 'resolves array attribute labels in en' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.name', locale: :en)).to eq('Hobbies 0 Name')
      end

      it 'resolves array element labels in en' do
        expect(UserParameter.human_attribute_name(:'hobbies.0', locale: :en)).to eq('Hobbies 0')
      end

      it 'resolves object attribute labels in en' do
        expect(UserParameter.human_attribute_name(:'address.postal_code', locale: :en)).to eq('Address Postal code')
      end
    end
  end

  describe 'item_label of array elements' do
    let(:item_class) do
      Class.new(StructuredParams::Params) do
        def self.name = 'OrderItemParameter'

        attribute :code, :string
        attribute :quantity, :integer
        validates :quantity, numericality: { greater_than: 0 }

        def item_label = code
      end
    end
    let(:order_class) { parent_class('OrderParameter', :items, item_class) }
    let(:order) { order_class.new(items: [{ code: 'A', quantity: 1 }, { code: code, quantity: 0 }]).tap(&:valid?) }
    let(:code) { 'ABC-123' }

    def parent_class(class_name, attribute_name, value_class)
      Class.new(StructuredParams::Params) do
        define_singleton_method(:name) { class_name }
        attribute attribute_name, :array, value_class: value_class
      end
    end

    it 'replaces the index in full messages but not in error keys' do
      expect(order.errors.to_hash(true)).to eq('items.1.quantity': ['Items ABC-123 Quantity must be greater than 0'])
    end

    it 'is used for errors on the element itself' do
      order.errors.add(:'items.0', 'is duplicated')
      expect(order.errors.full_messages_for(:'items.0')).to eq(['Items A is duplicated'])
    end

    it 'falls back to the index without an instance' do
      expect(order_class.human_attribute_name(:'items.1.quantity')).to eq('Items 1 Quantity')
      expect(order_class.human_attribute_name(:'items.1.quantity', base: order)).to eq('Items ABC-123 Quantity')
    end

    it 'falls back to the index for an element that could not be cast' do
      order = order_class.new(items: [nil]).tap(&:valid?)
      expect(order.errors.full_messages).to eq(['Items 0 is invalid'])
    end

    context 'with a blank label' do
      where(:code) { [nil, '', ' '] }
      with_them do
        it { expect(order.errors.full_messages).to eq(['Items 1 Quantity must be greater than 0']) }
      end
    end

    context 'with interpolation syntax in the label' do
      let(:code) { '%{foo} %<bar>s' } # rubocop:disable Style/FormatStringToken

      it 'keeps it as is' do
        expect(order.errors.full_messages).to eq(["Items #{code} Quantity must be greater than 0"])
      end
    end

    it 'labels every level of nested arrays' do
      labeled = Class.new(order_class) do
        attribute :title, :string
        def item_label = title
      end
      cart = parent_class('CartParameter', :orders, labeled)
             .new(orders: [{ title: 'First', items: [{ code: 'X', quantity: 0 }, nil] }]).tap(&:valid?)

      expect(cart.errors.full_messages).to contain_exactly(
        'Orders First Items X Quantity must be greater than 0', 'Orders First Items 1 is invalid'
      )
    end

    it 'labels an array inside an object' do
      klass = order_class
      checkout = Class.new(StructuredParams::Params) do
        def self.name = 'CheckoutParameter'

        attribute :order, :object, value_class: klass
      end.new(order: { items: [{ code: 'A', quantity: 0 }] }).tap(&:valid?)

      expect(checkout.errors.full_messages).to eq(['Order Items A Quantity must be greater than 0'])
    end

    it 'labels the validated element when the reader is overridden' do
      order_class.define_method(:items) { super().reverse }
      expect(order.errors.full_messages).to eq(['Items ABC-123 Quantity must be greater than 0'])
    end

    it 'accepts a non-string label' do
      item_class.define_method(:item_label) { quantity }
      expect(order.errors.full_messages).to eq(['Items 0 Quantity must be greater than 0'])
    end

    it 'ignores a base of another class' do
      other = parent_class('OtherParameter', :items, item_class).new(items: [{ code: 'Z' }])
      expect(order_class.human_attribute_name(:'items.0.quantity', base: other)).to eq('Items 0 Quantity')
    end

    it 'does not serialize elements without item_label' do
      item_class.remove_method(:item_label)
      order # validate first, since validation itself may call attributes
      item_class.define_method(:attributes) { |**| raise 'serialized' }
      expect(order.errors.full_messages).to eq(['Items 1 Quantity must be greater than 0'])
    end

    it 'can be a plain attribute' do
      klass = Class.new(StructuredParams::Params) do
        def self.name = 'RowParameter'

        attribute :item_label, :string
        attribute :size, :integer
        validates :size, presence: true
      end
      table = parent_class('TableParameter', :rows, klass).new(rows: [{ item_label: 'R1' }]).tap(&:valid?)

      expect(table.rows.first.item_label).to eq('R1')
      expect(table.errors.full_messages).to eq(["Rows R1 Size can't be blank"])
    end

    context 'with array_index_base: 1' do
      include_context 'with ja locale'

      let(:ja_overrides) do
        { activemodel: { errors: { nested_attribute: {
          array_labeled: '%<parent>s %<index>s「%<label>s」%<child>s'
        } } } }
      end

      before { StructuredParams.configure { |c| c.array_index_base = 1 } }

      it 'shifts only the displayed index' do
        expect(order_class.human_attribute_name(:'items.1.quantity', base: order, locale: :ja))
          .to eq('Items 2「ABC-123」Quantity')
      end
    end

    context 'with ja formats' do
      include_context 'with ja locale'

      let(:ja_overrides) do
        { activemodel: { errors: { nested_attribute: {
          array: '%<parent>s %<index>s 番目の%<child>s',
          array_labeled: '%<parent>s「%<label>s」の%<child>s',
          array_item_labeled: '%<parent>s %<index>s 番目「%<label>s」'
        } } } }
      end

      it 'uses the labeled formats' do
        options = { base: order, locale: :ja }
        expect(order_class.human_attribute_name(:'items.1.quantity', options)).to eq('Items「ABC-123」のQuantity')
        expect(order_class.human_attribute_name(:'items.1', options)).to eq('Items 1 番目「ABC-123」')
      end
    end
  end

  describe 'StructuredParams.configuration.array_index_base' do
    describe 'default (array_index_base: 0, 0-based)' do
      it 'displays raw 0-based indices in the default en format' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('Hobbies 0 Name')
        expect(UserParameter.human_attribute_name(:'hobbies.2.name')).to eq('Hobbies 2 Name')
      end

      context 'with ja locale and array format key' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          { activemodel: { errors: { nested_attribute: { array: '%<parent>s %<index>s 番目の%<child>s' } } } }
        end

        it 'displays 0-based indices in the ja format' do
          expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 0 番目の名前')
          expect(UserParameter.human_attribute_name(:'hobbies.2.name')).to eq('趣味 2 番目の名前')
        end
      end
    end

    describe 'array_index_base: 1 (1-based, human-friendly)' do
      before { StructuredParams.configure { |c| c.array_index_base = 1 } }

      it 'adds 1 to the raw index in the default en format' do
        # path .0. → display 1, path .2. → display 3
        expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('Hobbies 1 Name')
        expect(UserParameter.human_attribute_name(:'hobbies.2.name')).to eq('Hobbies 3 Name')
      end

      it 'adds 1 to the index of the element itself' do
        expect(UserParameter.human_attribute_name(:'hobbies.0')).to eq('Hobbies 1')
      end

      it 'applies to API param error messages as well as Form Object full_messages (same code path)' do
        expect(UserParameter.human_attribute_name(:'hobbies.0.level')).to eq('Hobbies 1 Level')
      end

      context 'with ja locale and array format key' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          { activemodel: { errors: { nested_attribute: { array: '%<parent>s %<index>s 番目の%<child>s' } } } }
        end

        it 'displays 1-based indices in the ja format' do
          expect(UserParameter.human_attribute_name(:'hobbies.0.name')).to eq('趣味 1 番目の名前')
          expect(UserParameter.human_attribute_name(:'hobbies.2.name')).to eq('趣味 3 番目の名前')
        end
      end

      context 'when locale: :ja is passed explicitly' do
        include_context 'with ja locale'

        let(:ja_overrides) do
          { activemodel: { errors: { nested_attribute: { array: '%<parent>s %<index>s 番目の%<child>s' } } } }
        end

        it 'threads both locale option and 1-based index correctly' do
          I18n.with_locale(:en) do
            result = UserParameter.human_attribute_name(:'hobbies.0.name', locale: :ja)
            expect(result).to eq('趣味 1 番目の名前')
          end
        end
      end
    end

    describe 'validation of array_index_base=' do
      it 'raises ArgumentError for values other than 0 or 1' do
        expect { StructuredParams.configure { |c| c.array_index_base = 2 } }
          .to raise_error(ArgumentError, /array_index_base must be 0 or 1/)
      end

      it 'raises ArgumentError for negative values' do
        expect { StructuredParams.configure { |c| c.array_index_base = -1 } }
          .to raise_error(ArgumentError, /array_index_base must be 0 or 1/)
      end

      it 'raises ArgumentError for non-integer values (string)' do
        expect { StructuredParams.configure { |c| c.array_index_base = '1' } }
          .to raise_error(ArgumentError, /array_index_base must be 0 or 1/)
      end

      it 'raises ArgumentError for non-integer values (boolean)' do
        expect { StructuredParams.configure { |c| c.array_index_base = true } }
          .to raise_error(ArgumentError, /array_index_base must be 0 or 1/)
      end

      it 'accepts 0' do
        expect { StructuredParams.configure { |c| c.array_index_base = 0 } }.not_to raise_error
        expect(StructuredParams.configuration.array_index_base).to eq(0)
      end

      it 'accepts 1' do
        expect { StructuredParams.configure { |c| c.array_index_base = 1 } }.not_to raise_error
        expect(StructuredParams.configuration.array_index_base).to eq(1)
      end
    end
  end
end
