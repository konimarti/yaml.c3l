module yaml;

import std::collections::object;
import std::io;

import yaml::parser @public;

// Limits for untrusted input; exceeding one fails with LIMIT_EXCEEDED.
const int MAX_DEPTH = 256;              // nesting depth: flow collections in the scanner, the built tree
// (the scanner does O(flow depth) work per token: 3 MB at depth 500 take about 2 s)
// The others are budgets for one call: all documents of the stream together.
const sz MAX_ALIAS_NODES = 1_000_000;   // nodes created by alias expansion
const sz MAX_ALIAS_BYTES = 64 * 1024 * 1024;   // string and key bytes copied by alias expansion
const sz MAX_KEY_TEXT = 4 * 1024 * 1024;       // JSON text of the collection keys, plus:
const sz KEY_TEXT_PER_BYTE = 4;                // ... this much per input byte (valid keys grow ~1-4x)

<*
 Parse the only document of a YAML stream into a tree. Free it with `Object.free`.
 An empty stream gives a null object, a second document is MULTIPLE_DOCUMENTS.
 @param allocator : "The allocator for the tree"
 @param error : "Receives the position of the first error"
*>
fn Object*? parse(Allocator allocator, String s, YamlParseError* error = null)
	=> parse_stream(allocator, s, false, error);

<*
 Parse the only document into a tree on `tmem`.
*>
fn Object*? tparse(String s, YamlParseError* error = null) => parse(tmem, s, error);

<*
 Read an InStream fully and parse it. The read buffer is freed before returning.
*>
fn Object*? load(Allocator allocator, InStream s, YamlParseError* error = null)
{
	ByteWriter writer;
	writer.init(allocator);
	defer (void)writer.destroy();
	io::copy_to(s, &writer)!;
	return parse(allocator, writer.str_view(), error);
}

<*
 Read an InStream fully and parse it into a tree on `tmem`.
*>
fn Object*? tload(InStream s, YamlParseError* error = null) => load(tmem, s, error);

<*
 Parse every document of a YAML stream into an array. Free it with `Object.free`.
 @param allocator : "The allocator for the tree"
 @param error : "Receives the position of the first error"
*>
fn Object*? parse_all(Allocator allocator, String s, YamlParseError* error = null)
	=> parse_stream(allocator, s, true, error);

<*
 Parse every document into an array on `tmem`.
*>
fn Object*? tparse_all(String s, YamlParseError* error = null) => parse_all(tmem, s, error);

<*
 Read an InStream fully and parse every document. The read buffer is freed before returning.
*>
fn Object*? load_all(Allocator allocator, InStream s, YamlParseError* error = null)
{
	ByteWriter writer;
	writer.init(allocator);
	defer (void)writer.destroy();
	io::copy_to(s, &writer)!;
	return parse_all(allocator, writer.str_view(), error);
}

<*
 Read an InStream fully and parse every document into an array on `tmem`.
*>
fn Object*? tload_all(InStream s, YamlParseError* error = null) => load_all(tmem, s, error);

fn Object*? parse_stream(Allocator allocator, String s, bool all,
	YamlParseError* error) @private => @pool()
{
	Parser parser;
	parser.init(s);
	Object*? tree = build_stream(&parser, s.len, allocator, all);
	if (catch err = tree)
	{
		if (error) *error = parser.scanner.capture_error(err);
		return err~;
	}
	return tree;
}

// The only document (null if there is none), or with `all` an array of every document.
// The parser emits exactly one node (maybe an empty scalar) per document.
fn Object*? build_stream(Parser* parser, sz input_len, Allocator allocator, bool all) @private
{
	Budget budget = { .max_key_text = MAX_KEY_TEXT + KEY_TEXT_PER_BYTE * input_len };   // one for all documents
	Object* tree = all ? object::new_array(allocator) : object::new_null();
	defer catch tree.free();
	int documents;
	while (true)
	{
		Event ev = parser.next()!;
		switch (ev.type)
		{
			case STREAM_END: return tree;
			case DOCUMENT_START:
				if (!all && documents++)
				{
					return parser.error(ev.start, MULTIPLE_DOCUMENTS)~;
				}
			case SCALAR:
			case SEQUENCE_START:
			case MAPPING_START:
			case ALIAS:
				Object* root = build_document(parser, ev, allocator, &budget)!;
				if (all)
				{
					tree.push_object(root);
				}
				else
				{
					tree = root;
				}
			default: break;
		}
	}
}

