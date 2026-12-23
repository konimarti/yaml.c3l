module yaml::schema_test;

import std::collections::object;
import std::io;
import yaml;
import yaml::test_util;

fn void core_ints() @test => @pool()
{
	test::eq(test_util::json("[0o17, 0x1F, -12, +3, 0]")!!, "[15,31,-12,3,0]\n");
}

fn void core_floats() @test => @pool()
{
	test::eq(test_util::json("[1e3, .5, 1., -2.5E-1, 0.1]")!!, "[1000.0,0.5,1.0,-0.25,0.1]\n");
	Object* data = yaml::parse(mem, "[-.Inf, .inf, .nan, .NaN]")!!;
	defer data.free();
	test::eq(yaml::get(data, "0")!!.f, -double::inf);
	test::eq(yaml::get(data, "1")!!.f, double::inf);
	double nan = yaml::get(data, "2")!!.f;
	assert(nan != nan);
	test::eq(test_util::json("[-.Inf, .nan]")!!, "[null,null]\n");   // no JSON form
}

fn void core_null_and_bool() @test => @pool()
{
	test::eq(test_util::json("[~, null, Null, NULL, true, True, FALSE]")!!,
		"[null,null,null,null,true,true,false]\n");
	test::eq(test_util::json("a:\nb: ''\n")!!.len, `{"a":null,"b":""}`.len + 1);
	test::eq(test_util::json("")!!, "");
	test::eq(test_util::json("---\n")!!, "null\n");
}

fn void not_resolved() @test => @pool()
{
	// quoted, block and tagged scalars stay strings, and so does anything that only looks like a number
	test::eq(test_util::json(
		"- \"1\"\n- '2'\n- !!str 1\n- !foo 3\n- 0o8\n- 1x\n- yes\n- |\n  4\n")!!,
		`["1","2","1","3","0o8","1x","yes","4\n"]` "\n");
}

fn void forced_types() @test => @pool()
{
	test::eq(test_util::json(`[!!float 1, !!int "7", !!null "", !!bool "true", !!str ~]`)!!,
		"[1.0,7,null,true,\"~\"]\n");
	Object* data = yaml::parse(mem, "!!float 1")!!;
	defer data.free();
	assert(yaml::get(data, "")!!.is_float());
}

fn void tag_mismatch() @test => @pool()
{
	test::@error(test_util::json("!!int x"), yaml::INVALID_VALUE);
	test::@error(test_util::json("!!bool 1"), yaml::INVALID_VALUE);
	test::@error(test_util::json("!!null a"), yaml::INVALID_VALUE);
}

fn void int_overflow_is_float() @test => @pool()
{
	test::eq(test_util::json("123456789012345678901234567890123456789012")!!,
		"1.2345678901234568e+41\n");
}

fn void keys() @test => @pool()
{
	test::eq(test_util::json("1: a")!!, `{"1":"a"}` "\n");
	test::eq(test_util::json("[a]: b")!!, `{"[\"a\"]":"b"}` "\n");
	test::eq(test_util::json("~: c")!!, `{"":"c"}` "\n");
	test::eq(test_util::json("a: 1\na: 2\n")!!, `{"a":2}` "\n");   // last wins
}

fn void json_string_escapes() @test => @pool()
{
	test::eq(test_util::json(`"q\" b\\ n\n t\t c\x01 é"`)!!,
		`"q\" b\\ n\n t\t c\u0001 é"` "\n");
}

// Doubles near DBL_MAX print (the %.15g text does not read back)
fn void largest_floats() @test => @pool()
{
	test::eq(test_util::json("[1.7976931348623157e308, -1.7976931348623157e308]")!!,
		"[1.7976931348623157e+308,-1.7976931348623157e+308]\n");
}

// Floats out of range are ±inf, not an error
fn void float_out_of_range() @test => @pool()
{
	Object* data = yaml::parse(mem, "a: 1e400\nb: !!float -1e400\nc: 1"
		"00000000000000000000000000000000000000000000000000"
		"00000000000000000000000000000000000000000000000000"
		"00000000000000000000000000000000000000000000000000"
		"00000000000000000000000000000000000000000000000000"
		"00000000000000000000000000000000000000000000000000"
		"00000000000000000000000000000000000000000000000000"
		"0000000000\nd: 1e-400\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "a")!!.f, double::inf);
	test::eq(yaml::get(data, "b")!!.f, -double::inf);
	test::eq(yaml::get(data, "c")!!.f, double::inf);
	test::eq(yaml::get(data, "d")!!.f, 0.0);
	test::eq(test_util::json("a: 1e400")!!, `{"a":null}` "\n");
}
