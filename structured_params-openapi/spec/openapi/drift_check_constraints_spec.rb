# frozen_string_literal: true

require 'spec_helper'

RSpec.describe StructuredParams::OpenAPI::DriftCheck do
  before { StructuredParams::OpenAPI.configure { |config| config.check_constraints = true } }

  after { StructuredParams::OpenAPI.reset_configuration! }

  # Checks a class with the single attribute +value+ against +property+.
  def check(property, type = :string, **options, &validations)
    parameter_class = Class.new(StructuredParams::Params) do
      attribute :value, type, **options
      class_eval(&validations) if validations
    end
    schema = { 'type' => 'object', 'properties' => { 'value' => property } }
    described_class.call(schema: schema, parameter_class: parameter_class)
  end

  def kinds(...) = check(...).errors.map(&:kind)

  def expect_match(...)
    result = check(...)
    expect(result.errors).to be_empty
    expect(result.skipped).to be_empty
  end

  it 'compares nothing unless it is enabled' do
    StructuredParams::OpenAPI.reset_configuration!

    expect_match({ 'type' => 'string', 'enum' => %w[a b], 'maxLength' => 3 })
  end

  describe 'enum' do
    let(:schema) { { 'type' => 'string', 'enum' => %w[card bank] } }

    it 'accepts the same values in any order' do
      expect_match(schema) { validates :value, inclusion: { in: %w[bank card] } }
      expect_match(schema) { validates :value, inclusion: { within: Set['bank', 'card'] }, allow_nil: true }
    end

    it 'reports a value on one side only, with both lists' do
      result = check(schema) { validates :value, inclusion: { in: %w[card] } }

      expect(result.errors).to contain_exactly(
        have_attributes(kind: :constraint_mismatch, path: 'value',
                        message: 'schema enum ["card", "bank"] does not match inclusion validation ["card"]')
      )
    end

    it 'reports a constraint that only one side has' do
      expect(kinds(schema)).to eq [:missing_constraint]
      expect(kinds({ 'type' => 'string' }) { validates :value, inclusion: { in: %w[a] } })
        .to eq [:unexpected_constraint]
    end

    it 'reports symbols, which inclusion never matches for a string' do
      expect(kinds(schema) { validates :value, inclusion: { in: %i[card bank] } }).to eq [:constraint_mismatch]
    end

    it 'casts the schema values to the attribute type' do
      expect_match({ 'type' => 'string', 'enum' => ['2026-01-01'] }, :date) do
        validates :value, inclusion: { in: [Date.new(2026, 1, 1)] }
      end
      expect_match({ 'type' => 'number', 'enum' => [0.1, 1] }, :decimal) do
        validates :value, inclusion: { in: [BigDecimal('0.1'), 1] }
      end
    end

    it 'ignores null in a nullable enum' do
      expect_match({ 'type' => 'string', 'nullable' => true, 'enum' => ['a', nil] }) do
        validates :value, inclusion: { in: ['a', nil] }
      end
    end

    it 'treats const as an enum of one value' do
      expect_match({ 'type' => 'string', 'const' => 'a' }) { validates :value, inclusion: { in: %w[a] } }
    end

    it 'does not take the boolean presence idiom for a constraint' do
      expect_match({ 'type' => 'boolean' }, :boolean) { validates :value, inclusion: { in: [true, false] } }
    end

    it 'treats an integer enum and the range with the same values as equal' do
      expect_match({ 'type' => 'integer', 'enum' => [3, 1, 2] }, :integer) { validates :value, inclusion: { in: 1..3 } }
      expect_match({ 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }, :integer) do
        validates :value, inclusion: { in: [1, 2, 3] }
      end
      expect(kinds({ 'type' => 'integer', 'enum' => [1, 3] }, :integer) { validates :value, inclusion: { in: 1..3 } })
        .not_to be_empty
    end

    it 'counts only the integers of an inclusion list for a range' do
      schema = { 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }

      [[1, 1.5, 3], [1, 'x', 3]].each do |list|
        expect(kinds(schema, :integer) { validates :value, inclusion: { in: list } }).not_to be_empty
      end
    end

    it 'does not ask for limits that the enum already implies' do
      schema = { 'type' => 'integer', 'enum' => [1, 2, 3], 'minimum' => 1, 'maximum' => 3 }

      expect_match(schema, :integer) { validates :value, inclusion: { in: [1, 2, 3] } }
      expect_match(schema, :integer) { validates :value, inclusion: { in: 1..3 } }
      expect_match({ 'type' => 'number', 'enum' => [1, 5] }, :float) do
        validates :value, inclusion: { in: [1, 5] }, numericality: { greater_than: 0 }
      end
      expect(kinds(schema, :integer)).to eq [:missing_constraint]
      expect(kinds(schema.merge('maximum' => 2), :integer) { validates :value, inclusion: { in: [1, 2, 3] } })
        .to eq [:missing_constraint]
      expect(kinds(schema.merge('exclusiveMinimum' => 1, 'type' => 'number'), :float) do
        validates :value, inclusion: { in: [1, 2, 3] }
      end).to eq [:missing_constraint]
    end

    it 'requires both const and enum' do
      schema = { 'type' => 'integer', 'const' => 1 }

      expect_match(schema.merge('enum' => [1, 2]), :integer) { validates :value, inclusion: { in: [1] } }
      expect(kinds(schema.merge('enum' => [2, 3]), :integer) { validates :value, inclusion: { in: [1] } })
        .to eq [:constraint_mismatch]
    end

    it 'looks up the members of a Set or a Hash by type, as inclusion does' do
      schema = { 'type' => 'integer', 'enum' => [1] }

      expect_match(schema, :integer) { validates :value, inclusion: { in: [1.0] } }
      [Set[1.0], { 1.0 => true }].each do |members|
        expect(kinds(schema, :integer) { validates :value, inclusion: { in: members } }).to eq [:constraint_mismatch]
      end
      expect_match(schema, :integer) { validates_raw :value, inclusion: { in: Set['1'] } }
    end

    it 'reports members that the attribute type cannot cast' do
      schema = { 'type' => 'number', 'enum' => [1] }

      expect(kinds(schema, :float) { validates :value, inclusion: { in: Set[:one] } }).to eq [:constraint_mismatch]
      expect(kinds(schema, :float) { validates_raw :value, inclusion: { in: [:one] } }).to eq [:constraint_mismatch]
    end

    it 'reads the keys of a Hash, as inclusion does' do
      expect_match(schema) { validates :value, inclusion: { in: { 'card' => 1, 'bank' => 2 } } }
    end

    it 'reads validates_raw' do
      expect_match({ 'type' => 'integer', 'enum' => [1, 2] }, :integer) do
        validates_raw :value, inclusion: { in: %w[1 2] }
      end
    end
  end

  describe 'length' do
    let(:schema) { { 'type' => 'string', 'minLength' => 2, 'maxLength' => 5 } }

    it 'accepts the same limits written in different ways' do
      expect_match(schema) { validates :value, length: { minimum: 2, maximum: 5 } }
      expect_match(schema) { validates :value, length: { in: 2..5 } }
      expect_match({ 'type' => 'string', 'minLength' => 3, 'maxLength' => 3 }) { validates :value, length: { is: 3 } }
    end

    it 'reports each limit separately' do
      result = check(schema) { validates :value, length: { maximum: 6 } }

      expect(result.errors.map { |issue| [issue.kind, issue.message] }).to contain_exactly(
        [:missing_constraint, 'schema minLength 2 has no matching length validation'],
        [:constraint_mismatch, 'schema maxLength 5 does not match length validation 6']
      )
    end

    it 'uses the strictest of several validations' do
      expect_match(schema) do
        validates :value, length: { in: 1..5 }
        validates :value, length: { in: 2..9 }
      end
    end

    it 'treats presence as a minimum of 1, on either side' do
      expect_match({ 'type' => 'string', 'minLength' => 1 }) { validates :value, presence: true }
      expect_match({ 'type' => 'string', 'minLength' => 1 }) { validates :value, presence: true, allow_nil: true }
      expect_match({ 'type' => 'string' }) { validates :value, presence: true, length: { minimum: 1 } }
      expect(kinds({ 'type' => 'string', 'minLength' => 2 }) { validates :value, presence: true })
        .to eq [:missing_constraint]
    end

    it 'reports a mismatch when both sides have a minimum, even with presence' do
      [[1, 2], [5, 1]].each do |schema_minimum, minimum|
        result = check({ 'type' => 'string', 'minLength' => schema_minimum }) do
          validates :value, presence: true, length: { minimum: minimum }
        end

        expect(result.errors.map(&:kind)).to eq [:constraint_mismatch]
      end
    end

    it 'ignores a minimum of 0' do
      expect_match({ 'type' => 'string', 'minLength' => 0 })
      expect_match({ 'type' => 'string' }) { validates :value, length: { minimum: 0 } }
    end

    it 'ignores an infinite limit only when it allows every length' do
      expect_match({ 'type' => 'string' }) { validates :value, length: { maximum: Float::INFINITY } }
      expect(kinds({ 'type' => 'string' }) { validates :value, length: { minimum: Float::INFINITY } })
        .to eq [:unexpected_constraint]
    end
  end

  describe 'numeric limits' do
    it 'accepts the same limits, inclusive and exclusive' do
      expect_match({ 'type' => 'integer', 'minimum' => 1, 'maximum' => 10 }, :integer) do
        validates :value, numericality: { greater_than_or_equal_to: 1, less_than_or_equal_to: 10 }
      end
      expect_match({ 'type' => 'number', 'minimum' => 0, 'exclusiveMinimum' => true }, :decimal) do
        validates :value, numericality: { greater_than: 0 }
      end
      expect_match({ 'type' => 'number', 'exclusiveMinimum' => 0 }, :float) do
        validates :value, comparison: { greater_than: 0 }
      end
    end

    it 'treats > 0 and >= 1 as the same for integers only' do
      expect_match({ 'type' => 'integer', 'minimum' => 1 }, :integer) do
        validates :value, numericality: { greater_than: 0 }
      end
      expect(kinds({ 'type' => 'number', 'minimum' => 1 }, :float) do
        validates :value, numericality: { greater_than: 0 }
      end).to eq [:constraint_mismatch]
    end

    it 'reads ranges from numericality and inclusion' do
      schema = { 'type' => 'integer', 'minimum' => 1, 'maximum' => 10 }
      expect_match(schema, :integer) { validates :value, numericality: { in: 1..10 } }
      expect_match(schema, :integer) { validates :value, inclusion: { in: 1...11 } }
    end

    it 'shows the limits in the message' do
      result = check({ 'type' => 'number', 'minimum' => 1 }, :decimal) do
        validates :value, numericality: { greater_than: BigDecimal('0.5') }
      end

      expect(result.errors.first.message)
        .to eq 'schema minimum (>= 1) does not match numericality validation (> 0.5)'
    end

    it 'ignores numericality without limits' do
      expect_match({ 'type' => 'integer' }, :integer) { validates :value, numericality: { only_integer: true } }
    end
  end

  describe 'arrays' do
    it 'compares minItems and maxItems with length' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'string' }, 'minItems' => 1, 'maxItems' => 3 }

      expect_match(schema, :array, value_type: :string) { validates :value, presence: true, length: { maximum: 3 } }
      expect(kinds(schema, :array, value_type: :string)).to eq %i[missing_constraint missing_constraint]
    end

    it 'compares the enum of the items with inclusion, which checks each element' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'string', 'enum' => %w[a b] } }

      expect_match(schema, :array, value_type: :string) { validates :value, inclusion: { in: %w[a b] } }
      expect(check(schema, :array, value_type: :string).errors)
        .to contain_exactly(have_attributes(kind: :missing_constraint, path: 'value[]'))
    end

    it 'skips other constraints of the items' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'string', 'maxLength' => 3 } }
      result = check(schema, :array, value_type: :string)

      expect(result).to be_valid
      expect(result.skipped).to contain_exactly(have_attributes(path: 'value[]', message: a_string_including('enum')))
    end
  end

  describe 'validations that cannot be read' do
    it 'skips conditional and dynamic validations' do
      schema = { 'type' => 'string', 'maxLength' => 5 }
      conditional = check(schema) { validates :value, length: { maximum: 5 }, if: :name }
      dynamic = check(schema) { validates :value, length: { maximum: -> { 5 } } }

      expect([conditional, dynamic]).to all(be_valid)
      expect([conditional, dynamic].map { |result| result.skipped.map(&:path) }).to eq [['value'], ['value']]
    end

    it 'skips a dynamic inclusion and a conditional presence that may enforce minLength' do
      expect(check({ 'type' => 'string', 'enum' => %w[a] }) { validates :value, inclusion: { in: ->(_) { %w[a] } } }
        .skipped.size).to eq 1
      expect(check({ 'type' => 'string', 'minLength' => 1 }) { validates :value, presence: true, if: :name }
        .skipped.size).to eq 1
    end

    it 'reports a limit that is stricter than the schema even without the conditional one' do
      schema = { 'type' => 'string', 'maxLength' => 5 }
      { 3 => [:constraint_mismatch], 5 => [], 9 => [] }.each do |maximum, expected|
        result = check(schema) do
          validates :value, length: { maximum: maximum }
          validates :value, length: { maximum: 2 }, if: :name
        end

        expect(result.errors.map(&:kind)).to eq expected
        expect(result.skipped.size).to eq(expected.empty? ? 1 : 0)
      end
    end

    it 'reports other constraints that are stricter without the conditional one' do
      expect(kinds({ 'type' => 'string', 'enum' => %w[a b] }) do
        validates :value, inclusion: { in: %w[a] }
        validates :value, inclusion: { in: %w[b] }, if: :name
      end).to eq [:constraint_mismatch]
      expect(kinds({ 'type' => 'integer', 'minimum' => 1 }, :integer) do
        validates :value, numericality: { greater_than: 4 }
        validates :value, numericality: { greater_than: 5 }, if: :name
      end).to eq [:constraint_mismatch]
      expect(kinds({ 'type' => 'string' }) do
        validates :value, length: { maximum: 3 }
        validates :value, length: { maximum: 2 }, if: :name
      end).to eq [:unexpected_constraint]
    end

    it 'still treats a list and a range as equal next to a conditional validation' do
      result = check({ 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }, :integer) do
        validates :value, inclusion: { in: [1, 2, 3] }
        validates :value, inclusion: { in: [1] }, if: :name
      end

      expect(result).to be_valid
      expect(result.skipped.size).to eq 1
    end

    it 'skips a conditional minimum when the other validations only require presence' do
      result = check({ 'type' => 'string' }) do
        validates :value, presence: true, length: { minimum: 1 }
        validates :value, length: { minimum: 3 }, if: :name
      end

      expect(result).to be_valid
      expect(result.skipped.size).to eq 1
    end

    it 'skips except_on', if: ActiveModel::VERSION::MAJOR >= 8 do
      result = check({ 'type' => 'string', 'maxLength' => 5 }) do
        validates :value, length: { maximum: 5 }, except_on: :draft
      end

      expect(result.skipped.size).to eq 1
    end

    it 'skips allow_blank only where a blank value would break the constraint' do
      enum = { 'type' => 'string', 'enum' => %w[a] }

      expect(check(enum) { validates :value, inclusion: { in: %w[a] }, allow_blank: true }.skipped.size).to eq 1
      expect_match(enum) { validates :value, presence: true, inclusion: { in: %w[a], allow_blank: true } }
      expect_match({ 'type' => 'string', 'maxLength' => 5 }) do
        validates :value, length: { maximum: 5 }, allow_blank: true
      end
      expect_match({ 'type' => 'integer', 'enum' => [1] }, :integer) do
        validates :value, inclusion: { in: [1] }, allow_blank: true
      end
      expect(check({ 'type' => 'boolean', 'const' => true }, :boolean) do
        validates :value, inclusion: { in: [true] }, allow_blank: true
      end.skipped.size).to eq 1
    end

    it 'skips constraints inside a scalar union' do
      union = { 'anyOf' => [{ 'type' => 'string', 'enum' => %w[a] }, { 'type' => 'string' }] }

      expect(check(union).skipped)
        .to contain_exactly(have_attributes(path: 'value', message: a_string_including('anyOf')))
      plain = { 'anyOf' => [{ 'type' => 'string' }, { 'type' => 'integer' }] }
      expect_match(plain) { validates :value, numericality: true }
      expect(check(plain) { validates :value, inclusion: { in: %w[a] } }.skipped.size).to eq 1
    end

    it 'skips a union only for keywords that restrict something' do
      union = ->(option) { { 'anyOf' => [option, { 'type' => 'string' }] } }

      [{ 'type' => 'string', 'minLength' => 0 }, { 'type' => 'string', 'enum' => [nil] },
       { 'type' => 'boolean', 'enum' => [true, false] },
       { 'type' => 'number', 'exclusiveMinimum' => false }].each { |option| expect_match(union.call(option)) }
      [{ 'type' => 'boolean', 'enum' => [false] }, { 'type' => 'boolean', 'const' => false },
       { 'type' => 'number', 'exclusiveMinimum' => 0 }].each do |option|
        expect(check(union.call(option)).skipped.size).to eq 1
      end
    end

    it 'skips a union of array items only for constraints of the items' do
      items = { 'anyOf' => [{ 'type' => 'string' }, { 'type' => 'integer' }] }
      schema = { 'type' => 'array', 'maxItems' => 3, 'items' => items }

      expect_match(schema, :array, value_type: :string) { validates :value, length: { maximum: 3 } }
      result = check(schema, :array, value_type: :string) do
        validates :value, length: { maximum: 3 }, inclusion: { in: %w[a] }
      end
      expect(result.skipped.map(&:path)).to eq ['value[]']
    end
  end

  it 'reports only the type when the types differ' do
    expect(kinds({ 'type' => 'integer', 'minimum' => 1 }, :string)).to eq [:type_mismatch]
  end

  it 'follows references and nullable unions' do
    kind = { 'type' => 'string', 'enum' => %w[a b] }
    property = { 'oneOf' => [{ '$ref' => '#/components/schemas/Kind' }, { 'type' => 'null' }] }
    document = { 'components' => { 'schemas' => {
      'Kind' => kind, 'Request' => { 'type' => 'object', 'properties' => { 'kind' => property } }
    } } }
    parameter_class = Class.new(StructuredParams::Params) { attribute :kind, :string }

    result = described_class.call(openapi: document, schema: 'Request', parameter_class: parameter_class)

    expect(result.errors).to contain_exactly(have_attributes(kind: :missing_constraint, path: 'kind'))
  end

  it 'compares nested objects and reports their full path' do
    item_class = Class.new(StructuredParams::Params) { attribute :sku, :string }
    items = { 'type' => 'object', 'properties' => { 'sku' => { 'type' => 'string', 'maxLength' => 8 } } }

    result = check({ 'type' => 'array', 'items' => items }, :array, value_class: item_class)

    expect(result.errors).to contain_exactly(have_attributes(kind: :missing_constraint, path: 'value[].sku'))
  end

  it 'can be ignored by path and kind' do
    StructuredParams::OpenAPI.configure { |config| config.ignore_drift(path: 'value', kind: :missing_constraint) }

    result = check({ 'type' => 'string', 'maxLength' => 5 })

    expect(result).to be_valid
    expect(result.ignored.map(&:path)).to eq ['value']
  end
end
