# time: clocks, civil time and its formatting

`stdlib/time.py`, on the platform doors in `lib/python/_time.x`. Each expected
output is a python3.14 run of the same program.  What a clock or a zone
answers differs by host and by moment, so those checks are of type and of
agreement between the functions; the calendar and the formatting are checked
on fixed instants in UTC.

### gmtime splits an instant into a struct_time of nine named fields

```python
(python-run "import time\nt = time.gmtime(0)\nprint(t)\nprint(str(t) == repr(t), type(t).__name__, len(t), isinstance(t, tuple))\nprint(t.tm_year, t[1], t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec, t.tm_wday, t.tm_yday, t.tm_isdst)\nprint(t.tm_zone, t.tm_gmtoff)\nprint(time.gmtime(1700000000))\nprint(time.gmtime(-1))\nprint(time.gmtime(951782400.9))\nprint(time.gmtime(4102444800)[:8], time.gmtime(-2208988800)[:8])\nprint(time.struct_time((1, 2, 3, 4, 5, 6, 0, 1, -1)) == (1, 2, 3, 4, 5, 6, 0, 1, -1))\ntry:\n    time.struct_time((1, 2, 3))\nexcept TypeError as e:\n    print(e)\ntry:\n    time.gmtime(\"soon\")\nexcept TypeError as e:\n    print(e)\n")
```
---
```output
time.struct_time(tm_year=1970, tm_mon=1, tm_mday=1, tm_hour=0, tm_min=0, tm_sec=0, tm_wday=3, tm_yday=1, tm_isdst=0)
True struct_time 9 True
1970 1 1 0 0 0 3 1 0
UTC 0
time.struct_time(tm_year=2023, tm_mon=11, tm_mday=14, tm_hour=22, tm_min=13, tm_sec=20, tm_wday=1, tm_yday=318, tm_isdst=0)
time.struct_time(tm_year=1969, tm_mon=12, tm_mday=31, tm_hour=23, tm_min=59, tm_sec=59, tm_wday=2, tm_yday=365, tm_isdst=0)
time.struct_time(tm_year=2000, tm_mon=2, tm_mday=29, tm_hour=0, tm_min=0, tm_sec=0, tm_wday=1, tm_yday=60, tm_isdst=0)
(2100, 1, 1, 0, 0, 0, 4, 1) (1900, 1, 1, 0, 0, 0, 0, 1)
True
time.struct_time() takes an at least 9-sequence (3-sequence given)
'str' object cannot be interpreted as an integer
```

### strftime and asctime format the fields, and refuse fields out of range

```python
(python-run "import time\nt = time.gmtime(1700000000)\nprint(time.strftime(\"%a %A %b %B %d %e %H %I %j %m %M %p %S %y %Y %%\", t))\nprint(time.strftime(\"%c|%x|%X|%F|%T|%D|%R|%r|%C|%u|%w|%h|%Z\", t))\nprint(repr(time.strftime(\"%n%t\", t)), time.strftime(\"\", t) == \"\", time.strftime(\"100%\", t), time.strftime(\"no directives\", t))\nfor s in (0, 1104537600, 1230768000, 1293753600, 1609459200, 1483142400, 1704067200):\n    print(time.strftime(\"%Y-%m-%d %a %j %U %W %V %G %g\", time.gmtime(s)))\nprint(time.strftime(\"%I %p\", time.gmtime(0)), time.strftime(\"%I %p\", time.gmtime(12 * 3600)), time.strftime(\"%I %p\", time.gmtime(13 * 3600)))\nprint(time.asctime(time.gmtime(740618465)))\nprint(time.asctime((2024, 2, 29, 1, 2, 3, 3, 60, 0)), \"|\", time.asctime((2024, 12, 5, 1, 2, 3, 3, 340, 0)))\nprint(time.strftime(\"%Y %m %d %j %a\", (2024, 0, 0, 0, 0, 0, 0, 0, -1)), time.strftime(\"%a %w\", (2024, 1, 1, 0, 0, 0, 7, 1, 0)))\nfor bad in ((2024, 13, 1, 0, 0, 0, 0, 1, 0), (2024, 1, 32, 0, 0, 0, 0, 1, 0), (2024, 1, 1, 24, 0, 0, 0, 1, 0),\n            (2024, 1, 1, 0, 60, 0, 0, 1, 0), (2024, 1, 1, 0, 0, 62, 0, 1, 0), (2024, 1, 1, 0, 0, 0, -2, 1, 0),\n            (2024, 1, 1, 0, 0, 0, 0, 367, 0), (1, 2, 3), [2024, 1, 1, 0, 0, 0, 0, 1, 0]):\n    try:\n        time.strftime(\"%c\", bad)\n    except (ValueError, TypeError) as e:\n        print(type(e).__name__, e)\ntry:\n    time.strftime(5, t)\nexcept TypeError as e:\n    print(e)\n")
```
---
```output
Tue Tuesday Nov November 14 14 22 10 318 11 13 PM 20 23 2023 %
Tue Nov 14 22:13:20 2023|11/14/23|22:13:20|2023-11-14|22:13:20|11/14/23|22:13|10:13:20 PM|20|2|2|Nov|UTC
'\n\t' True 100% no directives
1970-01-01 Thu 001 00 00 01 1970 70
2005-01-01 Sat 001 00 00 53 2004 04
2009-01-01 Thu 001 00 00 01 2009 09
2010-12-31 Fri 365 52 52 52 2010 10
2021-01-01 Fri 001 00 00 53 2020 20
2016-12-31 Sat 366 52 52 52 2016 16
2024-01-01 Mon 001 00 01 01 2024 24
12 AM 12 PM 01 PM
Sun Jun 20 23:21:05 1993
Thu Feb 29 01:02:03 2024 | Thu Dec  5 01:02:03 2024
2024 01 01 001 Mon Mon 1
ValueError month out of range
ValueError day of month out of range
ValueError hour out of range
ValueError minute out of range
ValueError seconds out of range
ValueError day of week out of range
ValueError day of year out of range
TypeError strftime(): illegal time tuple argument
TypeError Tuple or struct_time argument required
strftime() argument 1 must be str, not int
```

