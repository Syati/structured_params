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
        .to eq 'schema minimum (>= 1) does not match numeric limit validation (> 0.5)'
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

  describe 'an enum on one side' do
    it 'implies the lengths and limits that all its values satisfy' do
      enum = { 'type' => 'string', 'enum' => %w[card bank] }
      inclusion = { inclusion: { in: %w[card bank] } }

      expect_match(enum.merge('minLength' => 1, 'maxLength' => 4)) { validates :value, inclusion }
      expect_match(enum) { validates :value, length: { maximum: 10 }, **inclusion }
      expect(kinds(enum.merge('maxLength' => 3)) { validates :value, inclusion }).to eq [:missing_constraint]
      expect(kinds(enum) { validates :value, length: { minimum: 5 }, **inclusion }).to eq [:unexpected_constraint]
    end

    it 'equals a limit on both ends when it has one value' do
      [%w[integer integer], %w[number float]].each do |schema_type, type|
        expect_match({ 'type' => schema_type, 'const' => 5 }, type.to_sym) do
          validates :value, numericality: { equal_to: 5 }
        end
      end
      expect(kinds({ 'type' => 'number', 'const' => 5 }, :float) { validates :value, numericality: { equal_to: 6 } })
        .not_to be_empty
    end

    it 'is skipped when a validation that cannot be read may enforce it in another form' do
      range = { 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }
      enum = { 'type' => 'integer', 'enum' => [1, 2, 3] }
      results = [
        check(range, :integer) { validates :value, inclusion: { in: ->(_) { 1..3 } } },
        check(range, :integer) { validates :value, inclusion: { in: [1, 2, 3] }, if: :name },
        check(range.merge('type' => 'number'), :float) { validates :value, inclusion: { in: ->(_) { 1..3 } } },
        check(enum, :integer) { validates :value, inclusion: { in: 1..3 }, if: :name },
        check(enum, :integer) do
          validates :value, inclusion: { in: [1, 2, 3] }, if: :name
          validates :value, numericality: { greater_than: 0 }
        end
      ]

      expect(results).to all(be_valid)
      expect(results.map { |result| result.skipped.empty? }).to all(be false)
    end

    it 'is still reported when the validation that cannot be read limits only one end' do
      expect(kinds({ 'type' => 'integer', 'enum' => [1, 2, 3] }, :integer) do
        validates :value, numericality: { greater_than: 0 }, if: :name
      end).to eq [:missing_constraint]
    end
  end

  describe 'validations that never match' do
    it 'reports a Set of integers for a decimal' do
      expect(kinds({ 'type' => 'number', 'enum' => [1] }, :decimal) { validates :value, inclusion: { in: Set[1] } })
        .to eq [:constraint_mismatch]
    end

    it 'reports symbols in validates_raw' do
      expect(kinds({ 'type' => 'string', 'enum' => %w[a] }) { validates_raw :value, inclusion: { in: %i[a] } })
        .to eq [:constraint_mismatch]
    end

    it 'does not take the numericality of an array for a constraint of its items' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'integer', 'enum' => [1, 2, 3] } }

      expect(kinds(schema, :array, value_type: :integer) { validates :value, numericality: { in: 1..3 } })
        .to eq [:missing_constraint]
    end
  end

  it 'does not raise for malformed keywords' do
    expect_match({ 'type' => 'string', 'maxLength' => '5', 'minLength' => false })
    expect(kinds({ 'type' => 'number', 'enum' => [[1]] }, :float)).to eq [:missing_constraint]
  end

  describe 'further cases' do
    it 'reads less_than and equal_to' do
      expect_match({ 'type' => 'number', 'exclusiveMaximum' => 5 }, :float) do
        validates :value, numericality: { less_than: 5 }
      end
      expect_match({ 'type' => 'number', 'minimum' => 5, 'maximum' => 5 }, :float) do
        validates :value, numericality: { equal_to: 5 }
      end
    end

    it 'uses the strictest of several numeric limits' do
      expect_match({ 'type' => 'number', 'minimum' => 2, 'maximum' => 5 }, :float) do
        validates :value, numericality: { in: 1..5 }
        validates :value, numericality: { in: 2..9 }
      end
      expect_match({ 'type' => 'number', 'exclusiveMaximum' => 5 }, :float) do
        validates :value, numericality: { less_than_or_equal_to: 5 }
        validates :value, numericality: { less_than: 5 }
      end
    end

    it 'rounds fractional limits of an integer to the integers they allow' do
      expect_match({ 'type' => 'integer', 'minimum' => 1, 'maximum' => 9 }, :integer) do
        validates :value, numericality: { greater_than: 0.5, less_than: 9.5 }
      end
      expect_match({ 'type' => 'integer', 'minimum' => 0.5, 'maximum' => 9.5 }, :integer) do
        validates :value, numericality: { greater_than_or_equal_to: 1, less_than_or_equal_to: 9 }
      end
    end

    it 'reads a schema with symbol keys' do
      expect_match({ type: 'integer', minimum: 0, exclusiveMinimum: true }, :integer) do
        validates :value, numericality: { greater_than: 0 }
      end
      expect(kinds({ type: 'string', minLength: 2, maxLength: 3 })).to eq %i[missing_constraint missing_constraint]
    end

    it 'skips validations with unless or on' do
      [{ unless: :name }, { on: :create }].each do |condition|
        result = check({ 'type' => 'string', 'maxLength' => 5 }) do
          validates :value, length: { maximum: 5 }, **condition
        end

        expect(result).to be_valid
        expect(result.skipped.size).to eq 1
      end
    end

    it 'skips numeric limits that are computed at run time' do
      schema = { 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }
      result = check(schema, :integer) do
        validates :value, numericality: { greater_than_or_equal_to: :low, less_than_or_equal_to: -> { 3 } }
      end

      expect(result).to be_valid
      expect(result.skipped.map(&:message)).to contain_exactly(a_string_including('minimum'),
                                                               a_string_including('maximum'))
    end

    it 'reports a broken or external reference once' do
      broken = { '$ref' => '#/components/schemas/Missing' }
      external = { '$ref' => 'other.yml#/Kind' }
      validations = proc { validates :value, inclusion: { in: %w[a] } }

      [[broken, :string, {}], [{ 'type' => 'array', 'items' => broken }, :array, { value_type: :string }]]
        .each do |property, type, options|
          expect(kinds(property, type, **options, &validations)).to eq [:unresolved_reference]
        end
      [[external.merge('type' => 'string'), :string, {}],
       [{ 'type' => 'array', 'items' => external }, :array, { value_type: :string }]].each do |property, type, options|
        result = check(property, type, **options, &validations)

        expect(result.errors).to be_empty
        expect(result.skipped.map(&:message)).to contain_exactly(a_string_including('external reference'))
      end
    end

    it 'leaves out schemas that the type comparison already skipped' do
      [{ 'type' => 'string', 'allOf' => [{ 'maxLength' => 5 }, { 'minLength' => 1 }] },
       { 'type' => %w[string integer], 'maxLength' => 5 }].each do |schema|
        result = check(schema) { validates :value, length: { maximum: 3 } }

        expect(result.errors).to be_empty
        expect(result.skipped.size).to eq 1
      end
    end

    it 'skips a union for any constraint, in the schema or in the class' do
      union = ->(option) { { 'anyOf' => [option, { 'type' => 'string' }] } }

      [{ 'type' => 'string', 'minLength' => 1 }, { 'type' => 'string', 'maxLength' => 3 },
       { 'type' => 'number', 'maximum' => 3 }].each do |option|
        expect(check(union.call(option)).skipped.size).to eq 1
      end
      expect(check(union.call({ 'type' => 'integer' }).merge('maxLength' => 3)).skipped.size).to eq 1
      plain = union.call({ 'type' => 'integer' })
      [{ length: { maximum: 3 } }, { numericality: { greater_than: 1 } }, { numericality: { in: 1..3 } },
       { comparison: { greater_than: 1 } }].each do |validation|
        expect(check(plain) { validates :value, validation }.skipped.size).to eq 1
      end
      expect(check(plain) { validates_raw :value, inclusion: { in: %w[a] } }.skipped.size).to eq 1
    end

    it 'reads the referenced options of a union' do
      document = lambda do |kind|
        { 'type' => 'object', 'Kind' => kind,
          'properties' => { 'value' => { 'anyOf' => [{ '$ref' => '#/Kind' }, { 'type' => 'string' }] } } }
      end
      parameter_class = Class.new(StructuredParams::Params) { attribute :value, :string }
      skipped = lambda do |kind|
        described_class.call(schema: document.call(kind), parameter_class: parameter_class).skipped.map(&:message)
      end

      expect(skipped.call({ 'type' => 'integer', 'maximum' => 3 }))
        .to contain_exactly(a_string_including('constraints'))
      expect(skipped.call({ 'type' => 'object', 'maxLength' => 3, 'properties' => {} }))
        .to contain_exactly(a_string_including('outside the supported'))
    end

    it 'follows a reference in array items' do
      parameter_class = Class.new(StructuredParams::Params) { attribute :value, :array, value_type: :string }
      schema = { 'type' => 'object', 'Kind' => { 'type' => 'string', 'enum' => %w[a] },
                 'properties' => { 'value' => { 'type' => 'array', 'items' => { '$ref' => '#/Kind' } } } }

      result = described_class.call(schema: schema, parameter_class: parameter_class)

      expect(result.errors).to contain_exactly(have_attributes(kind: :missing_constraint, path: 'value[]'))
    end

    it 'reports only the type or the missing declaration of array items' do
      expect(kinds({ 'type' => 'array', 'items' => { 'type' => 'integer', 'enum' => [1] } }, :array,
                   value_type: :string))
        .to eq [:type_mismatch]
      result = check({ 'type' => 'array' }, :array, value_type: :string)
      expect(result.errors).to be_empty
      expect(result.skipped.size).to eq 1
    end

    it 'skips a range inclusion of array items, and does not skip allow_blank there' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'integer', 'enum' => [1, 2] } }

      result = check(schema, :array, value_type: :integer) { validates :value, inclusion: { in: 1..2 } }
      expect(result).to be_valid
      expect(result.skipped.map(&:path)).to eq ['value[]']
      strings = { 'type' => 'array', 'items' => { 'type' => 'string', 'enum' => %w[a] } }
      expect_match(strings, :array, value_type: :string) do
        validates :value, inclusion: { in: %w[a] }, allow_blank: true
      end
    end

    it 'treats allow_blank presence as no presence' do
      expect(kinds({ 'type' => 'string', 'minLength' => 1 }) { validates :value, presence: { allow_blank: true } })
        .to eq [:missing_constraint]
    end

    it 'lets an unconditional presence count next to a conditional one' do
      expect_match({ 'type' => 'string', 'minLength' => 1 }) do
        validates :value, presence: true
        validates :value, presence: true, if: :name
      end
    end

    it 'skips an allow_blank minimum of an array' do
      schema = { 'type' => 'array', 'items' => { 'type' => 'string' }, 'minItems' => 2 }
      result = check(schema, :array, value_type: :string) do
        validates :value, length: { minimum: 2 }, allow_blank: true
      end

      expect(result).to be_valid
      expect(result.skipped.size).to eq 1
      expect_match(schema, :array, value_type: :string) do
        validates :value, length: { minimum: 1 }
        validates :value, length: { minimum: 2 }
      end
    end

    it 'does not let a conditional presence hide other limits' do
      expect(kinds({ 'type' => 'string', 'minLength' => 2 }) { validates :value, presence: true, if: :name })
        .to eq [:missing_constraint]
      expect(kinds({ 'type' => 'string', 'minLength' => 1 }) do
        validates :value, presence: true, if: :name
        validates :value, length: { minimum: 3 }
      end).to eq [:constraint_mismatch]
      expect(kinds({ 'type' => 'string', 'maxLength' => 1 }) { validates :value, presence: true, if: :name })
        .to eq [:missing_constraint]
      expect(kinds({ 'type' => 'string', 'maxLength' => 1 }) { validates :value, presence: true })
        .to eq [:missing_constraint]
    end

    it 'does not equate a list with a shifted range of the same size' do
      expect(kinds({ 'type' => 'integer', 'enum' => [2, 3, 4] }, :integer) do
        validates :value, inclusion: { in: 1..3 }
      end)
        .to eq %i[missing_constraint unexpected_constraint]
    end

    it 'can ignore each constraint kind' do
      { unexpected_constraint: [{ 'type' => 'string' }, 3],
        constraint_mismatch: [{ 'type' => 'string', 'maxLength' => 5 }, 3] }.each do |kind, (schema, maximum)|
        StructuredParams::OpenAPI.configure { |config| config.ignore_drift(path: 'value', kind: kind) }

        result = check(schema) { validates :value, length: { maximum: maximum } }
        expect(result).to be_valid
        expect(result.ignored.map(&:kind)).to eq [kind]
      end
    end

    it 'reads an unquoted YAML enum of a string attribute as strings' do
      expect_match({ 'type' => 'string', 'enum' => [true, 1] }) { validates :value, inclusion: { in: %w[true 1] } }
    end

    it 'does not equate enum members that differ for a number' do
      expect(kinds({ 'type' => 'number', 'enum' => [1, 2, 3] }, :float) do
        validates :value, numericality: { in: 1..3 }
      end)
        .not_to be_empty
    end

    it 'takes exclusiveMinimum: false for an inclusive limit' do
      expect_match({ 'type' => 'number', 'minimum' => 1, 'exclusiveMinimum' => false }, :float) do
        validates :value, numericality: { greater_than_or_equal_to: 1 }
      end
    end

    it 'reads open-ended ranges' do
      expect_match({ 'type' => 'integer', 'minimum' => 1 }, :integer) { validates :value, inclusion: { in: 1.. } }
      expect_match({ 'type' => 'integer', 'maximum' => 9 }, :integer) { validates :value, inclusion: { in: ..9 } }
    end

    it 'shows a decimal value without an exponent' do
      result = check({ 'type' => 'number' }, :decimal) do
        validates :value, numericality: { less_than: BigDecimal('0.5') }
      end
      expect(result.errors.first.message)
        .to eq 'numeric limit validation (< 0.5) has no matching schema maximum'
    end

    it 'accepts limits that allow everything' do
      expect_match({ 'type' => 'integer' }, :integer) do
        validates :value, numericality: { less_than: Float::INFINITY }
      end
    end

    it 'reports a list next to an unread one only against the limits it lacks' do
      result = check({ 'type' => 'integer', 'minimum' => 1, 'maximum' => 9 }, :integer) do
        validates :value, inclusion: { in: [1, 2] }
        validates :value, inclusion: { in: [1] }, if: :name
      end
      expect(result.errors.map(&:kind)).to eq [:unexpected_constraint]
    end

    it 'does not equate a list with a range when either side has more constraints' do
      range = { 'type' => 'integer', 'minimum' => 1, 'maximum' => 3 }

      expect(kinds(range.merge('enum' => [1, 2]), :integer) { validates :value, inclusion: { in: [1, 2, 3] } })
        .to eq [:constraint_mismatch]
      expect(kinds({ 'type' => 'integer', 'enum' => [1, 2, 3], 'minimum' => 2 }, :integer) do
        validates :value, inclusion: { in: 1..3 }
      end).to include(:constraint_mismatch)
    end

    it 'reports a minimum that some enum values break' do
      expect(kinds({ 'type' => 'integer', 'enum' => [1, 2, 3], 'minimum' => 2 }, :integer) do
        validates :value, inclusion: { in: [1, 2, 3] }
      end).to eq [:missing_constraint]
    end

    it 'skips a string range, which cannot be compared' do
      result = check({ 'type' => 'string' }) { validates :value, inclusion: { in: 'a'..'c' } }

      expect(result).to be_valid
      expect(result.skipped.size).to eq 1
    end

    it 'skips allow_blank when presence is conditional' do
      result = check({ 'type' => 'string', 'enum' => %w[a] }) do
        validates :value, inclusion: { in: %w[a] }, allow_blank: true
        validates :value, presence: true, if: :name
      end

      expect(result.skipped.size).to eq 1
    end

    it 'reports a broken reference in a union once' do
      union = { 'anyOf' => [{ '$ref' => '#/components/schemas/Missing' }, { 'type' => 'string' }] }

      expect(kinds(union) { validates :value, length: { maximum: 5 } }).to eq [:unresolved_reference]
    end

    it 'compares an unconditional minimum of 1 next to a conditional presence' do
      expect_match({ 'type' => 'string', 'minLength' => 1 }) do
        validates :value, length: { minimum: 1 }
        validates :value, presence: true, if: :name
      end
    end

    it 'does not raise for enum members of another type next to a limit' do
      expect(kinds({ 'type' => 'integer', 'enum' => [1] }, :integer) do
        validates :value, inclusion: { in: ['x', 1] }, numericality: { greater_than: 0 }
      end).to include(:constraint_mismatch)
    end
  end
end
