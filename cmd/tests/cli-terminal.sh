#!/bin/sh

# vsql cli in a terminal, run in a pseudo-terminal with Python. Windows doesn't
# use readline (and has no pty module), so it's skipped there, and where there
# is no python3.
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) echo "skipped on Windows"; exit 0 ;;
esac
if ! command -v python3 > /dev/null; then
  echo "skipped without python3"
  exit 0
fi

set -e

python3 - "$VSQL" <<'EOF'
import fcntl, os, pty, select, struct, sys, termios, time

def check(ok, message, out):
    if not ok:
        print(repr(out))
        sys.exit(message)

def run(chunks, columns=100):
    pid, fd = pty.fork()
    if pid == 0:
        os.environ['TERM'] = 'xterm'
        # These checks are for the lines and the cursor, so the output has no
        # colors.
        os.environ['NO_COLOR'] = '1'
        os.execv(sys.argv[1], [sys.argv[1], 'cli'])

    # readline needs the width of the terminal.
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', 24, columns, 0, 0))
    out = b''

    def read(seconds):
        nonlocal out
        end = time.time() + seconds
        while time.time() < end:
            if select.select([fd], [], [], 0.05)[0]:
                try:
                    data = os.read(fd, 65536)
                except OSError:
                    return
                if not data:
                    return
                out += data

    read(2)
    # Each chunk is written at once, like a paste, and then output is read for
    # the number of seconds after it.
    for chunk, seconds in chunks:
        os.write(fd, chunk.encode())
        read(seconds)
    os.write(fd, b'exit\r')
    read(2)
    os.waitpid(pid, 0)
    return out.decode()

# A pasted line that is wider than the terminal, and lines after it. The prompt
# of the next line must not move up into the line before it.
out = run([('SELECT 1 AS ' + 'a' * 100 + ',\r2 AS b,\r3 AS c;\r', 2)])
check('AAAAAAAAAA' in out, 'no result', out)
check('   -> \x1b[1A' not in out, 'the continuation prompt moved up', out)

# The rest of a paste that arrives while a statement runs isn't echoed by the
# terminal, it's shown by readline after the statement.
out = run([('WITH RECURSIVE t (n) AS (VALUES 1 UNION ALL SELECT n + 1 FROM t '
            'WHERE n < 100000) SELECT COUNT(*) AS c FROM t;\rSELECT 1\r', 0.3),
           ('AS x;\r', 5)])
check('\r\n100000\r\n' in out, 'no result', out)
check('AS x;' not in out[:out.index('\r\n100000\r\n')], 'the paste was echoed',
      out)
# A table that is wider than the terminal is shown in numbered bands of
# columns, with a divider between the rows.
out = run([("SELECT 1 AS id, REPEAT('a', 40) AS a, REPEAT('b', 40) AS b, "
            "REPEAT('c', 30) AS c;\r", 2)])
check('\r\n1 | ID | A' + ' ' * 39 + ' | B\r\n2 | C\r\n--+' + '-' * 89 + '\r\n'
      in out, 'no band header', out)
check('\r\n1 |  1 | ' + 'a' * 40 + ' | ' + 'b' * 40 + '\r\n2 | ' + 'c' * 30 +
      '\r\n' in out, 'no band row', out)

# A column that is wider than the terminal on its own is wrapped in its band.
out = run([("SELECT 1 AS id, REPEAT('x', 250) AS x;\r", 2)])
check('\r\n1 |  1\r\n2 | ' + 'x' * 96 + '\r\n  | ' + 'x' * 96 + '\r\n  | ' +
      'x' * 58 + '\r\n' in out, 'the wide column was not wrapped', out)

# A table with one column has no bands, but its values are wrapped.
out = run([("SELECT REPEAT('y', 100) AS y;\r", 2)], 40)
check('\r\n' + 'y' * 40 + '\r\n' + 'y' * 40 + '\r\n' + 'y' * 20 + '\r\n'
      in out, 'the column was not wrapped', out)

# A character that isn't ASCII is wrapped by the columns that it uses: an
# accent that combines with the letter before it uses none, and a wide
# character uses two.
out = run([("SELECT REPEAT(U&'x\\0301', 50) AS x;\r", 2)], 40)
x = 'x\u0301'
check('\r\n' + x * 40 + '\r\n' + x * 10 + '\r\n' in out,
      'the combining accents were not wrapped', out)
out = run([("SELECT 'a' || REPEAT(U&'\\6F22', 30) AS w;\r", 2)], 40)
check('\r\na' + '\u6f22' * 19 + '\r\n' + '\u6f22' * 11 + '\r\n' in out,
      'the wide characters were not wrapped', out)

print('OK')
EOF
