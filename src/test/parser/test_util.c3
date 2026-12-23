// Helpers shared by the parser tests.
module yaml::test_util;

import std::io;
import yaml;
import yaml::parser @public;
import yamlv;

// The events of `yaml` as test.event lines joined by `sep`. `stream = false` leaves out
// +STR/-STR, `docs = false` also +DOC/-DOC.
fn String? events(String yaml, String sep = "\n", bool stream = true, bool docs = true)
{
	DString out = dstring::temp();
	Parser p;
	p.init(yaml);
	while (true)
	{
		Event e = p.next()!;
		bool skip = (!stream && (e.type == STREAM_START || e.type == STREAM_END))
			|| (!docs && (e.type == DOCUMENT_START || e.type == DOCUMENT_END));
		if (!skip)
		{
			if (out.len()) out.append(sep);
			out.appendf("%s", (SuiteEvent){ e });
		}
		if (e.type == STREAM_END) return out.str_view();
	}
}

// The value of the first scalar event of `yaml`.
fn String? scalar(String yaml)
{
	Parser p;
	p.init(yaml);
	while (true)
	{
		Event e = p.next()!;
		if (e.type == SCALAR) return e.value;
		if (e.type == STREAM_END) return NOT_FOUND~;
	}
}

// What yamlv prints for the error in `yaml`; `f` gets its fault.
fn String error_report(String yaml, fault* f = null)
{
	YamlParseError error;
	Yaml? data = yaml::from_string(yaml, mem, &error);
	if (try data)
	{
		data.free();
		return "";
	}
	if (f != null) *f = error.code;
	return yamlv::format_error(error);
}