<*
 Look up a value by map keys and array indexes separated by '.', e.g. `database.ports.0`.
 The empty path is `root`. An empty segment or an index with a leading zero is NOT_FOUND,
 and keys that are empty or contain '.' cannot be reached.
 @return? NOT_FOUND
*>
fn Object*? get(Object* root, String path) => @pool()
{
	Object* o = root;
	if (!path.len) return o;
	foreach (segment : path.tsplit("."))
	{
		if (!segment.len) return NOT_FOUND~;   // "a.", "a..b", ".a"
		if (o.is_array())
		{
			sz i = 0;
			// only plain digits, no leading zero
			if (!digits(segment, &i) || i != segment.len
				|| (segment[0] == '0' && segment.len > 1))
			{
				return NOT_FOUND~;
			}
			int? index = segment.to_int();
			if (catch index) return NOT_FOUND~;
			if (index >= o.get_len()) return NOT_FOUND~;
			o = o.get_at(index);
		}
		else if (o.is_map())
		{
			o = o.get(segment)!;
		}
		else
		{
			return NOT_FOUND~;
		}
	}
	return o;
}

// Prints an Object as compact JSON (Object.to_format does not escape strings).
struct Json (Printable) @private
{
	Object* o;
}

fn sz? Json.to_format(&self, Formatter* f) @dynamic => write_json(f, self.o);

fn sz? write_json(Formatter* f, Object* o) @private
{
	switch
	{
		case o.is_null(): return f.print("null");
		case o.is_bool(): return f.print(o.b ? "true" : "false");
		case o.is_int(): return f.printf("%d", o.i);
		case o.is_float(): return write_float(f, o.f);
		case o.is_string(): return write_string(f, o.s);
		case o.is_array():
			sz n = f.print("[")!;
			for (sz i = 0; i < o.get_len(); i++)
			{
				if (i) n += f.print(",")!;
				n += write_json(f, o.get_at(i))!;
			}
			return n + f.print("]")!;
		default:
			sz   n = f.print("{")!;
			bool first = true;
			o.@each_entry(; String key, Object* value)
			{
				if (!first) n += f.print(",")!;
				first = false;
				n += write_string(f, key)! + f.print(":")!;
				n += write_json(f, value)!;
			};
			return n + f.print("}")!;
	}
}

// The shortest of %.15g, %.16g, %.17g that reads back as the same double, with a '.' or an
// exponent; no JSON for inf/nan.
fn sz? write_float(Formatter* f, double d) @private
{
	if (d != d || d == double::inf || d == -double::inf) return f.print("null");
	String s;
	foreach (format : (String[]){ "%.15g", "%.16g", "%.17g" })
	{
		s = string::tformat(format, d);
		double? back = s.to_double();   // fails when rounding goes past DBL_MAX; %.17g always reads back
		if (try back && back == d) break;
	}
	if (s.contains_char('.') || s.contains_char('e')) return f.print(s);
	return f.print(s)! + f.print(".0")!;   // stays a float: "1" would read back as an int
}

// RFC 8259 string escapes.
fn sz? write_string(Formatter* f, String s) @private
{
	sz n = f.print("\"")!;
	foreach (c : s)
	{
		switch (c)
		{
			case '"': n += f.print(`\"`)!;
			case '\\': n += f.print(`\\`)!;
			case '\n': n += f.print(`\n`)!;
			case '\t': n += f.print(`\t`)!;
			case '\r': n += f.print(`\r`)!;
			case '\b': n += f.print(`\b`)!;
			case '\f': n += f.print(`\f`)!;
			default: n += c < 0x20 ? f.printf("\\u%04x", c)! : f.print_char(c)!;
		}
	}
	return n + f.print("\"")!;
}
