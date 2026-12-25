---
title: フォームオブジェクト
description: パラメータクラスを Rails ビューのフォームオブジェクトとして使う
---

`StructuredParams::Params` は、Rails のフォームオブジェクトとして使えます。`form_with` / `form_for` に対応しているので、ビューでもそのまま使えます。

名前が `Form` で終わるクラスは、`ActionController::Parameters` を渡すと、ルートのキーの `require` と `permit` を自動で行います。

## フォームオブジェクトを定義する

```ruby
class UserRegistrationForm < StructuredParams::Params
  attribute :name, :string
  attribute :email, :string
  attribute :password, :string
  attribute :password_confirmation, :string
  attribute :terms_accepted, :boolean

  validates :name, presence: true, length: { minimum: 2 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, presence: true, length: { minimum: 8 }, confirmation: true
  validates :password_confirmation, presence: true
  validates :terms_accepted, acceptance: true
end
```

## コントローラーで使う

```ruby
class UsersController < ApplicationController
  def new
    @form = UserRegistrationForm.new({})
  end

  def create
    @form = UserRegistrationForm.new(params)
    
    if @form.valid?
      user = User.create!(@form.attributes.except('password_confirmation'))
      redirect_to user, notice: 'User was successfully created.'
    else
      render :new, status: :unprocessable_entity
    end
  end
end

# UserRegistrationForm.new(params) は内部で次のように解決する:
# params.require(:user_registration).permit(UserRegistrationForm.permit_attribute_names)
```

## ビューで使う

```erb
<%= form_with model: @form, url: users_path do |f| %>
  <% if @form.errors.any? %>
    <div class="error-messages">
      <h2><%= pluralize(@form.errors.count, "error") %> prohibited this registration:</h2>
      <ul>
        <% @form.errors.full_messages.each do |message| %>
          <li><%= message %></li>
        <% end %>
      </ul>
    </div>
  <% end %>

  <div class="field">
    <%= f.label :name %>
    <%= f.text_field :name %>
  </div>

  <div class="field">
    <%= f.label :email %>
    <%= f.email_field :email %>
  </div>

  <div class="field">
    <%= f.label :password %>
    <%= f.password_field :password %>
  </div>

  <div class="field">
    <%= f.label :password_confirmation %>
    <%= f.password_field :password_confirmation %>
  </div>

  <div class="field">
    <%= f.check_box :terms_accepted %>
    <%= f.label :terms_accepted, "I accept the terms and conditions" %>
  </div>

  <div class="actions">
    <%= f.submit "Sign up" %>
  </div>
<% end %>
```

## フォームオブジェクトの利点

### モデルとの分離

バリデーションのロジックを、永続化を担うモデルから分離できます。

```ruby
# モデルは永続化に専念する
class User < ApplicationRecord
  has_secure_password
end

# フォーム固有のバリデーションはフォームオブジェクトが担う
class UserRegistrationForm < StructuredParams::Params
  attribute :name, :string
  attribute :email, :string
  attribute :password, :string
  attribute :password_confirmation, :string
  
  validates :password, confirmation: true
  validates :password_confirmation, presence: true
end
```

### 複数モデルの組み合わせ

複数のモデルをまとめて扱うフォームを簡単に作れます。

```ruby
class ProfileAttributes < StructuredParams::Params
  attribute :bio, :string
  attribute :website, :string
  attribute :location, :string
  
  validates :website, format: { with: URI::DEFAULT_PARSER.make_regexp }, allow_blank: true
end

class UserProfileForm < StructuredParams::Params
  attribute :user_name, :string
  attribute :user_email, :string
  attribute :profile, :object, value_class: ProfileAttributes
  
  validates :user_name, presence: true
  validates :user_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  
  def save
    return false unless valid?
    
    ActiveRecord::Base.transaction do
      user = User.create!(name: user_name, email: user_email)
      Profile.create!(profile.attributes.merge(user: user))
    end
    
    true
  end
end
```

### ネストしたフォーム

ネストした属性を持つフォームを簡潔に定義できます。

```ruby
class AddressForm < StructuredParams::Params
  attribute :street, :string
  attribute :city, :string
  attribute :postal_code, :string
  attribute :country, :string
  
  validates :street, :city, :postal_code, :country, presence: true
end

class OrderForm < StructuredParams::Params
  attribute :product_name, :string
  attribute :quantity, :integer
  attribute :shipping_address, :object, value_class: AddressForm
  attribute :billing_address, :object, value_class: AddressForm
  
  validates :product_name, presence: true
  validates :quantity, numericality: { greater_than: 0 }
end
```

## クラス名の規則

`StructuredParams::Params` は、クラス名から次の接尾辞を自動で取り除きます。

- `Parameters`（複数形）
- `Parameter`（単数形）
- `Form`

```ruby
UserRegistrationForm.model_name.name       # => "UserRegistration"
UserRegistrationForm.model_name.param_key  # => "user_registration"
UserParameters.model_name.name             # => "User"
```

