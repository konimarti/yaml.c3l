// Events, their marks and styles, and the faults of the scanner and parser.
module yaml::parser @private;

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

struct Event
{
	EventType   type;
	ScalarStyle style;
	bool        explicit;
	String      anchor;
	String      tag;
	String      value;
	Mark        start;
}
