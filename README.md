## YAML parser for C3

A [YAML 1.2](https://yaml.org/spec/1.2.2/) parser for the [C3 programming
language](http://c3-lang.org).

* Stdlib-compatible API: `yaml::parse`, `tparse`, `load` and `tload` work like their
  `std::encoding::json` counterparts and return an `Object*` tree.
* Parses the full YAML 1.2 syntax: block and flow collections, all scalar styles,
  anchors and aliases, tags, `%YAML` and `%TAG` directives, multiple documents.
* Builds `Object` trees (`std::collections::object`) using the YAML 1.2 core schema (null,
  bool, int, float, string), or decodes a document straight into a struct.
* Passes all 402 cases of the [yaml-test-suite](https://github.com/yaml/yaml-test-suite)
  (events and errors), and all 279 JSON comparisons.
* Limits alias expansion, collection keys and nesting depth, so "billion laughs" inputs fail
  fast.
* Includes a command-line tool `yamlv` to validate YAML, print the event stream, or convert
  to JSON.

Requires [c3c](https://github.com/c3lang/c3c) v0.8.5 or newer.

### Usage

```c3
import std::io, std::collections::object, yaml;

fn void? read_config()
{
	Object* doc = yaml::parse(mem, "database:\n  ports: [8000, 8001]\n")!;
	defer doc.free();
	io::printfn("first port: %d", yaml::get(doc, "database.ports.0")!.i);

	File file = file::open("config.yaml", "rb")!;
	defer (void)file.close();
	Object* config = yaml::load(mem, &file)!;
	defer config.free();
}
```

* `parse(allocator, s)` parses a `String`, `load(allocator, stream)` reads an `InStream` (e.g. a
  `File`). Free the tree with `doc.free()`.
* `tparse(s)` and `tload(stream)` build the tree on `tmem`.
* The stream must hold one document. A second one fails with `yaml::MULTIPLE_DOCUMENTS`, an
  empty stream gives a null object.

The input must be UTF-8 and contain only printable characters (YAML 1.2.2 §5.1). A byte
order mark is skipped at the start of the stream and at the start of a line outside a flow
collection or scalar (YAML allows one before each document). Anything else, such as a NUL
byte, fails with `yaml::INVALID_UTF8`.

### Multiple documents

`parse_all`, `tparse_all`, `load_all` and `tload_all` return an array with one entry per
document (an empty array for an empty stream). An empty document is `null`.

```c3
import std::io, std::collections::object, yaml;

fn void? print_documents(String s)
{
	Object* docs = yaml::parse_all(mem, s)!;
	defer docs.free();
	for (sz i = 0; i < docs.get_len(); i++) io::printfn("%s", docs.get_at(i));
}
```

### Lookup

`yaml::get(root, path)` follows mapping keys and sequence indexes separated by `.`, such as
`database.ports.0`. A missing path returns the fault `NOT_FOUND`, and so does a path with an
empty segment (`a.`, `a..b`) or an index with a leading zero (`ports.01`). The empty path `""`
is `root`. Keys that are empty or contain a `.` cannot be reached by a path; iterate over the
`Object*` instead.

### Values

Untagged plain scalars are resolved with the core schema:
* `~`, `null`, `Null`, `NULL` and the empty value give null;
* `true`/`false` (also `True`, `TRUE`, `False`, `FALSE`) give bool;
* `12`, `0o17`, `0x1F` give int;
* `1.5`, `1e3`, `.inf`, `-.Inf`, `.nan` give float.

Quoted and block scalars are strings. The tags `!!str`, `!!int`, `!!float`, `!!bool` and
`!!null` force a type; a value that does not fit the tag fails with `yaml::INVALID_VALUE`.
Any other tag is ignored, and a scalar with such a tag is a string (`!foo 12` is `"12"`).

Aliases are deep copies of the anchored node. Duplicate keys keep the last value. A null key
(`~: x`, `: x` or `{? : x}`) and the empty string key (`"": x`) are the same key `""`, so
`{"": 1, ~: 2}` has a single entry. A collection used as a key (`[a, b]: c`) becomes its
compact JSON text (`["a","b"]`).

### Decoding into a struct

`yaml::decode{T}(root)` decodes a tree into a `T`:

```c3
import std::collections::object, yaml;

enum Mode { DEV, PROD }
struct Database { String host; int[2] ports; Mode mode; }
struct Config { String title; double ratio; Database database; String[] tags; }

fn void? read_config(String s)
{
	Object* doc = yaml::tparse(s)!;
	Config cfg = yaml::decode{Config}(doc, tmem)!;
}
```

See `example/yaml-decode.c3`. Supported members: structs (nested), all integer types
(range-checked), `float`/`double` (an int is accepted), `bool`, `String`, enums (by name),
fixed arrays (a shorter sequence leaves the rest zero) and slices of any of these. A missing or
null key leaves the member zeroed and unknown keys are ignored. A wrong type, an out-of-range
integer, an unknown enum name or a sequence that is too long fails with `yaml::DECODE_ERROR`
and, with `verbose`, prints the path (`database.ports.1: expected int, got string`).

Memory: every `String` and slice of the result is allocated with the given allocator (default
`mem`). Use `tmem` or an arena to free it all at once, or free each one yourself. The result
does not refer to the tree, and after an error nothing stays allocated.

### Error handling

The library does not print. All `parse` and `load` functions take an optional
`YamlParseError*`, filled with the first error: `code` (the fault), `line`, `column` (in
bytes), and `snippet[:snippet_len]`, the part of the source line around the error, with the
error at `snippet[caret_offset]`.

```c3
import std::io, std::collections::object, yaml;

fn void? check(String s)
{
	YamlParseError error;
	Object*? doc = yaml::parse(mem, s, &error);
	if (catch err = doc)
	{
		io::eprintfn("line %d, column %d: %s", error.line, error.column, err);
		return err~;
	}
	doc.free();
}
```

The snippet is raw input: replace control characters before you print it to a terminal, as
`yamlv` does.

| Fault | Meaning |
|---|---|
| `yaml::SYNTAX` | not valid YAML, including an undefined alias or tag handle |
| `yaml::INVALID_UTF8` | invalid UTF-8 or a non-printable character |
| `yaml::INVALID_VALUE` | a value does not match its tag (`!!int x`) |
| `yaml::LIMIT_EXCEEDED` | one of the limits below |
| `yaml::MULTIPLE_DOCUMENTS` | `parse` or `load` found a second document |

`load` can also fail with the fault of the stream.

### Limits

Limits for untrusted input. Exceeding one fails with `yaml::LIMIT_EXCEEDED`:
* `yaml::MAX_DEPTH` (256): nesting depth, including the parts that come from aliases
  (`yamlv -e` only checks flow collections).

The other limits are budgets for one call, shared by all documents of the stream:
* `yaml::MAX_ALIAS_NODES` (1,000,000): nodes created by alias expansion.
* `yaml::MAX_ALIAS_BYTES` (64 MiB): string and key bytes copied by alias expansion.
* `yaml::MAX_KEY_TEXT` (4 MiB) plus `yaml::KEY_TEXT_PER_BYTE` (4) bytes per input byte:
  the JSON text of all collection keys (`[a, b]: c`). A nested collection key is escaped
  again at every level, so its text can double per level.

### Command-line tool

```sh
c3c build yamlv
```

* `build/yamlv < file.yaml`: validates the input. It prints `YAML is valid.` to `stderr`, or
  the error, and exits with code 0 or 1.
* `build/yamlv -e < file.yaml`: prints the event stream in yaml-test-suite format. On a
  syntax error, the events before it are printed too. The input is checked for invalid
  characters first, so such an error prints no events.
* `build/yamlv -j < file.yaml`: prints every document as one line of JSON.

On Windows use `cmd` or Git Bash: PowerShell has no `<` and re-encodes piped text. `yamlv` reads
stdin and writes stdout in binary mode, so the output has `\n` line ends.

```sh
$ printf 'a: "x\\q"\n' | build/yamlv
YAML ERROR -- Line 1, Col 6: yaml::SYNTAX
a: "x\q"
     ^
$ printf 'a: &x [1, 2.5]\nb: *x\nc: !!str 3\n' | build/yamlv -e
+STR
+DOC
+MAP
=VAL :a
+SEQ [] &x
=VAL :1
=VAL :2.5
-SEQ
=VAL :b
=ALI *x
=VAL :c
=VAL <tag:yaml.org,2002:str> :3
-MAP
-DOC
-STR
$ printf 'a: &x [1, 2.5]\nb: *x\nc: !!str 3\n' | build/yamlv -j
{"b":[1,2.5],"c":"3","a":[1,2.5]}
```

JSON keys follow the internal hash map order. A float keeps its type: `1.0` and `1e3` are
printed as `1.0` and `1000.0`. `.inf` and `.nan` have no JSON form and are printed as `null`.

### Installation

With [c3l](https://github.com/konimarti/c3l):

```sh
c3l add https://github.com/konimarti/yaml.c3l
```

This installs the library into `lib/` and records it in `project.json` and `c3l.lock`. After
cloning your project, run `c3l sync` to restore it.

Or as a git submodule. The directory must be named `yaml.c3l` and lie inside a dependency
search path:

```sh
git submodule add https://github.com/konimarti/yaml.c3l lib/yaml.c3l
```

and in your `project.json`:

```json
{
    "dependency-search-paths": [ "lib" ],
    "dependencies": [ "yaml" ]
}
```

### Running tests

Unit tests:
```sh
c3c test
```

The [yaml-test-suite](https://github.com/yaml/yaml-test-suite) (its `data` branch) is
expected in `test-suite/`:

```sh
git clone -b data https://github.com/yaml/yaml-test-suite test-suite
test/run-suite.sh -j
```

```
valid PASS 308/308  error PASS 94/94
PASS 402 / FAIL 0 / 402
json PASS 279/279
```

`-v` lists the failing cases, and `test/run-suite.sh test-suite/<ID>` shows the diff for one
case. The JSON comparison needs Python 3 (`python3` or `python`); without it `-j` exits with 2.

### Example

```c3
module app;

import std::io, std::collections::object, yaml;

fn void main() => @pool()
{
	String s = `
title: YAML example
database:
  ports: [8000, 8001, 8002]
  enabled: true
---
second: document`;

	Object* docs = yaml::tparse_all(s)!!;
	Object* cfg = docs.get_at(0);

	io::printfn("documents: %d", docs.get_len());
	io::printfn("title: %s", yaml::get(cfg, "title")!!);
	io::printfn("ports: %s", yaml::get(cfg, "database.ports")!!);
	io::printfn("first port: %d", yaml::get(cfg, "database.ports.0")!!.i);
	io::printfn("second: %s", yaml::get(docs, "1.second")!!);
}
// Output:
// documents: 2
// title: "YAML example"
// ports: [8000,8001,8002]
// first port: 8000
// second: "document"
```
