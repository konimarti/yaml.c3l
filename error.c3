module yaml;

faultdef
	<* The input is not valid YAML: grammar, indentation, an undefined alias or tag handle, ... *>
	SYNTAX,
	<* Invalid UTF-8, or a character YAML does not allow. *>
	INVALID_UTF8,
	<* A value does not match its tag, e.g. `!!int x`. *>
	INVALID_VALUE,
	<* The input is nested too deeply, or aliases or collection keys expand too far. *>
	LIMIT_EXCEEDED,
	<* `parse` or `load` found a second document. *>
	MULTIPLE_DOCUMENTS;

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
