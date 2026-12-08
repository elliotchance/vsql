-- # IP_TO_BINARY, BINARY_TO_IP, IP_IN_RANGE, IS_IPV4 and IS_IPV6 are vsql
-- # extensions (V417-01 to V417-05) that convert an IPv4 or IPv6 address to
-- # and from 4 or 16 octets, and test if an address is in a CIDR range.

-- # IPv4 is 4 octets.
/* types */
VALUES IP_TO_BINARY('192.168.1.10');
-- COL1: C0A8010A (BINARY VARYING(16))

/* types */
VALUES BINARY_TO_IP(X'C0A8010A');
-- COL1: 192.168.1.10 (CHARACTER VARYING(39))

VALUES ROW(IP_TO_BINARY('0.0.0.0'), IP_TO_BINARY('255.255.255.255'), BINARY_TO_IP(X'00000000'), BINARY_TO_IP(X'FFFFFFFF'));
-- COL1: 00000000 COL2: FFFFFFFF COL3: 0.0.0.0 COL4: 255.255.255.255

-- # IPv6 is 16 octets.
/* types */
VALUES IP_TO_BINARY('2001:db8::1');
-- COL1: 20010DB8000000000000000000000001 (BINARY VARYING(16))

VALUES ROW(IP_TO_BINARY('::'), IP_TO_BINARY('::1'), IP_TO_BINARY('1::'));
-- COL1: 00000000000000000000000000000000 COL2: 00000000000000000000000000000001 COL3: 00010000000000000000000000000000

VALUES IP_TO_BINARY('FFFF:ffff:FfFf:0:0:0:abcd:EF01');
-- COL1: FFFFFFFFFFFF000000000000ABCDEF01

-- # "::" can be one group of zeros, and an IPv4 address can be at the end.
VALUES ROW(IP_TO_BINARY('1:2:3:4:5:6:7::'), IP_TO_BINARY('::2:3:4:5:6:7:8'), IP_TO_BINARY('1:2:3::5:6:7:8'));
-- COL1: 00010002000300040005000600070000 COL2: 00000002000300040005000600070008 COL3: 00010002000300000005000600070008

VALUES ROW(IP_TO_BINARY('::ffff:1.2.3.4'), IP_TO_BINARY('1:2:3:4:5:6:1.2.3.4'), IP_TO_BINARY('64:ff9b::192.0.2.33'));
-- COL1: 00000000000000000000FFFF01020304 COL2: 00010002000300040005000601020304 COL3: 0064FF9B0000000000000000C0000221

-- # BINARY_TO_IP writes the canonical form of RFC 5952: lower case, no leading
-- # zeros, and the longest run of two or more groups of zeros is "::". When
-- # two runs are the same length, it's the first.
VALUES BINARY_TO_IP(IP_TO_BINARY('2001:0db8:0:0:0:0:0:1'));
-- COL1: 2001:db8::1

VALUES ROW(BINARY_TO_IP(IP_TO_BINARY('0:0:0:0:0:0:0:0')), BINARY_TO_IP(IP_TO_BINARY('0:0:0:0:0:0:0:1')), BINARY_TO_IP(IP_TO_BINARY('1:0:0:0:0:0:0:0')));
-- COL1: :: COL2: ::1 COL3: 1::

VALUES ROW(BINARY_TO_IP(IP_TO_BINARY('2001:db8:0:1:1:1:1:1')), BINARY_TO_IP(IP_TO_BINARY('2001:0:0:1:0:0:0:1')), BINARY_TO_IP(IP_TO_BINARY('2001:db8:0:0:1:0:0:1')));
-- COL1: 2001:db8:0:1:1:1:1:1 COL2: 2001:0:0:1::1 COL3: 2001:db8::1:0:0:1

VALUES ROW(BINARY_TO_IP(IP_TO_BINARY('2001:DB8:AAAA:BBBB:CCCC:DDDD:EEEE:00FF')), BINARY_TO_IP(IP_TO_BINARY('1:2:3:4:5:6:1.2.3.4')));
-- COL1: 2001:db8:aaaa:bbbb:cccc:dddd:eeee:ff COL2: 1:2:3:4:5:6:102:304

-- # An IPv4-mapped address stays 16 octets, and ends with its IPv4 address.
VALUES ROW(BINARY_TO_IP(IP_TO_BINARY('::FFFF:C000:0280')), BINARY_TO_IP(IP_TO_BINARY('::ffff:255.255.255.255')), BINARY_TO_IP(IP_TO_BINARY('::1.2.3.4')));
-- COL1: ::ffff:192.0.2.128 COL2: ::ffff:255.255.255.255 COL3: ::102:304

