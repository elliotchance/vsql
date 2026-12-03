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

def run(chunks):
    pid, fd = pty.fork()
    if pid == 0:
        os.environ['TERM'] = 'xterm'
        # These checks are for the lines and the cursor, so the output has no
        # colors.
        os.environ['NO_COLOR'] = '1'
        os.execv(sys.argv[1], [sys.argv[1], 'cli'])

    # readline needs the width of the terminal.
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 100, 0, 0))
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
print('OK')
EOF
