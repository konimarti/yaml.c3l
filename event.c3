// The public side of the event parser: events (one test.event line each), their marks, styles,
// the faults of the scanner and parser, and the limits.
module yaml::parser;

import std::io;

faultdef
	SYNTAX_ERROR,
	LIMIT_EXCEEDED,
	INVALID_CHARACTER,
	INVALID_INDENTATION,
	MISSING_COLON,
	INVALID_TAB,
	INVALID_ESCAPE,
	UNCLOSED_QUOTE,
	INVALID_BLOCK_HEADER,
	UNCLOSED_FLOW,
	INVALID_DIRECTIVE,
	UNDEFINED_TAG_HANDLE;

// Limits for untrusted input; exceeding one fails with LIMIT_EXCEEDED.
const int MAX_DEPTH = 256;              // nesting depth: flow collections in the scanner, the built tree
// (the scanner does O(flow depth) work per token: 3 MB at depth 500 take about 2 s)
// The others are budgets for one from_* call: all documents of the stream together.
const sz MAX_ALIAS_NODES = 1_000_000;        // nodes created by alias expansion
const sz MAX_ALIAS_BYTES = 64 * 1024 * 1024; // string and key bytes copied by alias expansion
const sz MAX_KEY_TEXT = 4 * 1024 * 1024;     // JSON text of the collection keys, plus:
const sz KEY_TEXT_PER_BYTE = 4;              // ... this much per input byte (valid keys grow ~1-4x)

struct Mark
{
	sz  pos;
	int line;
	int column;
}

enum EventType : char
{
	STREAM_START,
	STREAM_END,
	DOCUMENT_START,
	DOCUMENT_END,
	MAPPING_START,
	MAPPING_END,
	SEQUENCE_START,
	SEQUENCE_END,
	SCALAR,
	ALIAS
}

enum ScalarStyle : char
{
	PLAIN,
	SINGLE,
	DOUBLE,
	LITERAL,
	FOLDED
}

struct Event (Printable)
{
	EventType   type;
	ScalarStyle style;
	bool        explicit;
	String      anchor;
	String      tag;
	String      value;
	Mark        start;
}

fn sz? Event.to_format(&self, Formatter* f) @dynamic
{
	const String[*] EVENT_NAMES = {
		"+STR", "-STR", "+DOC", "-DOC", "+MAP", "-MAP", "+SEQ",
		"-SEQ", "=VAL", "=ALI"
	};
	sz n = f.print(EVENT_NAMES[self.type.ordinal])!;
	switch (self.type)
	{
		case DOCUMENT_START: if (self.explicit) n += f.print(" ---")!;
		case DOCUMENT_END: if (self.explicit) n += f.print(" ...")!;
		case MAPPING_START: if (self.explicit) n += f.print(" {}")!;
		case SEQUENCE_START: if (self.explicit) n += f.print(" []")!;
		case ALIAS: return n + f.printf(" *%s", self.anchor)!;
		default: break;
	}
	if (self.anchor.len) n += f.printf(" &%s", self.anchor)!;
	if (self.tag.len) n += f.printf(" <%s>", self.tag)!;
	if (self.type != SCALAR) return n;
	n += f.print((String[]){ " :", " '", " \"", " |", " >" }[self.style.ordinal])!;
	foreach (c : self.value)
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
