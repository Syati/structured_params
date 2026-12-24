---
title: StructuredParams
description: Rails の型付きパラメータオブジェクトとフォームオブジェクト
---

Rails の型付きパラメータオブジェクトとフォームオブジェクトを提供する gem です。ActiveModel をベースに、ネストしたオブジェクトや配列も扱えます。

対応範囲は Ruby `3.2` 以上、Rails / ActiveModel `7.2` 以上 `9.0` 未満です。

## クイックスタート

```ruby
# Gemfile
gem 'structured_params'

# config/initializers/structured_params.rb
StructuredParams.register_types
```

```ruby
class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :age, :integer

  validates :name, presence: true
end

# API コントローラーで使用
def create
  user_params = UserParams.new(params)

  if user_params.valid?
    User.create!(user_params.attributes)
  else
    render json: { errors: user_params.errors }, status: :unprocessable_entity
  end
end
```

## ガイド

- [インストールとセットアップ](/ja/installation): Rails アプリケーションへの導入
- [基本的な使い方](/ja/basic-usage): パラメータクラス、ネストオブジェクト、配列
- [バリデーション](/ja/validation): ネスト構造での ActiveModel バリデーション

次のページは英語です。

- [Strong Parameters](/strong-parameters): permit リストの自動生成
- [フォームオブジェクト](/form-objects): Rails ビューでの使い方
- [エラーハンドリング](/error-handling): フラット形式と構造化形式のエラー
- [シリアライゼーション](/serialization): Hash と JSON への変換

## OpenAPI

[`structured_params-openapi`](https://github.com/Syati/structured_params/blob/main/structured_params-openapi/README_ja.md) は、OpenAPI のリクエスト schema とパラメータクラスの差分を検出する別の gem です。
