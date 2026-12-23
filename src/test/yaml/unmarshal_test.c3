// A parsed tree into a struct with object::unmarshal.
module yaml::unmarshal_test;

import std::collections::object;
import std::encoding;
import std::io;
import yaml;

enum Level
{
	LOW,
	MID,
	HIGH
}

struct Db
{
	String host;
	int[3] ports;
	Level level;
}

struct Config
{
	String name;
	bool on;
	double ratio;
	int retries;
	Db db;
	String[] tags;
	Db[] replicas;
}

struct Ints
{
	ichar a;
	short b;
	int c;
	long d;
	int128 e;
	char f;
	ushort g;
	uint h;
	ulong i;
	uint128 j;
	float k;
}

fn Object* parse(String s) => yaml::tparse(s)!!;

fn void scalars_and_nesting() @test => @pool()
{
	Object* y = parse(
		"name: app\non: true\nratio: 2\ndb:\n  host: h\n  ports: [1, 2]\n  level: "
		"HIGH\ntags: [a, b]\nreplicas:\n  - host: r1\n  - {host: r2, level: MID}\n");
	Config c = object::unmarshal{Config}(tmem, y)!!;
	test::eq(c.name, "app");
	assert(c.on);
	test::eq(c.ratio, 2.0);
	test::eq(c.db.host, "h");
	test::eq(c.db.ports, (int[3]){ 1, 2, 0 });
	assert(c.db.level == HIGH);
	test::eq(c.tags.len, 2);
	test::eq(c.tags[1], "b");
	test::eq(c.replicas.len, 2);
	test::eq(c.replicas[1].host, "r2");
	assert(c.replicas[1].level == MID);
}

fn void all_integer_types() @test => @pool()
{
	Object* y = parse(
		"a: -128\nb: -32768\nc: -2147483648\nd: -9223372036854775808\ne: "
		"-170141183460469231731687303715884105728\nf: 255\ng: "
		"65535\nh: 4294967295\ni: 18446744073709551615\nj: 5\nk: 1.5\n");
	Ints v = object::unmarshal{Ints}(tmem, y)!!;
	test::eq(v.a, -128);
	test::eq(v.b, -32768);
	test::eq(v.c, -2147483648);
	test::eq(v.d, -9223372036854775807 - 1);
	test::eq(v.f, 255);
	test::eq(v.g, 65535);
	test::eq(v.h, 4294967295);
	test::eq(v.i, 18446744073709551615);
	assert(v.j == (uint128)5);
	test::eq(v.k, 1.5f);
}

fn void defaults_and_unknown_keys() @test => @pool()
{
	Object* y = parse("name: x\nunknown: [1, {a: b}]\nretries: ~\n");
	Config c = object::unmarshal{Config}(tmem, y)!!;
	test::eq(c.name, "x");
	test::eq(c.retries, 0);        // missing and null keep the zero value
	test::eq(c.ratio, 0.0);
	test::eq(c.db.host, "");
	test::eq(c.tags.len, 0);
	Config empty = object::unmarshal{Config}(tmem, parse("{}\n"))!!;
	test::eq(empty.retries, 0);
	test::@error(object::unmarshal{Config}(tmem, parse("")), encoding::MALFORMED_DATA);   // a null document
}

// What the README says about numbers and fixed arrays
fn void casts_and_truncation() @test => @pool()
{
	Config c = object::unmarshal{Config}(tmem,
		parse("retries: 2.7\ndb: {ports: [1, 2, 3, 4]}\n"))!!;
	test::eq(c.retries, 2);
	test::eq(c.db.ports, (int[3]){ 1, 2, 3 });
	test::eq(object::unmarshal{Ints}(tmem, parse("f: 257\n"))!!.f, 1);
}

fn void type_errors() @test => @pool()
{
	String[] bad = {
		"name: 5\n", "on: yes please\n", "retries: x\n", "db: [1]\n", "db: {level: NOPE}\n",
		"db: {ports: [1, a]}\n", "tags: x\n", "tags: [a, 1]\n", "- a\n",
	};
	foreach (s : bad)
	{
		test::@error(object::unmarshal{Config}(tmem, parse(s)), encoding::MALFORMED_DATA);
	}
}

// Success: recursively_free releases everything; failure: nothing is left.
fn void no_leaks() @test => @pool()
{
	String good =
		"name: ''\ndb: {host: h, level: LOW}\ntags: "
		"[a, b]\nreplicas: [{host: r1}, {host: r2}]\n";
	TrackingAllocator t;
	t.init(mem);
	defer t.free();
	Object* y = yaml::parse(mem, good)!!;
	defer y.free();
	Config c = object::unmarshal{Config}(&t, y)!!;
	assert(t.allocation_count() > 0);   // without the free below, this is a leak
	object::recursively_free{Config}(&t, &c);
	test::eq(t.allocation_count(), 0);
	String[] bad = {
		"name: app\ndb: {host: h}\ntags: [a, b]\nreplicas: [{host: r1}, {host: 5}]\n",
		"name: app\ntags: [a, b, 3]\n",
		"name: app\ndb: {level: NOPE}\n",
		"name: app\nretries: x\n",
	};
	foreach (b : bad)
	{
		Object* yb = yaml::parse(mem, b)!!;
		defer yb.free();
		test::@error(object::unmarshal{Config}(&t, yb), encoding::MALFORMED_DATA);
		test::eq(t.allocation_count(), 0);
	}
}
