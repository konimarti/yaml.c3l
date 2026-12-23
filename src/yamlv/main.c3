module yamlv;

import std::collections::object;
import std::io;
import std::os;
import yaml @public;
import yaml::parser @public;

const String USAGE =
	"yamlv: YAML parser\n\nUsage: yamlv [OPTIONS]\n\nOptions:\n  -e  "
	"Output event stream\n  -j  Output as JSON\n  -h  Show this help\n";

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