### the clocks, sleep, and the local zone agree with one another

```python
(python-run "import time\na = time.time(); b = time.time_ns()\nprint(type(a).__name__, type(b).__name__, a > 1.7e9, abs(b / 1e9 - a) < 5)\nprint(type(time.monotonic()).__name__, type(time.monotonic_ns()).__name__, type(time.perf_counter()).__name__, type(time.perf_counter_ns()).__name__)\nprint(type(time.process_time()).__name__, type(time.process_time_ns()).__name__)\nc0 = time.process_time(); w0 = time.monotonic(); time.sleep(0.05); w1 = time.monotonic()\nprint(0.04 < w1 - w0 < 5, time.process_time() >= c0, time.perf_counter() > 0)\ntime.sleep(0); time.sleep(0.0)\nfor bad in (-1, -0.5, \"1\"):\n    try:\n        time.sleep(bad)\n    except (ValueError, TypeError) as e:\n        print(type(e).__name__, e)\nlt = time.localtime(1700000000)\nprint(type(lt).__name__, time.mktime(lt) == 1700000000.0, type(time.mktime(lt)).__name__)\nprint(lt.tm_gmtoff == -(time.altzone if lt.tm_isdst else time.timezone), lt.tm_zone == time.tzname[lt.tm_isdst])\nprint(time.gmtime(1700000000 + lt.tm_gmtoff)[:8] == lt[:8], lt.tm_isdst in (0, 1))\nprint(type(time.timezone).__name__, type(time.altzone).__name__, time.daylight in (0, 1), len(time.tzname), type(time.tzname[0]).__name__)\nprint(time.ctime(1700000000) == time.asctime(time.localtime(1700000000)), len(time.ctime()), len(time.asctime()))\nprint(abs(time.mktime(time.localtime()) - time.time()) < 5, time.strftime(\"%Y\") == str(time.localtime().tm_year))\nprint(time.strftime(\"%z\", lt) == \"%s%02d%02d\" % (\"-\" if lt.tm_gmtoff < 0 else \"+\", abs(lt.tm_gmtoff) // 3600, abs(lt.tm_gmtoff) % 3600 // 60))\nprint(time.strftime(\"%Z\", lt) == lt.tm_zone, time.gmtime()[0] >= 2026, time.localtime()[0] >= 2026)\ntry:\n    time.mktime((1, 2, 3))\nexcept TypeError as e:\n    print(e)\n")
```
---
```output
float int True True
float int float int
float int
True True True
ValueError sleep length must be non-negative
ValueError sleep length must be non-negative
TypeError 'str' object cannot be interpreted as an integer or float
struct_time True float
True True
True True
int int True 2 str
True 24 24
True True
True
True True True
mktime(): illegal time tuple argument
```

