// Events, their marks and styles.
module yaml::parser @private;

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
