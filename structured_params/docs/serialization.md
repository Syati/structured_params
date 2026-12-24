---
title: Serialization
description: Convert parameters to a Hash or JSON
---

StructuredParams provides multiple ways to serialize parameter objects to Hash or JSON. Nested objects are serialized recursively.

## Table of Contents

- [attributes Method](#attributes-method)
- [Symbol vs String Keys](#symbol-vs-string-keys)
- [Removing Empty Values](#removing-empty-values)
- [JSON Serialization](#json-serialization)
- [Integration with ActiveRecord](#integration-with-activerecord)
  - [Partial Updates (PATCH)](#partial-updates-patch)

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
      # Pass all attributes at once
      user = User.create!(user_params.attributes)
      
      # Or exclude specific attributes
      user = User.new
      user.assign_attributes(user_params.attributes.except('internal_field'))
      user.save!
      
      render json: user
    else
      render json: { errors: user_params.errors }, status: :unprocessable_entity
    end
  end
end
```

### Partial Updates (PATCH)

`attributes` includes every declared attribute, and one that was not sent is `nil`. Passing it to `update` therefore overwrites existing values with `nil`. Keep only the keys that were sent:

```ruby
def update
  user = User.find(params[:id])
  user_params = UserParams.new(params)

  if user_params.valid?
    user.update!(user_params.attributes.slice(*params.keys))
    render json: user
  else
    render json: { errors: user_params.errors }, status: :unprocessable_entity
  end
end
```

A key sent as `null` is kept, so clients can still clear a value. `slice` only looks at the top level: attributes missing from a nested object that was sent are still `nil`.
