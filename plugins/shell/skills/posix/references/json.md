# JSON and Embedded Queries

**Trigger:** the script builds a jq, awk, sed or sql program from a shell value, or any other text a downstream tool parses as source.

There is no JSON tool in POSIX. Parsing JSON with `sed` or `grep` is wrong for anything but a format the script itself wrote, so JSON handling means `jq`, and `jq` fires `deps`. Load the `jq` skill for the language itself.

## Bind, Never Interpolate

Any program text a script assembles from shell values is injectable, whatever language parses it. Reach first for the interpreter's own binding mechanism and keep the program itself in single quotes.

`awk` is the embedded language POSIX does provide, and it binds with `-v`:

```sh
awk -v want="${name}" '$1 == want' "${file}"      # right: awk binds with -v
awk "\$1 == \"${name}\"" "${file}"                # wrong: value becomes awk source
```

`awk -v` processes backslash escapes in the value. For data that may contain backslashes, pass it through the environment, which awk reads untouched:

```sh
MYTOOL_WANT="${name}" awk '$1 == ENVIRON["MYTOOL_WANT"]' "${file}"
```

`jq` binds with `--arg` for strings and `--argjson` for JSON values:

```sh
jq ".id == ${id}" file.json                          # wrong
jq --argjson id "${id}" '.id == $id' file.json       # right: JSON value
jq --arg name "${name}" '.name == $name' file.json   # right: string value
```

## Where Nothing Binds

`sed` has no binding mechanism, and neither do most query strings passed to a CLI. Interpolation is then unavoidable and carries two obligations: validate the value against an explicit shape before it goes in, and record where the value came from.

The shape check is a `case` with a negated bracket class, which is the POSIX form of an anchored regex match:

```sh
# release names come from the project's own tags file and are
# charset-constrained; sed has no binding mechanism
case "${name}" in
'' | *[!A-Za-z0-9._-]*) return 1 ;;
esac
sed "s/@RELEASE@/${name}/" "${template}"
```

The allowed set must exclude the delimiter of the `sed` expression, `&`, and backslash.

## Constructing and Reading JSON

Construct JSON with `--null-input` and bound arguments, not by concatenating braces into a string:

```sh
jq --null-input --compact-output \
    --arg path "${file_path}" \
    --argjson size "${size}" \
    '{path: $path, size: $size}'
```

Feed jq a shell value with `printf`, never `echo`, which rewrites backslash escapes inside JSON strings on dash:

```sh
if printf '%s' "${input}" | jq --exit-status 'type == "object"' >/dev/null 2>&1; then
```

For output another program consumes, pass `--raw-output` for strings and `--compact-output --monochrome-output` for JSON.

Capture jq output with a plain assignment and check it, so a malformed document fails the caller instead of yielding an empty string:

```sh
if ! _read_name_value=$(jq --raw-output '.name' "${file}"); then
    echo_stderr "failed to read name from ${file}"
    return 1
fi
```
