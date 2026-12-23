// Regression tests for the JSON output and the path lookup.
module yaml::output_test;

import std::collections::object;
import std::io;
import yaml;
import yaml::test_util;

// A float stays a float in JSON (before: 1.0, 5. and 1e3 were printed as 1, 5 and 1000)
fn void json_keeps_floats() @test => @pool()
{
	test::eq(test_util::json("[1.0, 5., 1e3, !!float 2, 1.5, 1e300, 1e-7, -0.0, 12]")!!,
		"[1.0,5.0,1000.0,2.0,1.5,1e+300,1e-07,-0.0,12]\n");
}

// Empty path segments and array indexes with a leading zero are NOT_FOUND (before: "a."
// returned the value of the key "" or of the null key, and "a.b.01" was index 1)
fn void path_segments() @test => @pool()
{
	Object* data = yaml::parse(mem, "a: {b: [10, 20], '': e, '01': z, 'x.y': 1}\n~: n\n")!!;
	defer data.free();
	test::eq(yaml::get(data, "a.b.0")!!.i, 10);
	test::eq(yaml::get(data, "a.b.1")!!.i, 20);
	test::eq(yaml::get(data, "a.01")!!.s, "z");   // a map key, not an index
	foreach (path : (String[]){ "a.", "a..b", ".a", ".", "a.b.01", "a.b.00", "a.x.y" })
	{
		test::@error(yaml::get(data, path), NOT_FOUND);
	}
	assert(yaml::get(data, "")!!.has_key("a"), "the empty path is the whole document");
}
