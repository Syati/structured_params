---
title: StructuredParams
description: Typed parameter objects and form objects for Rails
---

Typed parameter objects and form objects for Rails. Built on ActiveModel, with support for nested objects and arrays.

Supports Ruby `>= 3.2` and Rails / ActiveModel `>= 7.2, < 9.0`.

## Quick Start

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

# Use in API controller
def create
  user_params = UserParams.new(params)

  if user_params.valid?
    User.create!(user_params.attributes)
  else
    render json: { errors: user_params.errors }, status: :unprocessable_entity
  end
end
```

## Guides

- [Installation and Setup](/installation): add the gem to a Rails application
- [Basic Usage](/basic-usage): parameter classes, nested objects, and arrays
- [Validation](/validation): ActiveModel validations with nested structures
- [Strong Parameters](/strong-parameters): automatic permit lists
- [Form Objects](/form-objects): form objects in Rails views
- [Error Handling](/error-handling): flat and structured error formats
- [Serialization](/serialization): converting parameters to a Hash or JSON

## OpenAPI

[`structured_params-openapi`](https://github.com/Syati/structured_params/tree/main/structured_params-openapi) is a separate gem that detects differences between OpenAPI request schemas and your parameter classes.