-- # Round trips through the canonical form.
CREATE TABLE t (ip VARCHAR(50));
INSERT INTO t VALUES ('10.0.0.1'), ('fe80::1'), ('2001:DB8::0:1'), ('::ffff:10.1.2.3'), ('0:0:0:0:0:ffff:a01:203');
SELECT ip, BINARY_TO_IP(IP_TO_BINARY(ip)) AS canonical, IP_TO_BINARY(BINARY_TO_IP(IP_TO_BINARY(ip))) = IP_TO_BINARY(ip) AS same FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 5
-- IP: 10.0.0.1 CANONICAL: 10.0.0.1 SAME: TRUE
-- IP: fe80::1 CANONICAL: fe80::1 SAME: TRUE
-- IP: 2001:DB8::0:1 CANONICAL: 2001:db8::1 SAME: TRUE
-- IP: ::ffff:10.1.2.3 CANONICAL: ::ffff:10.1.2.3 SAME: TRUE
-- IP: 0:0:0:0:0:ffff:a01:203 CANONICAL: ::ffff:10.1.2.3 SAME: TRUE

-- # Addresses of the same family sort in order.
CREATE TABLE t (ip VARBINARY(16));
INSERT INTO t VALUES (IP_TO_BINARY('10.0.0.2')), (IP_TO_BINARY('9.255.255.255')), (IP_TO_BINARY('10.0.0.10'));
SELECT BINARY_TO_IP(ip) AS addr FROM t ORDER BY ip;
-- msg: CREATE TABLE 1
-- msg: INSERT 3
-- ADDR: 9.255.255.255
-- ADDR: 10.0.0.2
-- ADDR: 10.0.0.10

