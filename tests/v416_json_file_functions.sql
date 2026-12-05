-- # READ_JSON_FILE and WRITE_JSON_FILE are file functions (V416) for JSON
-- # values. READ_JSON_FILE(path) is JSON(READ_FILE(path)), and
-- # WRITE_JSON_FILE(path, content) writes the JSON text of the JSON value.

-- # WRITE_JSON_FILE returns the number of octets that it wrote, and
-- # READ_JSON_FILE reads the same JSON value again.
/* fs_read_write data/ */
/* types */
VALUES WRITE_JSON_FILE('/data/a.json', JSON('{"name": "vsql", "tags": ["sql", "v"], "n": 1.5}'));
VALUES READ_FILE('/data/a.json');
VALUES READ_JSON_FILE('/data/a.json');
VALUES JSON_QUERY(READ_JSON_FILE('/data/a.json'), 'lax $.tags[1]' RETURNING JSON);
-- COL1: 42 (BIGINT)
-- COL1: {"name":"vsql","tags":["sql","v"],"n":1.5} (CHARACTER VARYING)
-- COL1: {"name":"vsql","tags":["sql","v"],"n":1.5} (JSON)
-- COL1: "v" (JSON)

-- # READ_JSON_FILE can be the input of the SQL/JSON functions.
/* fs_read_write data/ */
VALUES WRITE_FILE('/data/a.json', '[{"id": 1, "name": "a"}, {"id": 2, "name": "b"}]');
VALUES JSON_VALUE(READ_JSON_FILE('/data/a.json'), 'lax $[1].name');
VALUES JSON_EXISTS(READ_JSON_FILE('/data/a.json'), 'lax $[2]');
-- COL1: 48
-- COL1: b
-- COL1: FALSE

-- # Every JSON value can be written, also a scalar. Text in UTF-8 is
-- # counted in octets.
/* fs_read_write data/ */
VALUES WRITE_JSON_FILE('/data/a.json', JSON('"é"'));
VALUES READ_JSON_FILE('/data/a.json');
VALUES WRITE_JSON_FILE('/data/a.json', JSON('null'));
VALUES READ_JSON_FILE('/data/a.json');
VALUES WRITE_JSON_FILE('/data/a.json', JSON_OBJECT('a' VALUE 1 RETURNING JSON));
VALUES READ_FILE('/data/a.json');
-- COL1: 4
-- COL1: "é"
-- COL1: 4
-- COL1: null
-- COL1: 7
-- COL1: {"a":1}

-- # The content must be a JSON value. A character string isn't cast to JSON.
/* fs_read_write data/ */
VALUES WRITE_JSON_FILE(CAST('/data/a.json' AS VARCHAR(20)), CAST('{}' AS VARCHAR(20)));
-- error 42883: function does not exist: WRITE_JSON_FILE(CHARACTER VARYING(20), CHARACTER VARYING(20))

-- # A file that isn't JSON text is a 22032 error, and an empty file isn't JSON
-- # text either.
/* fs_read_write data/ */
VALUES WRITE_FILE('/data/a.json', '{"a": ');
VALUES READ_JSON_FILE('/data/a.json');
VALUES WRITE_FILE('/data/a.json', '');
VALUES READ_JSON_FILE('/data/a.json');
-- COL1: 6
-- error 22032: invalid JSON text: expected a JSON value at position 7
-- COL1: 0
-- error 22032: invalid JSON text: expected a JSON value at position 1

-- # READ_JSON_FILE has the same errors as READ_FILE, and WRITE_JSON_FILE has
-- # the same errors as WRITE_FILE.
/* fs_read_only r/ */
/* fs_write_only w/ */
VALUES READ_JSON_FILE('/r/missing.json');
VALUES READ_JSON_FILE('/r');
VALUES READ_JSON_FILE('/w/a.json');
VALUES WRITE_JSON_FILE('/r/a.json', JSON('1'));
VALUES WRITE_JSON_FILE('/w/a.json', JSON('1'));
VALUES WRITE_JSON_FILE('/w/x/a.json', JSON('1'));
VALUES WRITE_JSON_FILE('/w', JSON('1'));
VALUES READ_JSON_FILE('/w/a.json');
-- error 58P01: file does not exist: /r/missing.json
-- error 22023: invalid parameter value: /r is a directory
-- error 58P01: file does not exist: /w/a.json
-- error 42501: insufficient privilege: /r/a.json is read-only
-- COL1: 1
-- error 58P01: file does not exist: /w/x/a.json
-- error 22023: invalid parameter value: /w is a directory
-- error 42501: insufficient privilege: /w/a.json is write-only

-- # A NULL argument is NULL, and doesn't change anything.
/* fs_read_write data/ */
VALUES READ_JSON_FILE(CAST(NULL AS VARCHAR(20)));
VALUES WRITE_JSON_FILE('/data/a.json', JSON(CAST(NULL AS VARCHAR(20))));
VALUES FILE_EXISTS('/data/a.json');
-- COL1: NULL
-- COL1: NULL
-- COL1: FALSE

/* flags */
/* fs_read_write data/ */
VALUES WRITE_JSON_FILE('/data/a.json', JSON('1'));
VALUES READ_JSON_FILE('/data/a.json');
-- #flags F641, F661, T801, V416-12
-- COL1: 1
-- #flags F641, F661, V416-11
-- COL1: 1