`Params` は取り除きません。i18n のキーと、`new(params)` が `require` を呼ぶかどうかも、クラス名で決まります。

| クラス | `param_key` と i18n のキー | `new(params)` が呼ぶ処理 |
| --- | --- | --- |
| `UserForm` | `user` | `params.require(:user).permit(...)` |
| `UserParameters`、`UserParameter` | `user` | `params.permit(...)` |
| `UserParams` | `user_params` | `params.permit(...)` |

### モジュール内のクラス

モジュールの中で定義した場合、名前空間は残ります。

```ruby
module Admin
  class UserForm < StructuredParams::Params
    attribute :name, :string
  end
end

Admin::UserForm.model_name.name       # => "Admin::User"
Admin::UserForm.model_name.param_key  # => "admin_user"
Admin::UserForm.model_name.route_key  # => "admin_users"
```

## i18n 対応

フォームオブジェクトは、Rails の i18n に対応しています。

### 翻訳ファイルを用意する

```yaml
# config/locales/ja.yml
ja:
  activemodel:
    models:
      user_registration: "ユーザー登録"
    attributes:
      user_registration:
        name: "名前"
        email: "メールアドレス"
        password: "パスワード"
        password_confirmation: "パスワード(確認)"
        terms_accepted: "利用規約への同意"
    errors:
      models:
        user_registration:
          attributes:
            password_confirmation:
              confirmation: "パスワードが一致しません"
```

ビューでは、`model_name.human` で翻訳したモデル名を表示できます。

```erb
<%= form_with model: @form, url: users_path do |f| %>
  <h1><%= @form.model_name.human %></h1>
  
  <%= f.label :name %>
  <%= f.text_field :name %>
  
  <%= f.label :email %>
  <%= f.email_field :email %>
<% end %>
```

### ネストした属性のラベルを変更する

ドット記法のネストした属性（`hobbies.0.name`、`address.postal_code` など）のラベルは、次のキーで変更できます。

- `activemodel.errors.nested_attribute.array`: 配列の要素が持つ属性のラベル。例: `hobbies.0.name`（`%{parent}`、`%{index}`、`%{child}` を使用）
- `activemodel.errors.nested_attribute.array_item`: 配列の要素自体のラベル。例: `hobbies.0`（`%{parent}`、`%{index}` を使用）
- `activemodel.errors.nested_attribute.object`: ネストしたオブジェクトのラベル（`%{parent}`、`%{child}` を使用）

```yaml
# config/locales/ja.yml
ja:
  activemodel:
    attributes:
      user:
        hobbies: "趣味"
        address: "住所"
      hobby:
        name: "名前"
      address:
        postal_code: "郵便番号"
    errors:
      nested_attribute:
        array:  "%{parent} %{index} 番目の%{child}"
        array_item: "%{parent} %{index} 番目"
        object: "%{parent}の%{child}"
```

例:

- `UserParameter.human_attribute_name(:'hobbies.0.name')      # => "趣味 0 番目の名前"`
- `UserParameter.human_attribute_name(:'address.postal_code')  # => "住所の郵便番号"`

クラスで `i18n_scope` を上書きすると、書式は先にそのスコープで探し、なければ `activemodel` で探します。使うのは `human_attribute_name` を呼んだクラス（または検証したクラス）のスコープで、ネストしたクラスのスコープは書式に影響しません。

### 配列の要素にラベルを付ける

配列の要素は、デフォルトでは番号で示されます。要素のクラスに `item_label` を定義すると、商品コードなど、より見つけやすいものを代わりに表示できます。

```ruby
class OrderItemParams < StructuredParams::Params
  attribute :code, :string
  attribute :quantity, :integer

  validates :quantity, numericality: { greater_than: 0 }

  def item_label = code
end

class OrderParams < StructuredParams::Params
  attribute :items, :array, value_class: OrderItemParams
end

order = OrderParams.new(items: [{ code: "ABC-123", quantity: 0 }])
order.valid?
order.errors.full_messages  # => ["Items ABC-123 Quantity must be greater than 0"]
order.errors.attribute_names # => [:"items.0.quantity"]
```

ラベルが `nil` か空の場合は番号に戻ります。エラーのキーは変わりません。`item_label` という名前の属性も、ラベルとして使われます。

- `item_label` は検証に失敗した要素で呼ばれるので、属性が `nil` の場合を考慮してください（例: `code&.upcase`）。
- ラベルは `full_messages` を呼んだときに読まれます。検証後に配列を並べ替えた場合は、先に `valid?` を呼び直してください。

ラベルがあるときの書式は、次の i18n キーで設定します。`i18n_scope` の扱いは上の書式と同じです。`%{index}` も使えます。設定がなければ、各部分を空白でつなぎます。ラベル付きの要素には `array` と `array_item` が使われないので、これらを変更している場合は次のキーも定義してください。

