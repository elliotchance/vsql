-- # SHOW OPTIMIZATIONS is a vsql extension (V016-01). It is the code and
-- # description of each query optimization (see VSQL.OPTIMIZATIONS).
/* extensions V016-01 */
/* flags */
SHOW OPTIMIZATIONS;
-- #flags V016-01
-- CODE: Q101 DESCRIPTION: Constant expressions.
-- CODE: Q101-01 DESCRIPTION: A constant number is calculated one time.
-- CODE: Q101-02 DESCRIPTION: A constant character string is calculated one time.
-- CODE: Q101-03 DESCRIPTION: A constant binary string is calculated one time.
-- CODE: Q101-04 DESCRIPTION: A constant datetime or interval is calculated one time.
-- CODE: Q101-05 DESCRIPTION: A constant condition is calculated one time.
-- CODE: Q101-06 DESCRIPTION: A CAST of a constant is calculated one time.
-- CODE: Q101-07 DESCRIPTION: A constant JSON value is calculated one time.
-- CODE: Q102 DESCRIPTION: Unused columns.
-- CODE: Q102-01 DESCRIPTION: A view or derived table does not calculate a column that the query does not use.
-- CODE: Q103 DESCRIPTION: Subqueries.
-- CODE: Q103-01 DESCRIPTION: A subquery without an outer reference is evaluated one time for each statement.
-- CODE: Q103-02 DESCRIPTION: A correlated EXISTS reads its rows one time for each statement, into a hash table.
-- CODE: Q201 DESCRIPTION: Primary key.
-- CODE: Q201-01 DESCRIPTION: Read only the rows in a range of the PRIMARY KEY.
-- CODE: Q202 DESCRIPTION: Index.
-- CODE: Q202-01 DESCRIPTION: Read only the rows in a range of an index.
-- CODE: Q203 DESCRIPTION: Covered conditions.
-- CODE: Q203-01 DESCRIPTION: A condition that the range of a key covers is not checked again.
-- CODE: Q204 DESCRIPTION: Early stop of a scan.
-- CODE: Q204-01 DESCRIPTION: FETCH FIRST stops the read of a table when it has its rows.
-- CODE: Q301 DESCRIPTION: Hash join.
-- CODE: Q301-01 DESCRIPTION: A join compares only the rows with the same hash value.
-- CODE: Q302 DESCRIPTION: Index join.
-- CODE: Q302-01 DESCRIPTION: A join finds the inner rows of each outer row by the PRIMARY KEY.
-- CODE: Q302-02 DESCRIPTION: A join finds the inner rows of each outer row by an index.
-- CODE: Q303 DESCRIPTION: Filter before a join.
-- CODE: Q303-01 DESCRIPTION: A condition of the WHERE that uses one table removes its rows before the join.
-- CODE: Q304 DESCRIPTION: Early stop of a join.
-- CODE: Q304-01 DESCRIPTION: FETCH FIRST stops a join when it has its rows.
-- CODE: Q401 DESCRIPTION: Key order.
-- CODE: Q401-01 DESCRIPTION: An ORDER BY uses the order of the PRIMARY KEY, without a sort.
-- CODE: Q401-02 DESCRIPTION: An ORDER BY uses the order of an index, without a sort.
-- CODE: Q501 DESCRIPTION: Kept plans.
-- CODE: Q501-01 DESCRIPTION: A query that runs again uses the plan that vsql kept.

-- # VSQL.OPTIMIZATIONS has the same rows (V603-02). A code without "-YY" is a
-- # group.
/* flags */
SELECT code, description FROM vsql.optimizations WHERE code LIKE 'Q3%' ORDER BY code;
-- #flags V603-02
-- CODE: Q301 DESCRIPTION: Hash join.
-- CODE: Q301-01 DESCRIPTION: A join compares only the rows with the same hash value.
-- CODE: Q302 DESCRIPTION: Index join.
-- CODE: Q302-01 DESCRIPTION: A join finds the inner rows of each outer row by the PRIMARY KEY.
-- CODE: Q302-02 DESCRIPTION: A join finds the inner rows of each outer row by an index.
-- CODE: Q303 DESCRIPTION: Filter before a join.
-- CODE: Q303-01 DESCRIPTION: A condition of the WHERE that uses one table removes its rows before the join.
-- CODE: Q304 DESCRIPTION: Early stop of a join.
-- CODE: Q304-01 DESCRIPTION: FETCH FIRST stops a join when it has its rows.
