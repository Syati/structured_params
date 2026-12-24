---
title: Error Handling
description: Return flat or structured errors
---

StructuredParams provides enhanced error handling for nested structures via a custom `Errors` class that supports both flat and structured error formats.

## Basic Error Access

```ruby
user_params = UserParams.new(invalid_params)
user_params.valid? # => false

# Standard error access (flat structure with dot notation)
user_params.errors.to_hash
# => { :name => ["can't be blank"], :'address.postal_code' => ["can't be blank"] }

# Full error messages
user_params.errors.full_messages
# => ["Name can't be blank", "Address Postal code can't be blank"]
```

## Structured Error Format

For better integration with frontend applications, errors can be returned as a nested structure.

```ruby
# Get errors in structured format (symbol keys)
user_params.errors.to_hash(false, structured: true)
# => {
#      :name => ["can't be blank"],
#      :address => { :postal_code => ["can't be blank"] },
#      :hobbies => { :'0' => { :name => ["can't be blank"] } }
#    }

# With full error messages
user_params.errors.to_hash(true, structured: true)
# => {
#      :name => ["Name can't be blank"],
#      :address => { :postal_code => ["Address Postal code can't be blank"] }
#    }
```

When an attribute has both its own errors and nested ones, its own errors are placed under `:base`, together with any errors the nested object added to its own `:base`. An attribute with only its own errors stays an array.

```ruby
user_params.errors.to_hash
# => { :hobbies => ["is too short"], :'hobbies.0.name' => ["can't be blank"] }
user_params.errors.to_hash(false, structured: true)
# => { :hobbies => { :base => ["is too short"], :'0' => { :name => ["can't be blank"] } } }
```

## Custom Error Key Formatting

Transform error keys with standard Ruby methods to produce any output format you need.

```ruby
# JSON Pointer format
user_params.errors.to_hash.transform_keys { |key| "/#{key.to_s.gsub('.', '/')}" }
# => { "/name" => ["can't be blank"], "/address/postal_code" => ["can't be blank"] }

# Uppercase format
user_params.errors.to_hash.transform_keys(&:upcase)
# => { :NAME => ["can't be blank"], :'ADDRESS.POSTAL_CODE' => ["can't be blank"] }

# Custom prefix
user_params.errors.to_hash.transform_keys { |key| "field_#{key}" }
# => { "field_name" => ["can't be blank"], "field_address.postal_code" => ["can't be blank"] }
```

## API Response Examples

### Structured Error Response

A simple pattern that renders the structured error hash directly in the response.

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

### JSON:API Pointer Format

Produces [JSON:API](https://jsonapi.org/) style errors, with field paths expressed as JSON Pointers in `source.pointer`. JSON:API sends the values under `data.attributes`, so pass that part to `UserParams`.

```ruby
def create
  user_params = UserParams.new(params.require(:data).fetch(:attributes, {}))
  
  if user_params.valid?
    # ... success handling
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

> **Note:** JSON:API requires `source.pointer` to point to a value that exists in the request. For an attribute that was not sent, this example points to a missing value, which clients are expected to ignore. Leave out `source` for those errors if you need strict compliance.
