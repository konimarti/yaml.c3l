module yamlv;

import std::collections::object;
import std::io;
import std::os;
import yaml @public;
import yaml::parser @public;

const String USAGE =
	"yamlv: YAML parser\n\nUsage: yamlv [OPTIONS]\n\nOptions:\n  -e  "
	"Output event stream\n  -j  Output as JSON\n  -h  Show this help\n";

// An event as a line of the yaml-test-suite event format.
struct SuiteEvent (Printable)
{
	Event event;
}

fn sz? SuiteEvent.to_format(&self, Formatter* f) @dynamic
{
	Event* e = &self.event;
	const String[*] EVENT_NAMES = {
		"+STR", "-STR", "+DOC", "-DOC", "+MAP", "-MAP", "+SEQ",
		"-SEQ", "=VAL", "=ALI" };
	sz n = f.print(EVENT_NAMES[e.type.ordinal])!;
	switch (e.type)
	{
		case DOCUMENT_START: if (e.explicit) n += f.print(" ---")!;
		case DOCUMENT_END: if (e.explicit) n += f.print(" ...")!;
		case MAPPING_START: if (e.explicit) n += f.print(" {}")!;
		case SEQUENCE_START: if (e.explicit) n += f.print(" []")!;
		case ALIAS: return n + f.printf(" *%s", e.anchor)!;
		default: break;
	}
	if (e.anchor.len) n += f.printf(" &%s", e.anchor)!;
	if (e.tag.len) n += f.printf(" <%s>", e.tag)!;
	if (e.type != SCALAR) return n;
	n += f.print((String[]){ " :", " '", " \"", " |", " >" }[e.style.ordinal])!;
	foreach (c : e.value)
	{
		switch (c)
		{
			case '\\': n += f.print(`\\`)!;
			case '\0': n += f.print(`\0`)!;
			case '\b': n += f.print(`\b`)!;
			case '\t': n += f.print(`\t`)!;
			case '\n': n += f.print(`\n`)!;
			case '\r': n += f.print(`\r`)!;
			default: n += f.print_char(c)!;
		}
	}
	return n;
}

// The fault and position, the source line and a caret under the error. Control characters and
// invalid UTF-8 are shown as '?', so a rejected input cannot send escape sequences to the terminal.
fn String format_error(YamlParseError error)
{
	String line = (String)error.snippet[:error.snippet_len];
	DString shown = dstring::temp();
	sz caret;
	for (sz i = 0; i < line.len;)
	{
		if (i <= error.caret_offset) caret = conv::utf8_codepoints(shown.str_view());
		sz size = line.len - i;
		Char32? c = conv::utf8_to_char32(&line[i], &size);
		if (catch c) size = 1;
		if (try c && parser::is_printable(c) && c != '\n')
		{
			shown.append(line[i:size]);
		}
		else
		{
			shown.append_char('?');
		}
		i += size;
	}
	if (error.caret_offset >= line.len) caret = conv::utf8_codepoints(shown.str_view());
	return string::tformat("YAML ERROR -- Line %d, Col %d: %s\n%s\n%*s^\n",
		error.line, error.column, error.code, shown.str_view(), (int)caret, "");
}

// -e: print the events (also those before an error), -j: print JSON, none: validate.
// Errors are printed with their position to stderr; the exit code is 1 on error.
fn int main(String[] args)
{
	bool events;
	bool json;
	foreach (arg : args[1..])
	{
		switch (arg)
		{
			case "-h": io::printn(USAGE);
				return 0;
			case "-e": events = true;
			case "-j": json = true;
			default: io::eprintfn("unknown option: %s", arg);
				return 1;
		}
	}
	$if env::WIN32:
		win32::_setmode(0, 0x8000);   // _O_BINARY: no CRLF translation, no end of input at ^Z
		win32::_setmode(1, 0x8000);
	$endif
	@pool()
	{
		ByteWriter writer;
		if (catch err = io::copy_to(io::stdin(), writer.tinit()))
		{
			io::eprintfn("cannot read stdin: %s", err);
			return 1;
		}
		String input = writer.str_view();
		if (events)
		{
			Parser p;
			p.init(input);
			while (true)
			{
				Event? e = p.next();
				if (catch err = e)
				{
					io::eprint(format_error(p.scanner.capture_error(err)));
					return 1;
				}
				io::printn((SuiteEvent){ e });
				if (e.type == STREAM_END) return 0;
			}
		}
		YamlParseError error;
		Object*? docs = yaml::parse_all(mem, input, &error);
		if (catch docs)
		{
			io::eprint(format_error(error));
			return 1;
		}
		defer docs.free();
		if (json)
		{
			for (sz i = 0; i < docs.get_len(); i++)
			{
				io::printn((Json){ docs.get_at(i) });
			}
		}
		else
		{
			io::eprintn("\n  YAML is valid.");
		}
		return 0;
	};
}
