# TypeSpec samples

`main.tsp` is a small API written in [TypeSpec](https://typespec.io). `openapi/` holds the
OpenAPI 3.0 and 3.1 documents that `@typespec/openapi3` generates from it, and
`spec/openapi/typespec_spec.rb` runs the drift check on them. This way the check is tested on
documents that a real generator writes, not only on schemas written by hand.

The specs read only the generated files, so running them does not need Node.js.

After changing `main.tsp`, or to try a new version of TypeSpec, generate the documents again
and commit them:

```sh
cd structured_params-openapi/spec/fixtures/typespec
npm ci
npm run build
```

Do not edit the files in `openapi/` by hand.
