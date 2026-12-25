---
title: Serialization
description: Convert parameters to a Hash or JSON
---

StructuredParams provides multiple ways to serialize parameter objects to Hash or JSON. Nested objects are serialized recursively.

## attributes Method

`attributes` returns all attributes as a nested Hash.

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

## Symbol vs String Keys

`attributes` returns string keys by default. Pass `symbolize: true` to get symbol keys instead.

```ruby
user_params.attributes                    # => string keys (default)
user_params.attributes(symbolize: true)   # => symbol keys
```

## Removing Empty Values

Pass `compact_mode` to drop empty values, including those inside nested objects and arrays of objects. Elements of primitive arrays (`value_type:`) are kept as they are: `[nil, "", "ruby"]` does not change.

| `compact_mode` | Removes |
|---|---|
| `:none` (default) | nothing |
| `:nil_only` | `nil` |
| `:all_blank` | everything that is `blank?`: `nil`, `""`, `[]`, `{}` and also `false` |

```ruby
params = UserParams.new(name: "", active: false, age: nil)

params.attributes                             # => { "name" => "", "active" => false, "age" => nil }
params.attributes(compact_mode: :nil_only)    # => { "name" => "", "active" => false }
params.attributes(compact_mode: :all_blank)   # => {}
```

> **Note:** `:all_blank` removes `false`. Use `:nil_only` when a class has boolean attributes.

## JSON Serialization

StructuredParams integrates with Rails' JSON serialization:

```ruby
user_params.to_json   # => JSON string
user_params.as_json   # => Hash ready for JSON serialization
user_params.as_json(only: [:name])   # => { "name" => "John Doe" }
```

## Integration with ActiveRecord

Pass `attributes` directly to ActiveRecord models:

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

To leave out specific attributes, use `except`:

```ruby
user = User.create!(user_params.attributes.except('internal_field'))
```

### Saving Associations

A nested object can be passed as is when the column stores JSON. When it is an association, Rails raises `ActiveRecord::AssociationTypeMismatch`, so use `accepts_nested_attributes_for` and rename the keys:

```ruby
class User < ApplicationRecord
  has_one :address
  has_many :hobbies
  accepts_nested_attributes_for :address, :hobbies
end

attributes = user_params.attributes(compact_mode: :nil_only)
User.create!(attributes.transform_keys("address" => "address_attributes", "hobbies" => "hobbies_attributes"))
```

`compact_mode: :nil_only` leaves out associations that were not sent; Rails raises an error when they are `nil`.

### Partial Updates (PATCH)

A PATCH request to a JSON API may send only the fields to change. `attributes` includes every declared attribute, and one that was not sent is `nil`, or its `default:` if it has one. Passing it to `update` therefore overwrites existing values. Keep only the keys that were sent:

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

`valid?` also checks the attributes that were not sent, so `validates :name, presence: true` rejects a request that only changes `age`. If the class has such validations, define a separate class for updates without them.

Use the permitted keys, not `params.keys`. Strong Parameters drops values of the wrong type such as `address: "x"` without an error, so `params.keys` would still contain `address` and overwrite it with `nil`. Array elements of the wrong type are dropped too: `hobbies: ["x"]` becomes `[]`.

A plain attribute sent as `null` is kept, so clients can still clear it. A nested object or an array sent as `null` is dropped like a value of the wrong type. `slice` only looks at the top level: attributes missing from a nested object that was sent are still `nil`.

If clients never need to clear a value with `null`, you can use `compact_mode: :nil_only` instead. It also drops `nil` inside nested objects:

```ruby
user.update!(user_params.attributes(compact_mode: :nil_only))
```

Keys sent as `null` are then ignored. An attribute with a `default:` is kept even when it was not sent, and overwrites the existing value; add the same `slice` if the class has one. Do not use `:all_blank` for partial updates: it also discards changes to `false` or `""`.
