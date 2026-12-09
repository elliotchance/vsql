/* setup */
CREATE TABLE t (g INT, x VARCHAR(10), n INT);
INSERT INTO t (g, x, n) VALUES (1, 'a', 1), (1, 'b', 2), (2, 'c', 3), (2, NULL, 4);

-- # vsql calculates two aggregate functions one time when they are the same
-- # function of the same values, with the same options. Thus, a sort key of
-- # SELECT DISTINCT can be an aggregate function of the select list that is
-- # written in a different way (such as x and t.x).
/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY x);
-- warning 01003: null value eliminated in set function
-- COL1: a,b
-- COL1: c

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(DISTINCT t.x, ',' ON OVERFLOW TRUNCATE '~' WITH COUNT) WITHIN GROUP (ORDER BY t.n DESC NULLS FIRST) FILTER (WHERE t.n > 1) FROM t GROUP BY g ORDER BY LISTAGG(DISTINCT x, ',' ON OVERFLOW TRUNCATE '~' WITH COUNT) WITHIN GROUP (ORDER BY n DESC NULLS FIRST) FILTER (WHERE n > 1);
-- warning 01003: null value eliminated in set function
-- COL1: b
-- COL1: c

-- # NULLS FIRST is the default for ASC, so it is the same sort key.
/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY x ASC NULLS FIRST);
-- warning 01003: null value eliminated in set function
-- COL1: a,b
-- COL1: c

SELECT g, LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x), LISTAGG(x, ',') WITHIN GROUP (ORDER BY x) FROM t GROUP BY g ORDER BY g;
-- warning 01003: null value eliminated in set function
-- G: 1 COL2: a,b COL3: a,b
-- G: 2 COL2: c COL3: c

-- # A different option is a different aggregate function.
/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ';') WITHIN GROUP (ORDER BY x);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY x DESC);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY x NULLS LAST);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(DISTINCT x, ',') WITHIN GROUP (ORDER BY x);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY x) FILTER (WHERE n > 1);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',' ON OVERFLOW TRUNCATE WITH COUNT) WITHIN GROUP (ORDER BY x);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',' ON OVERFLOW TRUNCATE WITH COUNT) WITHIN GROUP (ORDER BY t.x) FROM t GROUP BY g ORDER BY LISTAGG(x, ',' ON OVERFLOW TRUNCATE WITHOUT COUNT) WITHIN GROUP (ORDER BY x);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

-- # JSON_ARRAYAGG and JSON_OBJECTAGG.
/* extensions V202-03 */
SELECT DISTINCT JSON_ARRAYAGG(t.n ORDER BY t.n DESC NULL ON NULL RETURNING VARCHAR(20)) FROM t GROUP BY g ORDER BY JSON_ARRAYAGG(n ORDER BY n DESC NULL ON NULL RETURNING VARCHAR(20));
-- COL1: [2,1]
-- COL1: [4,3]

/* extensions V202-03 */
SELECT DISTINCT JSON_ARRAYAGG(t.n ORDER BY t.n) FROM t GROUP BY g ORDER BY JSON_ARRAYAGG(n ORDER BY n DESC);
-- error 42P10: column N must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT JSON_ARRAYAGG(t.x) FROM t GROUP BY g ORDER BY JSON_ARRAYAGG(x NULL ON NULL);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT JSON_ARRAYAGG(t.n) FROM t GROUP BY g ORDER BY JSON_ARRAYAGG(n RETURNING VARCHAR(20));
-- error 42P10: column N must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT JSON_OBJECTAGG(t.x VALUE t.n WITH UNIQUE KEYS) FILTER (WHERE t.x IS NOT NULL) FROM t GROUP BY g ORDER BY JSON_OBJECTAGG(x VALUE n WITH UNIQUE KEYS) FILTER (WHERE x IS NOT NULL);
-- COL1: {"a":1,"b":2}
-- COL1: {"c":3}

/* extensions V202-03 */
SELECT DISTINCT JSON_OBJECTAGG(t.x VALUE t.n) FILTER (WHERE t.x IS NOT NULL) FROM t GROUP BY g ORDER BY JSON_OBJECTAGG(x VALUE n ABSENT ON NULL) FILTER (WHERE x IS NOT NULL);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

-- # Ordered set functions.
/* extensions V202-03 */
SELECT DISTINCT PERCENTILE_CONT(0) WITHIN GROUP (ORDER BY t.n) FROM t GROUP BY g ORDER BY PERCENTILE_CONT(0) WITHIN GROUP (ORDER BY n);
-- COL1: 1e0
-- COL1: 3e0

/* extensions V202-03 */
SELECT DISTINCT PERCENTILE_CONT(0) WITHIN GROUP (ORDER BY t.n) FROM t GROUP BY g ORDER BY PERCENTILE_CONT(1) WITHIN GROUP (ORDER BY n);
-- error 42P10: column N must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY t.n) FROM t GROUP BY g ORDER BY PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY n DESC);
-- error 42P10: column N must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT RANK(2) WITHIN GROUP (ORDER BY t.n) FROM t GROUP BY g ORDER BY RANK(2) WITHIN GROUP (ORDER BY n);
-- COL1: 1
-- COL1: 2

/* extensions V202-03 V405-01 */
SELECT DISTINCT MODE() WITHIN GROUP (ORDER BY t.n) FROM t GROUP BY g ORDER BY MODE() WITHIN GROUP (ORDER BY n);
-- COL1: 1
-- COL1: 3

-- # If vsql cannot compare a part, such as RANDOM(), the function is the same
-- # only when it has the same text.
/* extensions V202-03 */
SELECT DISTINCT LISTAGG(x, ',') WITHIN GROUP (ORDER BY RANDOM()) FROM t WHERE n = 1 GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY RANDOM());
-- COL1: a

/* extensions V202-03 */
SELECT DISTINCT LISTAGG(t.x, ',') WITHIN GROUP (ORDER BY RANDOM()) FROM t WHERE n = 1 GROUP BY g ORDER BY LISTAGG(x, ',') WITHIN GROUP (ORDER BY RANDOM());
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT

/* extensions V202-03 */
SELECT DISTINCT JSON_OBJECTAGG(t.x VALUE RANDOM() > 2) FROM t WHERE n = 1 GROUP BY g ORDER BY JSON_OBJECTAGG(x VALUE RANDOM() > 2);
-- error 42P10: column X must be in the select list to be used in ORDER BY with SELECT DISTINCT
