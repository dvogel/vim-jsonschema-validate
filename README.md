# vim-jsonschema-validate

Vim 9+ plugin to validate files against JSON Schema files.

## Requirements

- Vim 9.0 or later, built with `+job` and `+signs`
- `jsonschema` in `$PATH` (https://github.com/sourcemeta/jsonschema)
- `curl` in `$PATH`, for downloads

## Use

The plugin will not do anything by default. In your ftpluin scripts, choose which JSON Schema to use for that buffer:

```
:JsonSchemaForBuffer my-config.schema.json
```

The argument is either a path or the name of a file in the `data` directory. Tab completion lists the files in `data`. The full path is stored in `b:jsonSchema`.

Add a schema to the `data` directory:

```
:JsonSchemaDownload https://example.com/schemas/my-config.schema.json
```

When you save that buffer, if the file fails to validate against the schema you will get an error and the quickfix list will be populated with per-line errors.

## Settings

`jsonschema` will be run from `PATH` but if you would like to point it at an alternative path, set `g:jsonschema_validate_executable`.