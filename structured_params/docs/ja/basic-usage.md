---
title: 基本的な使い方
description: パラメータクラス、ネストオブジェクト、配列を定義する
---

パラメータクラスは、`StructuredParams::Params` を継承して定義します。`attribute` で型付きの属性を宣言し、標準の ActiveModel バリデーションを使います。

このページのコントローラーの例は、パラメータがトップレベルで送られる JSON API（`{ "name": "Alice" }`）を想定しています。`user` などのキーの下にネストされる HTML フォームについては、[フォームオブジェクト](https://structured-params.docs7.io/ja/form-objects)を参照してください。属性の定義方法はどちらも同じです。

## 基本のパラメータクラス

```ruby
class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :age, :integer
  attribute :email, :string
  
  validates :name, presence: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }
end

# API コントローラーで使用
def create
  user_params = UserParams.new(params)
  if user_params.valid?
    User.create!(user_params.attributes)
  else
    render json: { errors: user_params.errors }
  end
end
```

## デフォルト値

送られなかった属性の値は `default:` で指定します。呼び出しのたびに値を作る場合は lambda を渡します。

```ruby
class SearchParams < StructuredParams::Params
  attribute :sort,     :string,  default: "name"
  attribute :per_page, :integer, default: 20
  attribute :tags,     :array,   value_type: :string, default: -> { [] }
end

SearchParams.new({}).attributes
# => { "sort" => "name", "per_page" => 20, "tags" => [] }

SearchParams.new(per_page: nil).per_page   # => nil
```

キーが `null` で送られた場合、デフォルト値は使われません。PATCH ではデフォルト値が既存の値を上書きすることがあります。[PATCH での部分更新](https://structured-params.docs7.io/ja/serialization#patch-での部分更新)を参照してください。

## ネストオブジェクト

ネストしたオブジェクトは、`attribute :name, :object, value_class: SomeParams` で定義します。

```ruby
class AddressParams < StructuredParams::Params
  attribute :street, :string
  attribute :city, :string
  attribute :postal_code, :string
end

class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :address, :object, value_class: AddressParams
end

# 使用例
params = {
  name: "John Doe",
  address: {
    street: "123 Main St",
    city: "New York",
    postal_code: "10001"
  }
}

user_params = UserParams.new(params)
user_params.address        # => AddressParams のインスタンス
user_params.address.city   # => "New York"
```

## 配列

配列の属性は、`attribute :name, :array, ...` で定義します。要素がプリミティブ型なら `value_type` を、オブジェクトなら `value_class` を指定します。

### プリミティブ配列

プリミティブ型の配列には `value_type` を使います。

```ruby
class UserParams < StructuredParams::Params
  attribute :tags,   :array, value_type: :string
  attribute :scores, :array, value_type: :integer
end

# 使用例
params = {
  tags:   ["ruby", "rails", "programming"],
  scores: [85, 92, 78]
}

user_params = UserParams.new(params)
user_params.tags   # => ["ruby", "rails", "programming"]
user_params.scores # => [85, 92, 78]
```

### オブジェクトの配列

オブジェクトの配列には `value_class` を使います。

```ruby
class HobbyParams < StructuredParams::Params
  attribute :name,  :string
  attribute :level, :string
end

class UserParams < StructuredParams::Params
  attribute :name,    :string
  attribute :hobbies, :array, value_class: HobbyParams
end

# 使用例
params = {
  name: "Alice",
  hobbies: [
    { name: "Photography", level: "beginner" },
    { name: "Cooking",     level: "intermediate" }
  ]
}

user_params = UserParams.new(params)
user_params.hobbies              # => [HobbyParams, HobbyParams]
user_params.hobbies.first.name   # => "Photography"
```

キーがすべて整数の Hash も受け付けます。これは `fields_for` が送る形式（`user[hobbies][0][name]`）です。値は送られた順に配列になります。番号が飛んでいても無視され、`hobbies.0.name` などのエラーのパスには、変換後の配列での位置が使われます。

```ruby
UserParams.new(hobbies: { "0" => { name: "Photography" }, "5" => { name: "Cooking" } })
          .hobbies.map(&:name)   # => ["Photography", "Cooking"]
```
