---
title: Strong Parameters Integration
description: Generate permit lists automatically
---

StructuredParams provides three ways to integrate with Strong Parameters depending on your use case.

## API Requests

For API endpoints, pass `params` directly. Only defined attributes are extracted automatically.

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

# Example request body:
# { "name": "John", "email": "john@example.com", "age": 30 }
```

> **Note:** `StructuredParams::Params` automatically extracts only defined attributes from unpermitted `ActionController::Parameters`, providing the same protection as Strong Parameters without explicit `permit` calls.

If you prefer to be explicit, use `permit` with `require: false`:

```ruby
user_params = UserParams.new(UserParams.permit(params, require: false))
```

With an explicit `permit`, values of the wrong type that Strong Parameters drops for objects and arrays, such as `address: "x"`, are not reported, while `UserParams.new(params)` [reports them as `:invalid`](https://structured-params.docs7.io/validation#values-of-the-wrong-type).

## Form Objects

For web forms, pass `params` directly to the form object. `Form` classes automatically resolve nested parameter keys such as `params[:user_registration]`.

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

# Example form submission:
# params = { user_registration: { name: "John", email: "john@example.com" } }
```

## Manual Control

For fine-grained control, use `permit_attribute_names` directly.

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

# UserParams.permit_attribute_names returns:
# [:name, :age, :email, { address: [:street, :city, :postal_code] }, { hobbies: [:name, :level] }]
```

> **Note:** Existing code using `permit_attribute_names` continues to work without any changes — full backward compatibility is maintained.

## Automatic Permit List Generation

`permit_attribute_names` automatically generates the correct structure for nested objects and arrays.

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

The inputs read by `confirmation` and `acceptance` validators are also permitted, even when they are not declared as attributes. They are used for validation only and do not appear in `attributes`.

```ruby
class SignupForm < StructuredParams::Params
  attribute :password, :string

  validates :password, confirmation: true
  validates :terms, acceptance: true
end

SignupForm.permit_attribute_names
# => [:password, :password_confirmation, :terms]
```

A class that contains itself, directly or through other classes, has no finite permit list. `permit_attribute_names`, `permit` and `new(params)` raise `ArgumentError` for it. `new` with a plain Hash works, but it does not filter: unknown keys raise `ActiveModel::UnknownAttributeError`.

## Controller Patterns

### API Controller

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
    # Only update what was sent; attributes that were not sent are nil or their default
    elsif user.update(user_params.attributes.slice(*UserParams.permit(params, require: false).keys))
      render json: user
    else
      render json: { errors: user.errors.to_hash }, status: :unprocessable_entity
    end
  end
end
```

If the class has `presence` validations, see [Partial Updates (PATCH)](https://structured-params.docs7.io/serialization#partial-updates-patch).

### Form Object Controller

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

## How `permit` Determines the Parameter Key

`permit` uses `model_name.param_key` to determine which key to `require`:

```ruby
UserParameters.permit(params)
# Internally calls: params.require(:user).permit(...)

UserParams.permit(params)
# Internally calls: params.require(:user_params).permit(...)
# (the "Params" suffix is not removed; for APIs, use UserParams.new(params) instead)

UserRegistrationForm.permit(params)
# Internally calls: params.require(:user_registration).permit(...)

Admin::UserForm.permit(params)
# Internally calls: params.require(:admin_user).permit(...)
```

See [Form Objects](https://structured-params.docs7.io/form-objects) for details on `model_name` customization.

## Choosing the Right Approach

### `UserParams.new(params)` — Recommended for APIs

- ✅ **Simple** — no boilerplate
- ✅ **Automatic filtering** — undefined attributes are excluded
- ✅ **Same protection** — equivalent security to Strong Parameters

```ruby
user_params = UserParams.new(params)
```

### `UserRegistrationForm.new(params)` — Recommended for Form Objects

- ✅ **Consistent interface** — instantiate form objects the same way as API parameter classes
- ✅ **Nested key resolution** — automatically extracts from `params[:user_registration]` etc.
- ✅ **Works with form helpers** — fits `form_with`/`form_for` usage naturally

```ruby
# Form object - Recommended
@form = UserRegistrationForm.new(params)

# API with explicit permit - Optional but acceptable
user_params = UserParams.new(UserParams.permit(params, require: false))
```

### `permit_attribute_names` — Manual Control

- ✅ **Custom permit logic** — add extra fields beyond the defined attributes
- ✅ **Backward compatibility** — drop-in for existing codebases
- ✅ **Fine-grained control** — integrate with complex Strong Parameters code

```ruby
permitted = params.require(:user).permit(*UserParams.permit_attribute_names, :custom_field)
user_params = UserParams.new(permitted)
permitted[:custom_field]   # not in user_params, which only keeps declared attributes
```
