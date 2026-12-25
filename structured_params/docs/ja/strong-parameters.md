---
title: Strong Parameters との連携
description: permit リストを自動で生成する
---

StructuredParams には、Strong Parameters と連携する方法が用途別に 3 つあります。

## API リクエスト

API のエンドポイントでは、`params` をそのまま渡します。定義済みの属性だけが自動で取り出されます。

```ruby
class Api::V1::UsersController < ApplicationController
  def create
    user_params = UserParams.new(params)
    
    if user_params.valid?
      user = User.create!(user_params.attributes)
      render json: user, status: :created
    else
      render json: { errors: user_params.errors.to_hash }, status: :unprocessable_entity
    end
  end
end

# リクエストボディの例:
# { "name": "John", "email": "john@example.com", "age": 30 }
```

> **Note:** `StructuredParams::Params` は、permit していない `ActionController::Parameters` から定義済みの属性だけを取り出します。`permit` を明示的に呼ばなくても、Strong Parameters と同じ保護が得られます。

明示的に書きたい場合は、`permit` に `require: false` を渡します。

```ruby
user_params = UserParams.new(UserParams.permit(params, require: false))
```

`permit` を明示的に呼ぶと、オブジェクトや配列の属性から Strong Parameters が取り除く型の違う値（`address: "x"` など）は、エラーになりません。`UserParams.new(params)` なら [`:invalid` エラーになります](https://structured-params.docs7.io/ja/validation#型の違う値)。

## フォームオブジェクト

Web フォームでは、`params` をそのままフォームオブジェクトに渡します。`Form` で終わるクラスは、`params[:user_registration]` のようなネストしたキーを自動で解決します。

```ruby
class UsersController < ApplicationController
  def create
    @form = UserRegistrationForm.new(params)
    
    if @form.valid?
      user = User.create!(@form.attributes)
      redirect_to user, notice: 'User was successfully created.'
    else
      render :new, status: :unprocessable_entity
    end
  end
end

# フォーム送信の例:
# params = { user_registration: { name: "John", email: "john@example.com" } }
```

## 手動で制御する

細かく制御したい場合は、`permit_attribute_names` を直接使います。

```ruby
class UsersController < ApplicationController
  def create
    permitted_params = params.require(:user).permit(*UserParams.permit_attribute_names)
    user_params = UserParams.new(permitted_params)
    
    if user_params.valid?
      User.create!(user_params.attributes)
    else
      render json: { errors: user_params.errors }
    end
  end
end

# UserParams.permit_attribute_names の戻り値:
# [:name, :age, :email, { address: [:street, :city, :postal_code] }, { hobbies: [:name, :level] }]
```

> **Note:** `permit_attribute_names` を使っている既存のコードは、変更なしでそのまま動きます。

## permit リストの自動生成

`permit_attribute_names` は、ネストしたオブジェクトや配列に合った構造を自動で生成します。

```ruby
class UserParams < StructuredParams::Params
  attribute :name,    :string
  attribute :age,     :integer
  attribute :address, :object, value_class: AddressParams
  attribute :hobbies, :array,  value_class: HobbyParams
  attribute :tags,    :array,  value_type: :string
end

UserParams.permit_attribute_names
# => [:name, :age, { address: [:street, :city, :postal_code] }, { hobbies: [:name, :level] }, { tags: [] }]
```

`confirmation` と `acceptance` のバリデーションが読む入力値は、属性として宣言していなくても permit されます。これらは検証にだけ使われ、`attributes` には含まれません。

```ruby
class SignupForm < StructuredParams::Params
  attribute :password, :string

  validates :password, confirmation: true
  validates :terms, acceptance: true
end

SignupForm.permit_attribute_names
# => [:password, :password_confirmation, :terms]
```

直接、またはほかのクラスを通して自分自身を含むクラスは、permit リストが有限になりません。そのため `permit_attribute_names`、`permit`、`new(params)` は `ArgumentError` になります。通常の Hash を渡す `new` は使えますが、絞り込みは行わず、未知のキーがあると `ActiveModel::UnknownAttributeError` になります。

## コントローラーの書き方

### API コントローラー

```ruby
class Api::V1::UsersController < ApplicationController
  def create
    user_params = UserParams.new(params)
    
    if user_params.valid?
      user = User.create!(user_params.attributes)
      render json: user, status: :created
    else
      render json: { errors: user_params.errors.to_hash }, status: :unprocessable_entity
    end
  end

  def update
    user = User.find(params[:id])
    user_params = UserParams.new(params)
    
    if user_params.invalid?
      render json: { errors: user_params.errors.to_hash }, status: :unprocessable_entity
    # 送られた属性だけを更新する（送られなかった属性は nil か default の値になる）
    elsif user.update(user_params.attributes.slice(*UserParams.permit(params, require: false).keys))
      render json: user
    else
      render json: { errors: user.errors.to_hash }, status: :unprocessable_entity
    end
  end
end
```

クラスに `presence` のバリデーションがある場合は、[PATCH での部分更新](https://structured-params.docs7.io/ja/serialization#patch-での部分更新)を参照してください。

### フォームオブジェクトのコントローラー

```ruby
class UsersController < ApplicationController
  def create
    @form = UserRegistrationForm.new(params)
    
    if @form.valid?
      user = User.create!(@form.attributes)
      redirect_to user, notice: 'User was successfully created.'
    else
      render :new, status: :unprocessable_entity
    end
  end
end
```

## `permit` が使うキーの決まり方

`permit` は、`require` するキーを `model_name.param_key` から決めます。

```ruby
UserParameters.permit(params)
# 内部での呼び出し: params.require(:user).permit(...)

UserParams.permit(params)
# 内部での呼び出し: params.require(:user_params).permit(...)
# （接尾辞 "Params" は取り除かれない。API では UserParams.new(params) を使う）

UserRegistrationForm.permit(params)
# 内部での呼び出し: params.require(:user_registration).permit(...)

Admin::UserForm.permit(params)
# 内部での呼び出し: params.require(:admin_user).permit(...)
```

`model_name` の詳細は、[フォームオブジェクト](https://structured-params.docs7.io/ja/form-objects)を参照してください。

## 方法の選び方

### `UserParams.new(params)`: API ではこれを推奨

- ✅ **シンプル**: 定型コードが不要
- ✅ **自動フィルタリング**: 未定義の属性は除外される
- ✅ **同じ保護**: Strong Parameters と同等の安全性

```ruby
user_params = UserParams.new(params)
```

### `UserRegistrationForm.new(params)`: フォームオブジェクトではこれを推奨

- ✅ **統一された書き方**: API 用のパラメータクラスと同じ方法で生成できる
- ✅ **ネストしたキーの解決**: `params[:user_registration]` などから自動で取り出す
- ✅ **フォームヘルパーに対応**: `form_with` / `form_for` で自然に使える

```ruby
# フォームオブジェクト（推奨）
@form = UserRegistrationForm.new(params)

# API で明示的に permit する場合（任意）
user_params = UserParams.new(UserParams.permit(params, require: false))
```

### `permit_attribute_names`: 手動で制御する

- ✅ **独自の permit**: 定義済みの属性以外のフィールドも追加できる
- ✅ **後方互換**: 既存のコードにそのまま使える
- ✅ **細かい制御**: 複雑な Strong Parameters のコードと組み合わせられる

```ruby
permitted = params.require(:user).permit(*UserParams.permit_attribute_names, :custom_field)
user_params = UserParams.new(permitted)
permitted[:custom_field]   # user_params には入らない（宣言した属性だけが残る）
```
