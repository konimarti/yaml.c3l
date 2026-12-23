module yaml::api_test;

import std::io;
import yaml;
import yaml::parser @public;
import yaml::test_util;

fn void get_path() @test => @pool()
{
	Yaml data = yaml::from_string("a:\n  b: [x, y]\n  c: 1\n")!!;
	defer data.free();
	test::eq(data.get("a.b.0")!!.s, "x");
	test::eq(data["a.b.1"]!!.s, "y");
	test::eq(data.get("a.c")!!.i, 1);
	test::@error(data.get("a.d"), NOT_FOUND);
	test::@error(data.get("a.b.2"), NOT_FOUND);
	test::@error(data.get("a.b.x"), NOT_FOUND);
	test::@error(data.get("a.c.0"), NOT_FOUND);
}

fn void documents() @test => @pool()
{
	Yaml data = yaml::from_string("a\n---\nx: 1\n---\nc\n")!!;
	defer data.free();
	test::eq(data.len(), 3);
	test::eq(data.get_in(1, "x")!!.i, 1);
	test::eq(data.get("")!!.s, "a");
	test::@error(data.get_in(3, "x"), NOT_FOUND);
	test::eq(string::tformat("%s", data), "\"a\"\n{\"x\":1}\n\"c\"\n");
	Yaml empty = yaml::from_string("")!!;
	test::eq(empty.len(), 0);
	empty.free();
}

fn void alias_copies() @test => @pool()
{
	Yaml data = yaml::from_string("a: &x {k: [1, 2]}\nb: *x\n")!!;
	test::eq(data.get("b.k.1")!!.i, 2);
	assert(data.get("a")!! != data.get("b")!!, "an alias must be a copy");
	assert(data.get("a.k")!! != data.get("b.k")!!);
	data.free();   // no double free
}

fn void alias_after_duplicate_key() @test => @pool()
{
	// the anchored node is replaced (and freed) by the duplicate key; the alias still works
	Yaml data = yaml::from_string("a: &x [1]\na: 2\nb: *x\n")!!;
	defer data.free();
	test::eq(data.get("b.0")!!.i, 1);
	test::eq(data.get("a")!!.i, 2);
}

fn void undefined_alias() @test => @pool()
{
	test::@error(yaml::from_string("a: *x\n"), yaml::UNDEFINED_ALIAS);
	test::@error(yaml::from_string("&x [*x]\n"), yaml::UNDEFINED_ALIAS);
}

fn void error_position() @test => @pool()
{
	YamlParseError error;
	test::@error(yaml::from_string("k: v\na: \"x\\q\"\nz: 1\n", mem, &error),
		parser::INVALID_ESCAPE);
	assert(error.code == parser::INVALID_ESCAPE);
	test::eq(error.line, 2L);
	test::eq(error.column, 6L);
	test::eq((String)error.snippet[:error.snippet_len], "a: \"x\\q\"");
	test::eq(error.caret_offset, 5L);
}

fn void every_fault_has_a_position() @test => @pool()
{
	String[*] inputs = {
		"\"a", "!x!y a", "!!int x", "a: *x", "[a", "|0\n", "- a\nb",
		"%YAML 2.0\n---\n"
	};
	fault[*] faults = {
		parser::UNCLOSED_QUOTE, parser::UNDEFINED_TAG_HANDLE, yaml::INVALID_INPUT_FORMAT,
		yaml::UNDEFINED_ALIAS, parser::UNCLOSED_FLOW, parser::INVALID_BLOCK_HEADER,
		parser::MISSING_COLON,
		parser::INVALID_DIRECTIVE
	};
	foreach (i, input : inputs)
	{
		YamlParseError error;
		test::@error(yaml::from_string(input, mem, &error), faults[i]);
		assert(error.code == faults[i] && error.line > 0 && error.column > 0,
			"no position for %s", input);
	}
}

fn void error_report_format() @test => @pool()
{
	test::eq(test_util::error_report("k: v\na: \"x\\q\"\nz: 1\n"),
		"YAML ERROR -- Line 2, Col 6: parser::INVALID_ESCAPE\na: \"x\\q\"\n     ^\n");
}

fn void billion_laughs() @test => @pool()
{
	String yaml = `a: &a ["x","x","x","x","x","x","x","x","x","x"]
b: &b [*a,*a,*a,*a,*a,*a,*a,*a,*a,*a]
c: &c [*b,*b,*b,*b,*b,*b,*b,*b,*b,*b]
d: &d [*c,*c,*c,*c,*c,*c,*c,*c,*c,*c]
e: &e [*d,*d,*d,*d,*d,*d,*d,*d,*d,*d]
f: &f [*e,*e,*e,*e,*e,*e,*e,*e,*e,*e]
g: &g [*f,*f,*f,*f,*f,*f,*f,*f,*f,*f]
h: &h [*g,*g,*g,*g,*g,*g,*g,*g,*g,*g]
i: &i [*h,*h,*h,*h,*h,*h,*h,*h,*h,*h]
`;
	// The test runner's leak-tracking allocator makes each of the ~2 million allocations before
	// the limit slow (seconds in total), so this test uses the plain libc heap, like yamlv.
	test::@error(yaml::from_string(yaml, &allocators::LIBC_ALLOCATOR), parser::LIMIT_EXCEEDED);
}

