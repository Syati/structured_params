---
title: バリデーション
description: ネスト構造で ActiveModel バリデーションを使う
---

StructuredParams は ActiveModel をベースにしているので、標準の ActiveModel バリデーションをすべて使えます。ネストしたオブジェクトや配列も自動で検証されます。

## 基本のバリデーション

```ruby
class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :age, :integer
  attribute :email, :string
  attribute :address, :object, value_class: AddressParams
  
  validates :name, presence: true, length: { minimum: 2 }
  validates :age, presence: true, numericality: { greater_than: 0 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :address, presence: true
  
  validate :custom_validation
  
  private
  
  def custom_validation
    errors.add(:age, "must be adult") if age && age < 18
  end
end
```

## 変換前の値を検証する（`validates_raw`）

`validates_raw` は、型変換前の入力値を検証します。`"12x"` のように一部だけが数字の文字列は、そのままだと気付かないうちに変換されるため、これを拒否したいときに使います。

```ruby
class UserParams < StructuredParams::Params
  attribute :age, :integer

  validates_raw :age, format: { with: /\A\d+\z/, message: 'must be numeric string' }
end

params = UserParams.new(age: '12x')
params.valid? # => false
params.errors.to_hash # => { age: ["must be numeric string"] }
```

`validates_raw` は内部で `*_before_type_cast` を使い、エラーを元の属性に付け替えます。そのため、通常の使い方では `errors[:age_before_type_cast]` は空のままです。

### `validates_raw` と `validates` を組み合わせる

同じ属性に両方を使えます。どちらも失敗した場合は、それぞれのメッセージが同じ属性のキーに追加されます。

```ruby
class UserParams < StructuredParams::Params
  attribute :score, :integer

  validates_raw :score, format: { with: /\A\d+\z/, message: 'must be numeric string' }
  validates :score, numericality: { greater_than_or_equal_to: 0 }
end

params = UserParams.new(score: 'abc')
params.valid? # => false
params.errors[:score]
# => validates_raw と validates の両方のエラーが入る
```

## ネスト構造のバリデーション

親オブジェクトの `valid?` を呼ぶと、ネストしたすべてのオブジェクトと配列も検証されます。エラーはドット記法（`address.postal_code`、`hobbies.0.name` など）で親にまとめられます。

```ruby
class AddressParams < StructuredParams::Params
  attribute :street, :string
  attribute :city, :string
  attribute :postal_code, :string
  
  validates :street, presence: true
  validates :city, presence: true
  validates :postal_code, presence: true, format: { with: /\A\d{5}\z/ }
end

class HobbyParams < StructuredParams::Params
  attribute :name, :string
  attribute :level, :string
  
  validates :name, presence: true
  validates :level, inclusion: { in: %w[beginner intermediate advanced] }
end

class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :address, :object, value_class: AddressParams
  attribute :hobbies, :array, value_class: HobbyParams
  
  validates :name, presence: true
  validates :address, presence: true
end
```

`hobbies` 配列の各要素は、`valid?` を呼ぶと自動で検証されます。配列の属性のために、親クラスで `validates` を宣言する必要はありません。

### 型の違う値

ネストした属性に型の違う値を渡すと、例外にはならず、`nil` に変換されて `:invalid` エラーになります。

```ruby
user_params = UserParams.new(name: "Alice", address: "x", hobbies: [nil])
user_params.valid?                 # => false
user_params.errors[:address]       # => ["is invalid", "can't be blank"]
user_params.errors[:"hobbies.0"]   # => ["is invalid"]
```

そのため、独自のバリデーションではオブジェクトの配列の要素が `nil` のことがあります。要素のメソッドを呼ぶときは `hobbies&.compact` を使ってください。

プリミティブ配列（`value_type`）に渡せるのは、スカラー値の配列か `nil` だけです。`tags: "x"` や `tags: ["a", { b: 1 }]` などを渡すと、属性全体が `nil` になり、`:invalid` エラーが付きます。

`ActionController::Parameters` を渡した場合も同じエラーになりますが、次の点が違います。

- オブジェクトの配列に含まれる空文字（`hobbies: [""]`）は無視します。Rails のフォームが、未選択を示すために送るためです。
- 通常の属性に渡した Hash や配列（`name: { a: 1 }`）は、Strong Parameters が取り除きます。送られなかった場合と同じ扱いで、`nil`（`default:` があればその値）になり、`:invalid` エラーは付きません。
- 自分で `permit` を呼んでその結果を `new` に渡した場合と、クラスで `permit` を上書きした場合は、取り除かれた値が残らないのでエラーにできません。
- `action_on_unpermitted_parameters = :raise` の場合は、`address: "x"` のように属性ごと取り除かれると、エラーを付ける前に Rails が例外を発生させます。`hobbies: ["x"]` のように配列の要素だけが取り除かれる場合は、`:invalid` エラーになります。

`UserParams.new` に Hash と `ActionController::Parameters` 以外を直接渡すと、これまでどおり `ArgumentError` になります。また、ネストした属性に未知のキーを含む通常の Hash を渡すと、その属性を最初に読むか検証したときに `ActiveModel::UnknownAttributeError` になります。
