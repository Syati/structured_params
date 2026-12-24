---
title: インストールとセットアップ
description: Rails アプリケーションに StructuredParams を導入する
---

Rails アプリケーションに StructuredParams を導入する手順です。

## インストール

Gemfile に gem を追加します。

```ruby
gem 'structured_params'
```

```bash
bundle install
```

直接インストールすることもできます。

```bash
gem install structured_params
```

## セットアップ

Rails の initializer でカスタム型を登録します。

```ruby
# config/initializers/structured_params.rb
StructuredParams.register_types
```

これで `:object` 型と `:array` 型が `ActiveModel::Type` に登録されます。

自動では登録せず、明示的に登録する仕様にしています。

- `:object` と `:array` は、アプリケーションコードで使いやすい名前です
- 一方で一般的な名前でもあるため、gem の読み込み時に自動で登録すると、ほかのコードと気付かないうちに衝突するおそれがあります
- initializer で登録すれば、使うことが明示され、必要なときは別の名前も選べます

この手順を省くと、`attribute :name, :object` や `attribute :name, :array` が StructuredParams の型として解決されません。

## 設定

同じ initializer で設定できます。

```ruby
# config/initializers/structured_params.rb
StructuredParams.register_types

StructuredParams.configure do |config|
  # human_attribute_name と full_messages に出る配列の番号の始まり
  #   0（初期値）— 0 から: "Hobbies 0 Name can't be blank"
  #   1          — 1 から: "Hobbies 1 Name can't be blank"
  config.array_index_base = 1
end
```

設定だけを行い、標準の名前を使いたくない場合は、先に `register_types_as(...)` を呼び、同じ initializer で設定してください。

| オプション | 初期値 | 説明 |
|--------|---------|-------------|
| `array_index_base` | `0` | エラーメッセージに出る配列要素の番号の始まり（`0` または `1`） |

> **注意:** `array_index_base` は `human_attribute_name` に効き、その結果 `full_messages` も変わります。
> エラーのキーをそのまま返す API（一般的な使い方）では、表示は変わりません。
> [`item_label`](https://structured-params.docs7.io/form-objects#labelling-array-elements)（英語）を定義した要素では、番号の代わりにラベルが表示されます。

## 型を別の名前で登録する

既存のコードとの名前の衝突を避けるには、別の名前で型を登録します。

```ruby
StructuredParams.register_types_as(
  object_name: :structured_object,
  array_name:  :structured_array
)

# パラメータクラスで使用
class UserParams < StructuredParams::Params
  attribute :address, :structured_object, value_class: AddressParams
  attribute :hobbies, :structured_array,  value_class: HobbyParams
end
```

アプリケーションやほかの gem が、すでに `ActiveModel::Type` で `:object` や `:array` を使っている場合は、別の名前にしてください。
