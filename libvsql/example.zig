// example.zig is libvsql/example.c written in Zig. It uses the SQL/CLI routines
// in libvsql from libvsql.zig, which "zig translate-c" makes from libvsql.h.
// Copy it into the folder of a release (which has libvsql.h in include/ and
// libvsql.so, or libvsql.dylib on macOS, in lib/), then build and run it with:
//
//   zig translate-c -lc include/libvsql.h > libvsql.zig
//   zig run example.zig -Llib -lvsql -lc -rpath lib
//
// Or, from the root of the repository, run "make zig-example".

const std = @import("std");
const c = @import("libvsql.zig");

// check turns a failed SQLRETURN into an error, after printing the SQLSTATE
// and message of its first diagnostic.
fn check(rc: c.SQLRETURN, handle_type: c.SQLSMALLINT, handle: c.SQLINTEGER) error{Sql}!void {
    if (rc == c.SQL_SUCCESS or rc == c.SQL_SUCCESS_WITH_INFO) {
        return;
    }

    var sqlstate: [6]u8 = @splat(0);
    var msg: [256]u8 = @splat(0);
    _ = c.SQLGetDiagRec(handle_type, handle, 1, &sqlstate, null, &msg, msg.len, null);
    std.debug.print("{s}: {s}\n", .{ std.mem.sliceTo(&sqlstate, 0), std.mem.sliceTo(&msg, 0) });
    return error.Sql;
}

// exec runs one SQL statement.
fn exec(stmt: c.SQLHSTMT, sql: [:0]const u8) error{Sql}!void {
    try check(c.SQLExecDirect(stmt, @constCast(sql.ptr), c.SQL_NTS), c.SQL_HANDLE_STMT, stmt);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer: std.Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout = &stdout_file_writer.interface;

    var env: c.SQLHENV = undefined;
    var dbc: c.SQLHDBC = undefined;
    var stmt: c.SQLHSTMT = undefined;

    std.Io.Dir.cwd().deleteFile(io, "test.vsql") catch {};

    // Each handle is freed (and the connection is closed) when main returns,
    // even after an error:
    try check(c.SQLAllocHandle(c.SQL_HANDLE_ENV, c.SQL_NULL_HANDLE, &env), c.SQL_HANDLE_ENV, env);
    defer _ = c.SQLFreeHandle(c.SQL_HANDLE_ENV, env);
    try check(c.SQLAllocHandle(c.SQL_HANDLE_DBC, env, &dbc), c.SQL_HANDLE_ENV, env);
    defer _ = c.SQLFreeHandle(c.SQL_HANDLE_DBC, dbc);
    try check(c.SQLConnect(dbc, @constCast("test.vsql"), c.SQL_NTS, null, 0, null, 0), c.SQL_HANDLE_DBC, dbc);
    defer _ = c.SQLDisconnect(dbc);
    try check(c.SQLAllocHandle(c.SQL_HANDLE_STMT, dbc, &stmt), c.SQL_HANDLE_DBC, dbc);
    defer _ = c.SQLFreeHandle(c.SQL_HANDLE_STMT, stmt);

    // All SQL commands use SQLExecDirect():
    try exec(stmt, "CREATE TABLE foo (x DOUBLE PRECISION)");
    try exec(stmt, "INSERT INTO foo (x) VALUES (1.23)");
    try exec(stmt, "INSERT INTO foo (x) VALUES (4.56)");

    // The changes are kept once the transaction is committed:
    try check(c.SQLEndTran(c.SQL_HANDLE_DBC, dbc, c.SQL_COMMIT), c.SQL_HANDLE_DBC, dbc);

    // Iterate through a result:
    try exec(stmt, "SELECT * FROM foo");
    while (true) {
        const rc = c.SQLFetch(stmt);
        if (rc == c.SQL_NO_DATA) {
            break;
        }
        try check(rc, c.SQL_HANDLE_STMT, stmt);

        var x: c.SQLDOUBLE = undefined;
        try check(c.SQLGetData(stmt, 1, c.SQL_DOUBLE, &x, 0, null), c.SQL_HANDLE_STMT, stmt);
        try stdout.print("{d}\n", .{x});
    }

    try check(c.SQLCloseCursor(stmt), c.SQL_HANDLE_STMT, stmt);
    try check(c.SQLEndTran(c.SQL_HANDLE_DBC, dbc, c.SQL_COMMIT), c.SQL_HANDLE_DBC, dbc);
    try stdout.flush();
}
