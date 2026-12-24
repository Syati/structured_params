---
title: シリアライゼーション
description: パラメータを Hash や JSON に変換する
---

StructuredParams には、パラメータオブジェクトを Hash や JSON に変換する方法がいくつかあります。ネストしたオブジェクトも再帰的に変換されます。

## attributes メソッド

`attributes` は、すべての属性をネストした Hash で返します。

```ruby
user_params = UserParams.new({
  name: "John Doe",
  address: { street: "123 Main St", city: "New York" },
  hobbies: [
    { name: "Photography", level: "beginner" },
    { name: "Cooking",     level: "intermediate" }
  ]
})

user_params.attributes
# => {
#   "name"    => "John Doe",
#   "address" => { "street" => "123 Main St", "city" => "New York" },
#   "hobbies" => [
#     { "name" => "Photography", "level" => "beginner" },
#     { "name" => "Cooking",     "level" => "intermediate" }
#   ]
# }
```

## シンボルキーと文字列キー

`attributes` は、デフォルトで文字列キーを返します。シンボルキーにするには `symbolize: true` を渡します。

```ruby
user_params.attributes                    # => 文字列キー（デフォルト）
user_params.attributes(symbolize: true)   # => シンボルキー
```

## 空の値を取り除く

`compact_mode` を渡すと、空の値を取り除きます。ネストしたオブジェクトや、オブジェクトの配列の中も対象です。プリミティブ配列（`value_type:`）の要素はそのまま残るので、`[nil, "", "ruby"]` は変わりません。

| `compact_mode` | 取り除く値 |
|---|---|
| `:none`（デフォルト） | なし |
| `:nil_only` | `nil` |
| `:all_blank` | `blank?` が真になるすべての値: `nil`、`""`、`[]`、`{}`、さらに `false` |

```ruby
params = UserParams.new(name: "", active: false, age: nil)

params.attributes                             # => { "name" => "", "active" => false, "age" => nil }
params.attributes(compact_mode: :nil_only)    # => { "name" => "", "active" => false }
params.attributes(compact_mode: :all_blank)   # => {}
```

> **Note:** `:all_blank` は `false` も取り除きます。boolean の属性があるクラスでは `:nil_only` を使ってください。

## JSON への変換

StructuredParams は、Rails の JSON シリアライゼーションに対応しています。

```ruby
user_params.to_json   # => JSON 文字列
user_params.as_json   # => JSON に変換できる Hash
user_params.as_json(only: [:name])   # => { "name" => "John Doe" }
```

## ActiveRecord との連携

`attributes` は、ActiveRecord のモデルにそのまま渡せます。

```ruby
class UsersController < ApplicationController
  def create
    user_params = UserParams.new(params)
    
    if user_params.valid?
      user = User.create!(user_params.attributes)
      render json: user
    else
      render json: { errors: user_params.errors }, status: :unprocessable_entity
    end
  end
end
```

特定の属性を除くには `except` を使います。

```ruby
user = User.create!(user_params.attributes.except('internal_field'))
```

### 関連を保存する

ネストオブジェクトは、JSON を保存するカラムにはそのまま渡せます。関連の場合は `ActiveRecord::AssociationTypeMismatch` が発生するので、`accepts_nested_attributes_for` を使い、キーの名前を変えてください。

```ruby
class User < ApplicationRecord
  has_one :address
  has_many :hobbies
  accepts_nested_attributes_for :address, :hobbies
end

attributes = user_params.attributes(compact_mode: :nil_only)
User.create!(attributes.transform_keys("address" => "address_attributes", "hobbies" => "hobbies_attributes"))
```

`compact_mode: :nil_only` は、送られなかった関連を除くために付けています。`nil` のまま渡すと、Rails がエラーにします。

### PATCH での部分更新

JSON API の PATCH では、変更する項目だけが送られることがあります。一方、`attributes` には宣言したすべての属性が含まれ、送られなかった属性は `nil`（`default:` があればその値）になります。そのまま `update` に渡すと、既存の値が上書きされます。送られたキーだけを残してください。

```ruby
def update
  user = User.find(params[:id])
  user_params = UserParams.new(params)

  if user_params.valid?
    permitted_keys = UserParams.permit(params, require: false).keys
    user.update!(user_params.attributes.slice(*permitted_keys))
    render json: user
  else
    render json: { errors: user_params.errors }, status: :unprocessable_entity
  end
end
```

`valid?` は送られなかった属性も検証します。そのため `validates :name, presence: true` があると、`age` だけを変えるリクエストは拒否されます。このようなバリデーションがあるクラスでは、それを含まない更新用のクラスを別に定義してください。

`params.keys` ではなく、permit されたキーを使ってください。`address: "x"` のような型の違う値は、Strong Parameters がエラーなしで取り除きます。`params.keys` には `address` が残るので、既存の値が `nil` で上書きされます。型の違う配列の要素も取り除かれ、`hobbies: ["x"]` は `[]` になります。

通常の属性は、`null` で送られてもキーが残るので、クライアントは値を消せます。ネストしたオブジェクトや配列を `null` で送った場合は、型の違う値と同じように取り除かれます。`slice` が見るのはトップレベルだけです。送られたネストオブジェクトの中で欠けている属性は、`nil` のままです。

クライアントが `null` で値を消す必要がなければ、代わりに `compact_mode: :nil_only` も使えます。ネストオブジェクトの中の `nil` も取り除きます。

```ruby
user.update!(user_params.attributes(compact_mode: :nil_only))
```

この場合、`null` で送られたキーは無視されます。`default:` のある属性は、送られなくても残って既存の値を上書きします。そのような属性があるクラスでは 上と同じ `slice` も付けてください。`:all_blank` は `false` や `""` への変更も捨てるので、部分更新には使わないでください。
