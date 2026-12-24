---
title: Basic Usage
description: Define parameter classes, nested objects, and arrays
---

Define a parameter class by inheriting from `StructuredParams::Params`. Declare typed attributes with `attribute` and use standard ActiveModel validations.

The controller examples on this page are for JSON APIs, where parameters are sent at the top level (`{ "name": "Alice" }`). For HTML forms, where they are nested under a key such as `user`, see [Using as Form Objects](https://structured-params.docs7.io/form-objects). Defining attributes works the same way in both.

## Basic Parameter Class

```ruby
class UserParams < StructuredParams::Params
  attribute :name, :string
  attribute :age, :integer
  attribute :email, :string
  
  validates :name, presence: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }
end

# Use in API controller
def create
  user_params = UserParams.new(params)
  if user_params.valid?
    User.create!(user_params.attributes)
  else
    render json: { errors: user_params.errors }
  end
end
```

## Default Values

Use `default:` to set the value of an attribute that was not sent. Pass a lambda for a value computed on each call.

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

The default is not used when the key is sent as `null`. For PATCH requests, see [Partial Updates (PATCH)](https://structured-params.docs7.io/serialization#partial-updates-patch): defaults can overwrite existing values.

## Nested Objects

Use `attribute :name, :object, value_class: SomeParams` to define a nested object.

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

# Usage
params = {
  name: "John Doe",
  address: {
    street: "123 Main St",
    city: "New York",
    postal_code: "10001"
  }
}

user_params = UserParams.new(params)
user_params.address        # => AddressParams instance
user_params.address.city   # => "New York"
```

## Arrays

Use `attribute :name, :array, ...` to define an array attribute. Specify `value_type` for scalar elements or `value_class` for object elements.

### Array of Primitive Types

Use `value_type` for arrays of scalar values.

```ruby
class UserParams < StructuredParams::Params
  attribute :tags,   :array, value_type: :string
  attribute :scores, :array, value_type: :integer
end

# Usage
params = {
  tags:   ["ruby", "rails", "programming"],
  scores: [85, 92, 78]
}

user_params = UserParams.new(params)
user_params.tags   # => ["ruby", "rails", "programming"]
user_params.scores # => [85, 92, 78]
```

### Array of Nested Objects

Use `value_class` for arrays of objects.

```ruby
class HobbyParams < StructuredParams::Params
  attribute :name,  :string
  attribute :level, :string
end

class UserParams < StructuredParams::Params
  attribute :name,    :string
  attribute :hobbies, :array, value_class: HobbyParams
end

# Usage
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

A Hash whose keys are all integers, the format `fields_for` submits (`user[hobbies][0][name]`), is also accepted. Its values become the array in the order they were sent, so gaps in the numbering are ignored and error paths such as `hobbies.0.name` use the position in the resulting array.

```ruby
UserParams.new(hobbies: { "0" => { name: "Photography" }, "5" => { name: "Cooking" } })
          .hobbies.map(&:name)   # => ["Photography", "Cooking"]
```
