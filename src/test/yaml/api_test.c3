module yaml::api_test;

import std::collections::object;
import std::io;
import yaml;
import yaml::test_util;

fn void get_path() @test => @pool()
{
	Object* data = yaml::parse(mem, "a:\n  b: [x, y]\n  c: 1\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "a.b.0")!!.s, "x");
	test::eq(yaml::get(data, "a.b.1")!!.s, "y");
	test::eq(yaml::get(data, "a.c")!!.i, 1);
	test::@error(yaml::get(data, "a.d"), NOT_FOUND);
	test::@error(yaml::get(data, "a.b.2"), NOT_FOUND);
	test::@error(yaml::get(data, "a.b.x"), NOT_FOUND);
	test::@error(yaml::get(data, "a.c.0"), NOT_FOUND);
}

fn void documents() @test => @pool()
{
	String s = "a\n---\nx: 1\n---\nc\n";
	Object* docs = yaml::parse_all(mem, s)!!;
	defer docs.free();
	test::eq(docs.get_len(), 3);
	test::eq(yaml::get(docs, "1.x")!!.i, 1);
	test::eq(test_util::json(s)!!, "\"a\"\n{\"x\":1}\n\"c\"\n");

	YamlParseError error;
	test::@error(yaml::parse(mem, s, &error), yaml::MULTIPLE_DOCUMENTS);
	assert(error.code == yaml::MULTIPLE_DOCUMENTS);
	test::eq(error.line, 2L);
	test::eq(error.column, 1L);
	// an error after the first document is still found
	test::@error(yaml::parse(mem, "a\n...\n[\n"), yaml::SYNTAX);
}

fn void empty_stream() @test => @pool()
{
	foreach (s : (String[]){ "", "# nothing\n", "---\n" }) assert(yaml::tparse(s)!!.is_null());
	test::eq(yaml::tparse_all("")!!.get_len(), 0);
	test::eq(yaml::tparse_all("---\n")!!.get_len(), 1);
}

fn void alias_copies() @test => @pool()
{
	Object* data = yaml::parse(mem, "a: &x {k: [1, 2]}\nb: *x\n")!!;
	test::eq(yaml::get(data, "b.k.1")!!.i, 2);
	assert(yaml::get(data, "a")!! != yaml::get(data, "b")!!, "an alias must be a copy");
	assert(yaml::get(data, "a.k")!! != yaml::get(data, "b.k")!!);
	data.free();   // no double free
}

fn void alias_after_duplicate_key() @test => @pool()
{
	// the anchored node is replaced (and freed) by the duplicate key; the alias still works
	Object* data = yaml::parse(mem, "a: &x [1]\na: 2\nb: *x\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "b.0")!!.i, 1);
	test::eq(yaml::get(data, "a")!!.i, 2);
}

fn void undefined_alias() @test => @pool()
{
	test::@error(yaml::parse(mem, "a: *x\n"), yaml::SYNTAX);
	test::@error(yaml::parse(mem, "&x [*x]\n"), yaml::SYNTAX);
}

fn void error_position() @test => @pool()
{
	YamlParseError error;
	test::@error(yaml::parse(mem, "k: v\na: \"x\\q\"\nz: 1\n", &error), yaml::SYNTAX);
	assert(error.code == yaml::SYNTAX);
	test::eq(error.line, 2L);
	test::eq(error.column, 6L);
	test::eq((String)error.snippet[:error.snippet_len], "a: \"x\\q\"");
	test::eq(error.caret_offset, 5L);
}

fn void every_fault_has_a_position() @test => @pool()
{
	String[*] inputs = { "\"a", "a: \x01", "!!int x", "a: *x", "[[[[", "%YAML 2.0\n---\n" };
	fault[*] faults = {
		yaml::SYNTAX, yaml::INVALID_UTF8, yaml::INVALID_VALUE,
		yaml::SYNTAX, yaml::SYNTAX, yaml::SYNTAX
	};
	foreach (i, input : inputs)
	{
		YamlParseError error;
		test::@error(yaml::parse(mem, input, &error), faults[i]);
		assert(error.code == faults[i] && error.line > 0 && error.column > 0,
			"no position for %s", input);
	}
}

fn void error_report_format() @test => @pool()
{
	test::eq(test_util::error_report("k: v\na: \"x\\q\"\nz: 1\n"),
		"YAML ERROR -- Line 2, Col 6: yaml::SYNTAX\na: \"x\\q\"\n     ^\n");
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
	test::@error(yaml::parse(&allocators::LIBC_ALLOCATOR, yaml), yaml::LIMIT_EXCEEDED);
}

fn void nesting_limit() @test => @pool()
{
	DString deep = dstring::temp();
	deep.append_repeat('[', 600);
	deep.append_repeat(']', 600);
	test::@error(yaml::parse(mem, deep.str_view()), yaml::LIMIT_EXCEEDED);
	DString ok = dstring::temp();
	ok.append_repeat('[', yaml::MAX_DEPTH);
	ok.append_repeat(']', yaml::MAX_DEPTH);
	Object* data = yaml::parse(mem, ok.str_view())!!;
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
			test::@error(yaml::parse(mem, s.str_view()), yaml::LIMIT_EXCEEDED);
		}
		else
		{
			Object* data = yaml::parse(mem, s.str_view())!!;   // 100 + 100 levels fit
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
	Object* data = yaml::parse(&tracker, s.str_view())!!;
	defer data.free();
	// 10 000 scalars: a copy per enclosing anchor would be 200 times as many allocations
	assert(tracker.total_allocation_count() < 100_000, "nested anchors must not be copied");
	DString path = dstring::temp();
	for (int i = 0; i < 200; i++) path.append(i ? ".0" : "0");
	test::eq(yaml::get(data, path.str_view())!!.s, "x");
}

// An anchored key and an anchored replaced value can still be aliased
fn void anchors_outside_the_tree() @test => @pool()
{
	Object* data = yaml::parse(mem, "&k a: 1\nb: *k\nc: &v [1]\nc: 2\nd: *v\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "b")!!.s, "a");
	test::eq(yaml::get(data, "c")!!.i, 2);
	test::eq(yaml::get(data, "d.0")!!.i, 1);
}

// An array index is plain digits
fn void index_segments() @test => @pool()
{
	Object* data = yaml::parse(mem, "a: [x, y, z]\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "a.1")!!.s, "y");
	foreach (path : (String[]){ "a.0x1", "a.+1", "a. 1", "a.", "a.-1", "a.3" })
	{
		test::@error(yaml::get(data, path), NOT_FOUND);
	}
}

fn void load_stream() @test => @pool()
{
	ByteReader reader;
	reader.init("a: 1\n");
	Object* one = yaml::load(mem, &reader)!!;
	defer one.free();
	test::eq(yaml::get(one, "a")!!.i, 1);
	reader.init("1\n---\n2\n");
	Object* all = yaml::load_all(mem, &reader)!!;
	defer all.free();
	test::eq(all.get_len(), 2);
	reader.init("a: [1\n");
	YamlParseError error;
	test::@error(yaml::load(mem, &reader, &error), yaml::SYNTAX);
	test::eq(error.line, 2L);
}

// The tree on tmem lives as long as the caller's @pool, not only as long as the call
fn void tmem_trees() @test => @pool()
{
	ByteReader reader;
	reader.init("k: from a stream\n");
	Object* parsed = yaml::tparse("k: from a string\n")!!;
	Object* loaded = yaml::tload(&reader)!!;
	reader.init("x\n---\ny\n");
	Object* all = yaml::tload_all(&reader)!!;
	@pool()
	{
		for (int i = 0; i < 100; i++) string::tformat("overwrite %d", i);
	};
	test::eq(yaml::get(parsed, "k")!!.s, "from a string");
	test::eq(yaml::get(loaded, "k")!!.s, "from a stream");
	test::eq(yaml::get(all, "1")!!.s, "y");
	test::@error(yaml::tparse("k: ["), yaml::SYNTAX);
}
