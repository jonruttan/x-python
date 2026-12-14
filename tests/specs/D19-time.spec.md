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