-- # Text that isn't an address is an error. That includes an IPv4 octet with a
-- # leading zero, and an IPv6 zone ID.
VALUES IP_TO_BINARY('010.0.0.1');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('fe80::1%eth0');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('256.0.0.1');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1.2.3');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1.2.3.4.5');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1..3.4');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1.2.3.1000');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1.2.3.a');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY(' 1.2.3.4');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1:2:3:4:5:6:7');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1:2:3:4:5:6:7:8:9');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1:2:3:4:5:6:7:8::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1::2::3');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY(':::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY(':1::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1:');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('12345::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('g::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1.2.3.4::');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('::1.2.3.4:1');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('::01.2.3.4');
-- error 22018: invalid character value for cast

VALUES IP_TO_BINARY('1:2:3:4:5:6:7:1.2.3.4');
-- error 22018: invalid character value for cast

-- # A binary string that isn't 4 or 16 octets is an error.
VALUES BINARY_TO_IP(X'C0A801');
-- error 22018: invalid character value for cast

VALUES BINARY_TO_IP(X'');
-- error 22018: invalid character value for cast

VALUES BINARY_TO_IP(X'20010DB800000000000000000000000100');
-- error 22018: invalid character value for cast

-- # IP_IN_RANGE compares the first bits of an address with a CIDR range. The
-- # address can be text or octets.
/* types */
VALUES IP_IN_RANGE('192.168.1.10', '192.168.0.0/16');
-- COL1: TRUE (BOOLEAN)

VALUES ROW(IP_IN_RANGE('192.169.1.10', '192.168.0.0/16'), IP_IN_RANGE(IP_TO_BINARY('192.168.255.255'), '192.168.0.0/16'), IP_IN_RANGE(X'C0A90000', '192.168.0.0/16'));
-- COL1: FALSE COL2: TRUE COL3: FALSE

VALUES ROW(IP_IN_RANGE('2001:db8::1', '2001:db8::/32'), IP_IN_RANGE('2001:db9::1', '2001:db8::/32'), IP_IN_RANGE(IP_TO_BINARY('2001:db8:ffff::'), '2001:db8::/32'));
-- COL1: TRUE COL2: FALSE COL3: TRUE

-- # A prefix length that isn't a multiple of 8 compares part of an octet.
VALUES ROW(IP_IN_RANGE('10.0.0.127', '10.0.0.0/25'), IP_IN_RANGE('10.0.0.128', '10.0.0.0/25'), IP_IN_RANGE('172.31.255.255', '172.16.0.0/12'), IP_IN_RANGE('172.32.0.0', '172.16.0.0/12'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE

-- # /0 is every address of the family. /32 (IPv4) and /128 (IPv6) are one
-- # address.
VALUES ROW(IP_IN_RANGE('0.0.0.0', '0.0.0.0/0'), IP_IN_RANGE('255.255.255.255', '0.0.0.0/0'), IP_IN_RANGE('ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff', '::/0'));
-- COL1: TRUE COL2: TRUE COL3: TRUE

VALUES ROW(IP_IN_RANGE('10.1.2.3', '10.1.2.3/32'), IP_IN_RANGE('10.1.2.4', '10.1.2.3/32'), IP_IN_RANGE('::1', '::1/128'), IP_IN_RANGE('::2', '::1/128'), IP_IN_RANGE('::1', '::/127'), IP_IN_RANGE('::2', '::/127'));
-- COL1: TRUE COL2: FALSE COL3: TRUE COL4: FALSE COL5: TRUE COL6: FALSE

-- # The host bits of the range don't have to be zero.
VALUES ROW(IP_IN_RANGE('10.1.2.3', '10.9.9.9/8'), IP_IN_RANGE('11.1.2.3', '10.9.9.9/8'));
-- COL1: TRUE COL2: FALSE

-- # An address of the other family is FALSE, also for /0. An IPv4-mapped IPv6
-- # address isn't in an IPv4 range.
VALUES ROW(IP_IN_RANGE('10.0.0.1', '::/0'), IP_IN_RANGE('::1', '0.0.0.0/0'), IP_IN_RANGE('::ffff:10.0.0.1', '10.0.0.0/8'), IP_IN_RANGE('::ffff:10.0.0.1', '::ffff:10.0.0.0/104'));
-- COL1: FALSE COL2: FALSE COL3: FALSE COL4: TRUE

-- # An address that isn't valid is a 22018 error, and a range that isn't valid
-- # is a 22023 error.
VALUES IP_IN_RANGE('10.0.0.256', '10.0.0.0/8');
-- error 22018: invalid character value for cast

VALUES IP_IN_RANGE(X'0A0000', '10.0.0.0/8');
-- error 22018: invalid character value for cast

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/33');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/33' is not a CIDR range

VALUES IP_IN_RANGE('::1', '::/129');
-- error 22023: invalid parameter value: IP_IN_RANGE: '::/129' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0/8');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0/8' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/08');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/08' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/-8');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/-8' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/1000');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/1000' is not a CIDR range

VALUES IP_IN_RANGE('10.0.0.1', '10.0.0.0/8/8');
-- error 22023: invalid parameter value: IP_IN_RANGE: '10.0.0.0/8/8' is not a CIDR range

-- # IS_IPV4 and IS_IPV6 are never an error.
/* types */
VALUES IS_IPV4('192.168.1.10');
-- COL1: TRUE (BOOLEAN)

/* types */
VALUES IS_IPV6('192.168.1.10');
-- COL1: FALSE (BOOLEAN)

VALUES ROW(IS_IPV4('2001:db8::1'), IS_IPV4('010.0.0.1'), IS_IPV4('::ffff:1.2.3.4'), IS_IPV4('hello'), IS_IPV4(''));
-- COL1: FALSE COL2: FALSE COL3: FALSE COL4: FALSE COL5: FALSE

VALUES ROW(IS_IPV6('2001:db8::1'), IS_IPV6('::ffff:1.2.3.4'), IS_IPV6('fe80::1%eth0'), IS_IPV6('1::2::3'), IS_IPV6('hello'));
-- COL1: TRUE COL2: TRUE COL3: FALSE COL4: FALSE COL5: FALSE

-- # A NULL argument is NULL.
CREATE TABLE t (s VARCHAR(50), b VARBINARY(16));
INSERT INTO t VALUES (NULL, NULL);
SELECT IP_TO_BINARY(s), BINARY_TO_IP(b), IP_IN_RANGE(s, '10.0.0.0/8') IS NULL, IP_IN_RANGE(b, '10.0.0.0/8') IS NULL, IP_IN_RANGE('10.0.0.1', s) IS NULL, IS_IPV4(s) IS NULL, IS_IPV6(s) IS NULL FROM t;
-- msg: CREATE TABLE 1
-- msg: INSERT 1
-- COL1: NULL COL2: NULL COL3: TRUE COL4: TRUE COL5: TRUE COL6: TRUE COL7: TRUE

-- # The flagger.
/* flags */
VALUES ROW(BINARY_TO_IP(IP_TO_BINARY('10.0.0.1')), IP_IN_RANGE('10.0.0.1', '10.0.0.0/8'), IS_IPV4('10.0.0.1'), IS_IPV6('::1'));
-- #flags F641, F661, T051, V417-01, V417-02, V417-03, V417-04, V417-05
-- COL1: 10.0.0.1 COL2: TRUE COL3: TRUE COL4: TRUE