- `activemodel.errors.nested_attribute.array_labeled`: 例: `items.0.quantity`（`%{parent}`、`%{label}`、`%{child}` を使用）
- `activemodel.errors.nested_attribute.array_item_labeled`: 例: `items.0`（`%{parent}`、`%{label}` を使用）

```yaml
ja:
  activemodel:
    errors:
      nested_attribute:
        array_labeled: "%{parent}「%{label}」の%{child}"
        array_item_labeled: "%{parent}「%{label}」"
```

`human_attribute_name` はクラスメソッドなので、インスタンスを渡したときだけラベルを使います: `OrderParams.human_attribute_name(:'items.0.quantity', base: order)`

## API で使う

フォームオブジェクトは、API リクエストの検証にも使えます。

```ruby
class Api::V1::UsersController < Api::V1::BaseController
  def create
    @form = UserRegistrationForm.new(params)
    
    if @form.valid?
      user = User.create!(@form.attributes)
      render json: user, status: :created
    else
      render json: { errors: @form.errors }, status: :unprocessable_entity
    end
  end
end
```

## Strong Parameters との連携

フォームオブジェクトは、Strong Parameters と自動で連携します。

```ruby
class UsersController < ApplicationController
  def create
    # Form クラスは内部で require と permit を自動で呼ぶ
    @form = UserRegistrationForm.new(params)
    
    if @form.valid?
      user = User.create!(@form.attributes)
      redirect_to user
    else
      render :new
    end
  end
end

# 手動で制御する場合
class UsersController < ApplicationController
  def create
    permitted_params = params.require(:user_registration).permit(
      UserRegistrationForm.permit_attribute_names
    )
    
    @form = UserRegistrationForm.new(permitted_params)
    
    if @form.valid?
      user = User.create!(@form.attributes)
      redirect_to user
    else
      render :new
    end
  end
end
```

## テスト

フォームオブジェクトは、通常の RSpec で簡単にテストできます。

```ruby
RSpec.describe UserRegistrationForm do
  describe 'validations' do
    it 'is valid with valid attributes' do
      form = UserRegistrationForm.new(
        name: 'John Doe',
        email: 'john@example.com',
        password: 'password123',
        password_confirmation: 'password123',
        terms_accepted: true
      )
      
      expect(form).to be_valid
    end
    
    it 'is invalid without a name' do
      form = UserRegistrationForm.new(name: '')
      expect(form).not_to be_valid
      expect(form.errors[:name]).to be_present
    end
    
    it 'is invalid with a short password' do
      form = UserRegistrationForm.new(password: 'short')
      expect(form).not_to be_valid
      expect(form.errors[:password]).to be_present
    end
  end
end
```

## ベストプラクティス

### ActionController::Parameters への対応

`Form` で終わるクラスは、`ActionController::Parameters` を渡すと `require(model_name.param_key).permit(...)` を自動で呼びます。

テストや `new` アクションなどで渡す通常の Hash は、そのまま使われます。

```ruby
# new アクションで使える
@form = UserRegistrationForm.new({})

# テストで使える
form = UserRegistrationForm.new(name: "Alice", email: "alice@example.com")
```

> **Note:** ネストしたキーを自動で取り出すのは、名前が `Form` で終わるクラスだけです。API 用のパラメータクラスでは、これまでどおり `UserParams.new(params)` を使えます。

### save メソッドを実装する

フォームオブジェクトに `save` メソッドを追加すると、コントローラーが簡潔になります。

```ruby
class UserRegistrationForm < StructuredParams::Params
  attribute :name, :string
  attribute :email, :string
  attribute :password, :string
  
  validates :name, :email, :password, presence: true
  
  def save
    return false unless valid?
    
    User.create!(attributes.except('password_confirmation'))
  end
end

# コントローラー
def create
  @form = UserRegistrationForm.new(params)
  
  if @form.save
    redirect_to root_path, notice: 'Successfully registered!'
  else
    render :new
  end
end
```

### トランザクションを使う

複数のモデルを作成するときは、トランザクションを使います。

```ruby
def save
  return false unless valid?
  
  ActiveRecord::Base.transaction do
    user = User.create!(name: name, email: email)
    Profile.create!(bio: bio, user: user)
  end
  
  true
rescue ActiveRecord::RecordInvalid
  false
end
```

### 条件付きバリデーション

状態に応じてバリデーションを適用します。

```ruby
class UserUpdateForm < StructuredParams::Params
  attribute :name, :string
  attribute :email, :string
  attribute :password, :string
  attribute :current_password, :string
  
  validates :name, :email, presence: true
  validates :current_password, presence: true, if: :password_change?
  validates :password, length: { minimum: 8 }, if: :password_change?
  
  private
  
  def password_change?
    password.present?
  end
end
```

## 関連ドキュメント

- [基本的な使い方](https://structured-params.docs7.io/ja/basic-usage)
- [バリデーション](https://structured-params.docs7.io/ja/validation)
- [エラーハンドリング](https://structured-params.docs7.io/ja/error-handling)
- [Strong Parameters](https://structured-params.docs7.io/ja/strong-parameters)
