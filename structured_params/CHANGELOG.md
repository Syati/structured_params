# Changelog

## [0.11.0] - 2026-12-25

Values of the wrong type for objects and arrays are now validation errors. Please read the upgrade notes first. Valid input gives the same results as before.

### Upgrade notes

- **Values of the wrong type for `:object` and `:array` attributes are `:invalid`, also for controller `params`.** Strong Parameters used to drop them before the gem saw them, so `valid?` passed and the value was lost. (#65)

  | Input | 0.10.0 | 0.11.0 |
  | --- | --- | --- |
  | `address: "x"` in `params` (object) | `nil`, no error | `nil`, `:invalid` on `address` |
  | `hobbies: ["x"]` in `params` (array of objects) | `[]`, no error | `[nil]`, `:invalid` on `hobbies.0` |
  | `tags: "x"` in `params` (`value_type`) | `nil`, no error | `nil`, `:invalid` on `tags` |
  | `tags: "x"` in a Hash (`value_type`) | `["x"]`, no error | `nil`, `:invalid` on `tags` |
  | `tags: ["a", { b: 1 }]` in a Hash (`value_type`) | `["a", "{b: 1}"]`, no error | `nil`, `:invalid` on `tags` |

  What to do:
  - Search for `value_type:`. Where such a class is built from a Hash, wrap single values: `tags: "x"` becomes `tags: ["x"]`. Do the same for `default: "x"`.
  - Check forms and API clients that send `""` or another single value for an `:object` or `:array` attribute, such as `address: ""`. Leave the key out, or send `null` or `[]`. `hobbies: [""]` and `tags: [""]`, which Rails forms send for an empty selection, still work.
  - If a client reads error keys such as `hobbies.1`, note that elements of the wrong type now count, so the index matches the array that was sent, not counting `""`.
  - A custom type used as `value_type:` no longer receives Hash or Array elements. Use `value_class:` for them.
  - Nothing changes if you pass the result of your own `permit` to `new`, or override `permit`. Strong Parameters still drops these values without an error there. Use `new(params)` to get the errors.

- **A class named only `Form`, `Parameters` or `Parameter` inside a module keeps its name.** The `param_key` of `Admin::Form` changes from `admin_` to `admin_form`, and its i18n key from `admin/` to `admin/form`. Update request keys and locale files if you have such a class. Names like `UserForm` do not change. (#62)

- **Check update actions that use `attributes.slice(*params.keys)`.** The documentation used to recommend this, but it overwrites a stored value with `nil` when a plain attribute gets a Hash, such as `name: { a: 1 }`. Use `attributes.slice(*UserParams.permit(params, require: false).keys)`. A nested object or array sent as `null` is then left unchanged. (#63)

### Added

- The `nested_attribute` label formats are looked up in the class's `i18n_scope` first, then in `activemodel`. (#58)

### Fixed

- A class that contains itself through `value_class` raises an `ArgumentError` that names the classes, instead of `SystemStackError`, when it is given `params`. (#60)
- An anonymous class raises the `ArgumentError` of ActiveModel from `model_name`, instead of `NoMethodError`. (#62)

### Internal

- GitHub Actions are pinned to commits, and Dependabot updates them. (#61, #66)
- The documentation has its own site, https://structured-params.docs7.io, in English and Japanese. (#48, #49, #50, #51, #57)

**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.10.0...v0.11.0

## [0.10.0] - 2026-12-23

This release changes some outputs and validation results. Please read the upgrade notes first.

### Upgrade notes

- **`as_json` / `to_json` return the attributes.** They used to return internal state such as `{"attributes": {...}}`, plus `errors` after validation. If a client reads the `attributes` key, update it, or render `{ attributes: user_params.attributes }`. (#41)
- **`confirmation` and `acceptance` are checked for `ActionController::Parameters`.** Undeclared inputs such as `password_confirmation` were dropped by `permit`, so a mismatch passed. They are now permitted, and mismatches are errors. `permit_attribute_names` includes them; `attributes` does not. (#42)
- **A nested value of the wrong type is a validation error.** `address: "x"` or `hobbies: ["x"]` used to raise `ArgumentError`. Now the value becomes `nil` and `valid?` adds an `:invalid` error, so remove any `rescue ArgumentError` for this. Arrays of objects can contain `nil`: use `hobbies&.compact` in your own validations. (#32)
- **Structured errors can contain `:base`.** When an attribute has both its own errors and nested ones, `errors.to_hash(false, structured: true)` returns `{ hobbies: { base: ["is too short"], "0": { name: [...] } } }`. One of the two used to be lost. (#36)

### Added

- Arrays of objects accept the index-keyed hashes sent by `fields_for`, e.g. `{ "0" => {...}, "1" => {...} }`. (#30)
- Define `item_label` on an element class to show it instead of the index in full messages, e.g. `Hobbies Tennis Level is not included in the list`. (#37)

### Fixed

- A form key whose value is not a Hash (e.g. `user=x`) raises `ActionController::ParameterMissing` (400) instead of `NoMethodError` (500). (#43)
- Documentation examples that did not work, including a PATCH example that overwrote unsent attributes with `nil`. `compact_mode` is now documented. (#44)

### Internal

- The repository now holds two gems, and the core gem lives in `structured_params/`. If you install it from git, Bundler still finds the gemspec. The OpenAPI drift check is a separate gem, `structured_params-openapi`. (#22, #23, #24)
- Form object behavior moved to its own module, without behavior changes. (#34)
- Releases run all checks before publishing. (#45)

**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.5...v0.10.0

## [0.9.5] - 2026-07-12

## What's Changed
* Refine README and installation copy by @Syati in https://github.com/Syati/structured_params/pull/18
* Simplify form object params initialization by @Syati in https://github.com/Syati/structured_params/pull/19


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.4...v0.9.5

## [0.9.4] - 2026-05-02

## What's Changed
* Enhance array index handling and update RBS configuration by @Syati in https://github.com/Syati/structured_params/pull/16


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.3...v0.9.4

## [0.9.3] - 2026-04-09

## What's Changed
* Enhance i18n support for nested attributes and update documentation by @Syati in https://github.com/Syati/structured_params/pull/15


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.2...v0.9.3

## [0.9.2] - 2026-04-02

## What's Changed
* Clarify gemspec summary to describe type-safe parameter validation by @Syati in https://github.com/Syati/structured_params/pull/13
* Addressing PR comments by @Syati in https://github.com/Syati/structured_params/pull/14


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.1...v0.9.2

## [0.9.1] - 2026-03-18

**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.9.0...v0.9.1

## [0.9.0] - 2026-03-18

## What's Changed
* Add form objects and specs by @Syati in https://github.com/Syati/structured_params/pull/12


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.6.0...v0.9.0

## [0.6.0] - 2026-02-28

## What's Changed
* Update Ruby and Rails versions with RBS and RuboCop adjustments by @Syati in https://github.com/Syati/structured_params/pull/11


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.5.0...v0.6.0

## [0.5.0] - 2025-09-09

## What's Changed
* Update attributes method signatures to use optional keyword arguments… by @Syati in https://github.com/Syati/structured_params/pull/8


**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.3.0...v0.5.0

## [0.3.0] - 2025-09-06

## What's Changed
* Expand Rails compatibility to support Rails 7.2+ through 8.x

**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.2.0...v0.3.0

## [0.2.0] - 2025-09-05

## What's Changed
* Improve error handling and serialization features by @Syati in https://github.com/Syati/structured_params/pull/1

**Full Changelog**: https://github.com/Syati/structured_params/compare/v0.1.0...v0.2.0

## [0.1.0] - Initial Release

### Added
- Initial implementation of StructuredParams with support for structured objects and arrays
- ActiveModel integration for validation and attributes
- Strong Parameters compatibility
- Type system with Object and Array types
- RBS type definitions
- Comprehensive test suite


