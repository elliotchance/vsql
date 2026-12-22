module libvsql

// ISO/IEC 9075-3:2003, 5.1, <CLI routine>
//
// This file contains read_integer and read_smallint, which read an argument
// that a CLI routine gets by reference. It also describes the form of the CLI
// routines in C.
//
// The routines are for C (Syntax Rule 1), and libvsql.h declares them. Each
// routine is a CLI function, which returns its return code as an SQLRETURN.
// It is not a CLI procedure with a ReturnCode argument (this is
// implementation-defined). Each routine is the by-value version, which C
// requires. Its name is "SQL" and then its generic name, such as
// SQLAllocHandle. The name is case sensitive (Syntax Rules 3, 5, 8, 9 and
// 12.a).
//
// The C types of the arguments are from Table 45 (Syntax Rules 13 and 14):
// SQLSMALLINT for a SMALLINT, SQLCHAR * for a CHARACTER(L) and SQLINTEGER for
// an INTEGER. Table 45 makes SQLINTEGER a C long, but it has 32 bits on all
// platforms (see libvsql.h). This is different from Syntax Rule 14.c.i.
//
// An argument with the data type ANY (such as the Value of SetStmtAttr) is a
// "void *" in C (Syntax Rule 14.c.iv). The routine gets the value by
// reference. Thus, the "void *" points to an INTEGER or SMALLINT, as it does
// when a routine (such as GetStmtAttr) returns the value.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.10, Communication between an SQL-agent and an
// SQL-server
// ISO/IEC 9075-1:2023, 4.10.1, Host languages

// read_integer reads an INTEGER passed by reference.
fn read_integer(value voidptr) !i64 {
	if value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	return i64(unsafe { *&SQLInteger(value) })
}

// read_smallint reads a SMALLINT passed by reference.
fn read_smallint(value voidptr) !i64 {
	if value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	return i64(unsafe { *&i16(value) })
}
