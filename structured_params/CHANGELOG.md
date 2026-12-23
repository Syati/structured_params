# Changelog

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