### strptime reads a string back into fields by the same directives

```python
(python-run "import time\ndef t(s, f):\n    try:\n        r = time.strptime(s, f)\n        print(repr(s), repr(f), tuple(r), r.tm_zone, r.tm_gmtoff)\n    except Exception as e:\n        print(repr(s), repr(f), type(e).__name__, e)\nt(\"2024-02-30\", \"%Y-%m-%d\"); t(\"2023-02-29\", \"%Y-%m-%d\"); t(\"31\", \"%d\"); t(\"2024\", \"%Y\")\nt(\"12:30\", \"%F\"); t(\"2024-01-02\", \"%F\"); t(\"10:11:12\", \"%T\"); t(\"01/02/24\", \"%D\"); t(\"5\", \"%e\"); t(\" 5\", \"%d\"); t(\"5\", \"%d\")\nt(\"abc\", \"%Q\"); t(\"abc\", \"abc%\"); t(\"1 2\", \"%d  %m\"); t(\"1    2\", \"%d %m\"); t(\"12\", \"%d \"); t(\"12 \", \"%d\")\nt(\"123\", \"%H%M\"); t(\"1234\", \"%H%M\"); t(\"0102\", \"%d%m\"); t(\"366\", \"%j\"); t(\"60\", \"%j\"); t(\"2023 366\", \"%Y %j\")\nt(\"12 AM\", \"%I %p\"); t(\"12 pm\", \"%I %p\"); t(\"1 PM\", \"%I %p\"); t(\"13 PM\", \"%H %p\"); t(\"69\", \"%y\"); t(\"68\", \"%y\")\nt(\"Mon\", \"%a\"); t(\"monday\", \"%A\"); t(\"feb\", \"%b\"); t(\"SEPTEMBER 9\", \"%B %d\"); t(\"+0530\", \"%z\"); t(\"-05:30\", \"%z\"); t(\"Z\", \"%z\"); t(\"+05:30:15.25\", \"%z\")\nt(\"UTC\", \"%Z\"); t(\"GMT\", \"%Z\"); t(\"XYZ\", \"%Z\"); t(\"2024 10 1\", \"%Y %U %w\"); t(\"2024 10 1\", \"%Y %W %w\"); t(\"2024 0 0\", \"%Y %U %w\"); t(\"2024 Mon 10\", \"%Y %a %W\")\nt(\"2024 10 1\", \"%G %V %u\"); t(\"2020 53 5\", \"%G %V %u\"); t(\"2024 10\", \"%G %V\"); t(\"2024 10 1\", \"%Y %V %u\"); t(\"10 1\", \"%U %w\")\nt(\"Tue Nov 14 22:13:20 2023\", \"%c\"); t(\"11/14/23\", \"%x\"); t(\"22:13:20\", \"%X\"); t(\"100%\", \"100%%\"); t(\"1.5\", \"%S.%f\"); t(\"1.123456\", \"%S.%f\"); t(\"1.1234567\", \"%S.%f\")\nt(\"61\", \"%S\"); t(\"62\", \"%S\"); t(\"24\", \"%H\"); t(\"0\", \"%m\"); t(\"00\", \"%d\"); t(\"\", \"\"); t(\"x\", \"\"); t(5, \"%d\"); t(\"5\", 5)\nt(\"Tue Nov 14 22:13:20 2023\", None)\ntry:\n    print(tuple(time.strptime(\"Tue Nov 14 22:13:20 2023\")))\nexcept Exception as e:\n    print(type(e).__name__, e)\nt(\"2024-2-9 7:5:3\", \"%Y-%m-%d %H:%M:%S\"); t(\"a.b\", \"a.b\"); t(\"a+b\", \"a+b\"); t(\"(1)\", \"(%d)\"); t(\"0001\", \"%Y\"); t(\"12345\", \"%Y\"); t(\"123\", \"%Y\")\nfor y in (1, 1900, 2000, 2024, 9999):\n    for md in (\"02-28\", \"03-01\", \"12-31\"):\n        t(\"%04d-%s\" % (y, md), \"%Y-%m-%d\")\nfor y in (2020, 2021):\n    for w in (0, 1, 53):\n        t(\"%d %d %d\" % (y, w, 0), \"%Y %U %w\"); t(\"%d %d %d\" % (y, w, 6), \"%Y %W %w\"); t(\"%d %d %d\" % (y, w, 7), \"%G %V %u\")\nt(\"2024 Tuesday 9 pm\", \"%Y %A %I %p\"); t(\"29 Feb\", \"%d %b\"); t(\"Feb 29 2023\", \"%b %d %Y\"); t(\"2024T10\", \"%Yt%H\"); t(\"x 5\", \"X %d\")\nt(\"12/31/99 23:59:59\", \"%x %X\"); t(\"Sat Feb  3 04:05:06 2024\", \"%c\"); t(\"2024 60\", \"%Y %j\"); t(\"1.5 +0100\", \"%S.%f %z\")\nt(\"2024 10 Mon\", \"%G %V %a\"); t(\"2024 60 1 10\", \"%G %j %u %V\"); t(\"10 1\", \"%V %u\"); t(\"% 5\", \"%% %d\"); t(\"5%\", \"%d%%\")\nr = time.strptime(\"2023-11-14 22:13:20\", \"%Y-%m-%d %H:%M:%S\")\nprint(type(r).__name__, time.strftime(\"%Y-%m-%d %H:%M:%S\", r), time.asctime(r))\n")
```
---
```output
'2024-02-30' '%Y-%m-%d' ValueError day 30 must be in range 1..29 for month 2 in year 2024
'2023-02-29' '%Y-%m-%d' ValueError day 29 must be in range 1..28 for month 2 in year 2023
'31' '%d' (1900, 1, 31, 0, 0, 0, 2, 31, -1) None None
'2024' '%Y' (2024, 1, 1, 0, 0, 0, 0, 1, -1) None None
'12:30' '%F' ValueError 'F' is a bad directive in format '%F'
'2024-01-02' '%F' ValueError 'F' is a bad directive in format '%F'
'10:11:12' '%T' (1900, 1, 1, 10, 11, 12, 0, 1, -1) None None
'01/02/24' '%D' ValueError 'D' is a bad directive in format '%D'
'5' '%e' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
' 5' '%d' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
'5' '%d' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
'abc' '%Q' ValueError 'Q' is a bad directive in format '%Q'
'abc' 'abc%' ValueError stray % in format 'abc%'
'1 2' '%d  %m' (1900, 2, 1, 0, 0, 0, 3, 32, -1) None None
'1    2' '%d %m' (1900, 2, 1, 0, 0, 0, 3, 32, -1) None None
'12' '%d ' ValueError time data '12' does not match format '%d '
'12 ' '%d' ValueError unconverted data remains:  
'123' '%H%M' (1900, 1, 1, 12, 3, 0, 0, 1, -1) None None
'1234' '%H%M' (1900, 1, 1, 12, 34, 0, 0, 1, -1) None None
'0102' '%d%m' (1900, 2, 1, 0, 0, 0, 3, 32, -1) None None
'366' '%j' (1901, 1, 1, 0, 0, 0, 1, 366, -1) None None
'60' '%j' (1900, 3, 1, 0, 0, 0, 3, 60, -1) None None
'2023 366' '%Y %j' (2024, 1, 1, 0, 0, 0, 0, 366, -1) None None
'12 AM' '%I %p' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'12 pm' '%I %p' (1900, 1, 1, 12, 0, 0, 0, 1, -1) None None
'1 PM' '%I %p' (1900, 1, 1, 13, 0, 0, 0, 1, -1) None None
'13 PM' '%H %p' (1900, 1, 1, 13, 0, 0, 0, 1, -1) None None
'69' '%y' (1969, 1, 1, 0, 0, 0, 2, 1, -1) None None
'68' '%y' (2068, 1, 1, 0, 0, 0, 6, 1, -1) None None
'Mon' '%a' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'monday' '%A' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'feb' '%b' (1900, 2, 1, 0, 0, 0, 3, 32, -1) None None
'SEPTEMBER 9' '%B %d' (1900, 9, 9, 0, 0, 0, 6, 252, -1) None None
'+0530' '%z' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None 19800
'-05:30' '%z' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None -19800
'Z' '%z' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None 0
'+05:30:15.25' '%z' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None 19815
'UTC' '%Z' (1900, 1, 1, 0, 0, 0, 0, 1, 0) UTC None
'GMT' '%Z' (1900, 1, 1, 0, 0, 0, 0, 1, 0) GMT None
'XYZ' '%Z' ValueError time data 'XYZ' does not match format '%Z'
'2024 10 1' '%Y %U %w' (2024, 3, 11, 0, 0, 0, 0, 71, -1) None None
'2024 10 1' '%Y %W %w' (2024, 3, 4, 0, 0, 0, 0, 64, -1) None None
'2024 0 0' '%Y %U %w' (2023, 12, 31, 0, 0, 0, 6, 365, -1) None None
'2024 Mon 10' '%Y %a %W' (2024, 3, 4, 0, 0, 0, 0, 64, -1) None None
'2024 10 1' '%G %V %u' (2024, 3, 4, 0, 0, 0, 0, 64, -1) None None
'2020 53 5' '%G %V %u' (2021, 1, 1, 0, 0, 0, 4, 1, -1) None None
'2024 10' '%G %V' ValueError ISO year directive '%G' must be used with the ISO week directive '%V' and a weekday directive ('%A', '%a', '%w', or '%u').
'2024 10 1' '%Y %V %u' ValueError ISO week directive '%V' is incompatible with the year directive '%Y'. Use the ISO year '%G' instead.
'10 1' '%U %w' (1900, 3, 12, 0, 0, 0, 0, 71, -1) None None
'Tue Nov 14 22:13:20 2023' '%c' (2023, 11, 14, 22, 13, 20, 1, 318, -1) None None
'11/14/23' '%x' (2023, 11, 14, 0, 0, 0, 1, 318, -1) None None
'22:13:20' '%X' (1900, 1, 1, 22, 13, 20, 0, 1, -1) None None
'100%' '100%%' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'1.5' '%S.%f' (1900, 1, 1, 0, 0, 1, 0, 1, -1) None None
'1.123456' '%S.%f' (1900, 1, 1, 0, 0, 1, 0, 1, -1) None None
'1.1234567' '%S.%f' ValueError unconverted data remains: 7
'61' '%S' (1900, 1, 1, 0, 0, 61, 0, 1, -1) None None
'62' '%S' ValueError unconverted data remains: 2
'24' '%H' ValueError unconverted data remains: 4
'0' '%m' ValueError time data '0' does not match format '%m'
'00' '%d' ValueError time data '00' does not match format '%d'
'' '' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'x' '' ValueError unconverted data remains: x
5 '%d' TypeError strptime() argument 0 must be str, not <class 'int'>
'5' 5 TypeError strptime() argument 1 must be str, not <class 'int'>
'Tue Nov 14 22:13:20 2023' None TypeError strptime() argument 1 must be str, not <class 'NoneType'>
(2023, 11, 14, 22, 13, 20, 1, 318, -1)
'2024-2-9 7:5:3' '%Y-%m-%d %H:%M:%S' (2024, 2, 9, 7, 5, 3, 4, 40, -1) None None
'a.b' 'a.b' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'a+b' 'a+b' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'(1)' '(%d)' (1900, 1, 1, 0, 0, 0, 0, 1, -1) None None
'0001' '%Y' (1, 1, 1, 0, 0, 0, 0, 1, -1) None None
'12345' '%Y' ValueError unconverted data remains: 5
'123' '%Y' ValueError time data '123' does not match format '%Y'
'0001-02-28' '%Y-%m-%d' (1, 2, 28, 0, 0, 0, 2, 59, -1) None None
'0001-03-01' '%Y-%m-%d' (1, 3, 1, 0, 0, 0, 3, 60, -1) None None
'0001-12-31' '%Y-%m-%d' (1, 12, 31, 0, 0, 0, 0, 365, -1) None None
'1900-02-28' '%Y-%m-%d' (1900, 2, 28, 0, 0, 0, 2, 59, -1) None None
'1900-03-01' '%Y-%m-%d' (1900, 3, 1, 0, 0, 0, 3, 60, -1) None None
'1900-12-31' '%Y-%m-%d' (1900, 12, 31, 0, 0, 0, 0, 365, -1) None None
'2000-02-28' '%Y-%m-%d' (2000, 2, 28, 0, 0, 0, 0, 59, -1) None None
'2000-03-01' '%Y-%m-%d' (2000, 3, 1, 0, 0, 0, 2, 61, -1) None None
'2000-12-31' '%Y-%m-%d' (2000, 12, 31, 0, 0, 0, 6, 366, -1) None None
'2024-02-28' '%Y-%m-%d' (2024, 2, 28, 0, 0, 0, 2, 59, -1) None None
'2024-03-01' '%Y-%m-%d' (2024, 3, 1, 0, 0, 0, 4, 61, -1) None None
'2024-12-31' '%Y-%m-%d' (2024, 12, 31, 0, 0, 0, 1, 366, -1) None None
'9999-02-28' '%Y-%m-%d' (9999, 2, 28, 0, 0, 0, 6, 59, -1) None None
'9999-03-01' '%Y-%m-%d' (9999, 3, 1, 0, 0, 0, 0, 60, -1) None None
'9999-12-31' '%Y-%m-%d' (9999, 12, 31, 0, 0, 0, 4, 365, -1) None None
'2020 0 0' '%Y %U %w' (2019, 12, 29, 0, 0, 0, 6, 363, -1) None None
'2020 0 6' '%Y %W %w' (2020, 1, 4, 0, 0, 0, 5, 4, -1) None None
'2020 0 7' '%G %V %u' ValueError Invalid week: 0
'2020 1 0' '%Y %U %w' (2020, 1, 5, 0, 0, 0, 6, 5, -1) None None
'2020 1 6' '%Y %W %w' (2020, 1, 11, 0, 0, 0, 5, 11, -1) None None
'2020 1 7' '%G %V %u' (2020, 1, 5, 0, 0, 0, 6, 5, -1) None None
'2020 53 0' '%Y %U %w' (2021, 1, 3, 0, 0, 0, 6, 369, -1) None None
'2020 53 6' '%Y %W %w' (2021, 1, 9, 0, 0, 0, 5, 375, -1) None None
'2020 53 7' '%G %V %u' (2021, 1, 3, 0, 0, 0, 6, 3, -1) None None
'2021 0 0' '%Y %U %w' (2020, 12, 27, 0, 0, 0, 6, 362, -1) None None
'2021 0 6' '%Y %W %w' (2021, 1, 2, 0, 0, 0, 5, 2, -1) None None
'2021 0 7' '%G %V %u' ValueError Invalid week: 0
'2021 1 0' '%Y %U %w' (2021, 1, 3, 0, 0, 0, 6, 3, -1) None None
'2021 1 6' '%Y %W %w' (2021, 1, 9, 0, 0, 0, 5, 9, -1) None None
'2021 1 7' '%G %V %u' (2021, 1, 10, 0, 0, 0, 6, 10, -1) None None
'2021 53 0' '%Y %U %w' (2022, 1, 2, 0, 0, 0, 6, 367, -1) None None
'2021 53 6' '%Y %W %w' (2022, 1, 8, 0, 0, 0, 5, 373, -1) None None
'2021 53 7' '%G %V %u' ValueError Invalid week: 53
'2024 Tuesday 9 pm' '%Y %A %I %p' (2024, 1, 1, 21, 0, 0, 1, 1, -1) None None
'29 Feb' '%d %b' (1900, 2, 29, 0, 0, 0, 0, 60, -1) None None
'Feb 29 2023' '%b %d %Y' ValueError day 29 must be in range 1..28 for month 2 in year 2023
'2024T10' '%Yt%H' (2024, 1, 1, 10, 0, 0, 0, 1, -1) None None
'x 5' 'X %d' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
'12/31/99 23:59:59' '%x %X' (1999, 12, 31, 23, 59, 59, 4, 365, -1) None None
'Sat Feb  3 04:05:06 2024' '%c' (2024, 2, 3, 4, 5, 6, 5, 34, -1) None None
'2024 60' '%Y %j' (2024, 2, 29, 0, 0, 0, 3, 60, -1) None None
'1.5 +0100' '%S.%f %z' (1900, 1, 1, 0, 0, 1, 0, 1, -1) None 3600
'2024 10 Mon' '%G %V %a' (2024, 3, 4, 0, 0, 0, 0, 64, -1) None None
'2024 60 1 10' '%G %j %u %V' ValueError Day of the year directive '%j' is not compatible with ISO year directive '%G'. Use '%Y' instead.
'10 1' '%V %u' ValueError ISO week directive '%V' must be used with the ISO year directive '%G' and a weekday directive ('%A', '%a', '%w', or '%u').
'% 5' '%% %d' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
'5%' '%d%%' (1900, 1, 5, 0, 0, 0, 4, 5, -1) None None
struct_time 2023-11-14 22:13:20 Tue Nov 14 22:13:20 2023
```

