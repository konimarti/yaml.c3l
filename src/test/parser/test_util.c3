// Helpers shared by the parser tests.
module yaml::test_util;

import std::collections::object;
import std::io;
import yaml @public;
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

// What yamlv -j prints for `yaml`: one line of JSON per document (in tmem).
fn String? json(String yaml)
{
	Object* docs = yaml::tparse_all(yaml)!;
	DString out = dstring::temp();
	for (sz i = 0; i < docs.get_len(); i++) out.appendf("%s\n", (Json){ docs.get_at(i) });
	return out.str_view();
}

// What yamlv prints for the error in `yaml`.
fn String error_report(String yaml)
{
	YamlParseError error;
	if (try yaml::tparse_all(yaml, &error)) return "";
	return yamlv::format_error(error);
}
