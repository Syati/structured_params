---
title: エラーハンドリング
description: フラット形式または構造化形式でエラーを返す
---

StructuredParams は、独自の `Errors` クラスでネスト構造のエラーを扱います。フラット形式と構造化形式の両方に対応しています。

## 基本のエラー取得

```ruby
user_params = UserParams.new(invalid_params)
user_params.valid? # => false

# 標準のエラー取得（ドット記法のフラットな構造）
user_params.errors.to_hash
# => { :name => ["can't be blank"], :'address.postal_code' => ["can't be blank"] }

# 完全なエラーメッセージ
user_params.errors.full_messages
# => ["Name can't be blank", "Address Postal code can't be blank"]
```

## 構造化形式のエラー

フロントエンドで扱いやすいように、エラーをネストした構造で取得できます。

```ruby
# 構造化形式でエラーを取得する（シンボルキー）
user_params.errors.to_hash(false, structured: true)
# => {
#      :name => ["can't be blank"],
#      :address => { :postal_code => ["can't be blank"] },
#      :hobbies => { :'0' => { :name => ["can't be blank"] } }
#    }

# 完全なエラーメッセージを使う場合
user_params.errors.to_hash(true, structured: true)
# => {
#      :name => ["Name can't be blank"],
#      :address => { :postal_code => ["Address Postal code can't be blank"] }
#    }
```

属性自体のエラーとネストしたエラーの両方がある場合、属性自体のエラーは `:base` に入ります。ネストしたオブジェクトが自身の `:base` に追加したエラーも、同じ場所に入ります。属性自体のエラーだけなら、配列のままです。

```ruby
user_params.errors.to_hash
# => { :hobbies => ["is too short"], :'hobbies.0.name' => ["can't be blank"] }
user_params.errors.to_hash(false, structured: true)
# => { :hobbies => { :base => ["is too short"], :'0' => { :name => ["can't be blank"] } } }
```

## エラーのキーを変換する

Ruby の標準メソッドでエラーのキーを変換すれば、必要な形式で出力できます。

```ruby
# JSON Pointer 形式
user_params.errors.to_hash.transform_keys { |key| "/#{key.to_s.gsub('.', '/')}" }
# => { "/name" => ["can't be blank"], "/address/postal_code" => ["can't be blank"] }

# 大文字
user_params.errors.to_hash.transform_keys(&:upcase)
# => { :NAME => ["can't be blank"], :'ADDRESS.POSTAL_CODE' => ["can't be blank"] }

# 独自の接頭辞
user_params.errors.to_hash.transform_keys { |key| "field_#{key}" }
# => { "field_name" => ["can't be blank"], "field_address.postal_code" => ["can't be blank"] }
```

## API レスポンスの例

### 構造化形式のエラーレスポンス

構造化形式のエラーの Hash を、そのままレスポンスに含める簡単な例です。

```ruby
class UsersController < ApplicationController
  def create
    user_params = UserParams.new(params)
    
    if user_params.valid?
      User.create!(user_params.attributes)
      render json: { success: true }
    else
      render json: {
        errors: user_params.errors.to_hash(false, structured: true),
        success: false
      }, status: :unprocessable_entity
    end
  end
end
```

### JSON:API のポインター形式

[JSON:API](https://jsonapi.org/) 形式のエラーを生成します。フィールドのパスは、`source.pointer` に JSON Pointer で示します。JSON:API では値が `data.attributes` に入るので、その部分を `UserParams` に渡します。

```ruby
def create
  user_params = UserParams.new(params.require(:data).fetch(:attributes, {}))
  
  if user_params.valid?
    # ... 成功時の処理
  else
    json_api_errors = user_params.errors.to_hash.flat_map do |field, messages|
      messages.map do |message|
        {
          source: { pointer: "/data/attributes/#{field.to_s.gsub('.', '/')}" },
          detail: message
        }
      end
    end
    
    render json: { errors: json_api_errors }, status: :unprocessable_entity
  end
end
```

> **Note:** JSON:API は、`source.pointer` がリクエストに存在する値を指すことを求めています。送られなかった属性については、この例は存在しない値を指すため、クライアントに無視されます。仕様に厳密に従う場合は、そのエラーの `source` を省いてください。
