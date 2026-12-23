module yaml;

<* Bytes of the offending line kept in YamlParseError.snippet. *>
const YAML_ERROR_LEN = 120;

<* Where parsing failed. Line and column count from 1, the column in bytes. *>
struct YamlParseError
{
	fault code;
	sz line;
	sz column;
	char[YAML_ERROR_LEN] snippet;
	sz snippet_len;
	sz caret_offset;
}