fn void nesting_limit() @test => @pool()
{
	DString deep = dstring::temp();
	deep.append_repeat('[', 600);
	deep.append_repeat(']', 600);
	test::@error(yaml::from_string(deep.str_view()), parser::LIMIT_EXCEEDED);
	DString ok = dstring::temp();
	ok.append_repeat('[', yaml::MAX_DEPTH);
	ok.append_repeat(']', yaml::MAX_DEPTH);
	Yaml data = yaml::from_string(ok.str_view())!!;
	data.free();
}

fn void deep_alias_limit() @test => @pool()
{
	// an alias may not push the tree beyond MAX_DEPTH: each part alone is deep, but allowed
	foreach (int depth : { 100, 150 })
	{
		DString s = dstring::temp();
		s.append("a: &a ");
		s.append_repeat('[', depth);
		s.append_repeat(']', depth);
		s.append("\nb: ");
		s.append_repeat('[', depth);
		s.append("*a");
		s.append_repeat(']', depth);
		s.append("\n");
		if (depth * 2 > yaml::MAX_DEPTH)
		{
			test::@error(yaml::from_string(s.str_view()), parser::LIMIT_EXCEEDED);
		}
		else
		{
			Yaml data = yaml::from_string(s.str_view())!!;   // 100 + 100 levels fit
			data.free();
		}
	}
}

// Anchored nodes are not copied, so nested anchors stay linear in the input
// (before: one copy per enclosing anchor, about 3 million nodes and seconds for this input)
fn void nested_anchors_are_not_copied() @test => @pool()
{
	DString s = dstring::temp();
	for (int i = 0; i < 200; i++) s.appendf("&a%d [", i);
	for (int i = 0; i < 10_000; i++) s.append(i ? ",x" : "x");
	s.append_repeat(']', 200);
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	Yaml data = yaml::from_string(s.str_view(), &tracker)!!;
	defer data.free();
	// 10 000 scalars: a copy per enclosing anchor would be 200 times as many allocations
	assert(tracker.total_allocation_count() < 100_000, "nested anchors must not be copied");
	DString path = dstring::temp();
	for (int i = 0; i < 200; i++) path.append(i ? ".0" : "0");
	test::eq(data.get(path.str_view())!!.s, "x");
}

// An anchored key and an anchored replaced value can still be aliased
fn void anchors_outside_the_tree() @test => @pool()
{
	Yaml data = yaml::from_string("&k a: 1\nb: *k\nc: &v [1]\nc: 2\nd: *v\n")!!;
	defer data.free();
	test::eq(data.get("b")!!.s, "a");
	test::eq(data.get("c")!!.i, 2);
	test::eq(data.get("d.0")!!.i, 1);
}

// An array index is plain digits
fn void index_segments() @test => @pool()
{
	Yaml data = yaml::from_string("a: [x, y, z]\n")!!;
	defer data.free();
	test::eq(data.get("a.1")!!.s, "y");
	foreach (path : (String[]){ "a.0x1", "a.+1", "a. 1", "a.", "a.-1", "a.3" })
	{
		test::@error(data.get(path), NOT_FOUND);
	}
}

fn void parse_by_input_type() @test => @pool()
{
	Yaml a = yaml::parse("a: 1\n")!!;
	defer a.free();
	test::eq(a.get("a")!!.i, 1);
	char[] bytes = "a: 2\n";
	Yaml b = yaml::parse(bytes)!!;
	defer b.free();
	test::eq(b.get("a")!!.i, 2);
	DString ds = dstring::temp();
	ds.append("a: 3\n");
	Yaml c = yaml::parse(ds)!!;
	defer c.free();
	test::eq(c.get("a")!!.i, 3);
	ByteReader reader;
	reader.init("a: 4\n");
	Yaml d = yaml::parse(&reader)!!;
	defer d.free();
	test::eq(d.get("a")!!.i, 4);
	test::@error(yaml::parse("a: [1\n"), parser::UNCLOSED_FLOW);
}

fn void tparse_uses_tmem() @test => @pool()
{
	// no free: the temp allocator releases it (the test runner reports leaks of other allocators)
	Yaml a = yaml::tparse("k: v\n")!!;
	test::eq(a.get("k")!!.s, "v");
	test::@error(yaml::tparse("k: ["), parser::UNCLOSED_FLOW);
}
