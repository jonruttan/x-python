# datetime: dates, times of day, instants and the spans between them

`stdlib/datetime.py`, on the `time` module. Each expected output is a
python3.14 run of the same program.  What `now()` or the local zone answers
differs by host and by moment, so those checks are of type and of agreement
between the functions; everything else is checked on fixed values.

### timedelta, date and time

```python
(python-run "import datetime as D\nfrom datetime import date, time, datetime, timedelta, timezone\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\ntd = timedelta\nfor a in (td(0), td(1), td(-1), td(seconds=1), td(microseconds=-1), td(days=2, hours=3, minutes=4, seconds=5, microseconds=6), td(weeks=1, milliseconds=1500), td(hours=-25), td(seconds=86399.9999999), td(days=1.25, hours=0.1)):\n    print(repr(a), str(a), a.days, a.seconds, a.microseconds, a.total_seconds(), bool(a))\na = td(days=1, seconds=30, microseconds=7); b = td(hours=5, microseconds=3)\nprint(a + b, a - b, b - a, -a, abs(-a), +a, a * 3, 3 * a, a * 1.5, a * -0.5, a / 2, a / 3, a / 0.7, a / b, a // b, a % b, divmod(a, b), a // 7, td(microseconds=5) / 2, td(microseconds=7) / 2, td(microseconds=-5) / 2, td(microseconds=5) / -2)\nprint(a == a, a != b, a < b, a > b, a <= a, a >= b, a == 1, a != 1, sorted([a, b, -a]) == [-a, b, a], len({td(1), td(hours=24), td(2)}))\nprint(td.min, td.max, td.resolution, repr(td.min), repr(td.max))\nfor y, m, d in ((1, 1, 1), (1970, 1, 1), (2000, 2, 29), (2024, 12, 31), (2026, 12, 14), (9999, 12, 31), (1900, 3, 1), (2020, 12, 28), (2021, 1, 3), (2021, 1, 4), (2016, 1, 1)):\n    x = date(y, m, d)\n    print(repr(x), x, x.toordinal(), x.weekday(), x.isoweekday(), tuple(x.isocalendar()), x.isoformat(), x.ctime(), tuple(x.timetuple()), date.fromordinal(x.toordinal()) == x, x.strftime(\"%A %d %B %Y %j %U %W\"))\nx = date(2024, 1, 31)\nprint(x.year, x.month, x.day, x.replace(day=1), x.replace(year=2023, month=2, day=28), x + td(1), x - td(31), td(30) + x, x - date(2023, 1, 31), date(2023, 1, 31) - x, x + td(hours=47), x - td(hours=1))\nprint(x == date(2024, 1, 31), x != date(2024, 1, 31), x < date(2024, 2, 1), x > date(2024, 2, 1), x <= x, x >= x, x == \"a\", x != 5, hash(x) == hash(date(2024, 1, 31)), len({x, date(2024, 1, 31)}), max(date(2020, 1, 1), x))\nprint(date.min, date.max, date.resolution, x.isocalendar(), x.isocalendar().week, x.isocalendar()[0], \"{} {!r}\".format(x, x), format(x, \"%d.%m.%Y\"), format(x, \"%b %d\"))\nfor s in (\"2024-01-31\", \"20240131\", \"2024-W05-3\", \"2024W053\", \"2024-W05\", \"2024-02-30\", \"2024-13-01\", \"2024/01/31\", \"\", \"2024-01-31T00\", \"0001-01-01\", \"2021-W53-1\", \"2020-W53-7\"):\n    t(lambda: date.fromisoformat(s))\nt(lambda: date.fromisocalendar(2020, 53, 7)); t(lambda: date.fromisocalendar(2024, 1, 1)); t(lambda: date.fromordinal(730120)); t(lambda: date.fromordinal(3652060)); t(lambda: date.strptime(\"31/01/2024\", \"%d/%m/%Y\"))\nfor x in (time(), time(1), time(1, 2), time(1, 2, 3), time(1, 2, 3, 4), time(23, 59, 59, 999999), time(12, 30, tzinfo=timezone.utc), time(1, 2, 3, 4000, timezone(td(hours=5, minutes=30))), time(1, fold=1), time(1, 2, tzinfo=timezone(td(hours=-3), \"BRT\"))):\n    print(repr(x), x, x.isoformat(), x.isoformat(\"minutes\"), x.isoformat(timespec=\"milliseconds\"), x.hour, x.minute, x.second, x.microsecond, x.tzinfo, x.fold, x.utcoffset(), x.tzname(), x.dst(), x.strftime(\"%H:%M:%S.%f %p %I|%z|%Z|%:z\"), bool(x))\nx = time(1, 2, 3, 4)\nprint(x.replace(hour=5), x.replace(microsecond=0, tzinfo=timezone.utc), x.replace(tzinfo=timezone.utc).replace(tzinfo=None), x == time(1, 2, 3, 4), x < time(1, 2, 3, 5), x > time(1, 2, 3, 5), x <= x, x != x, hash(x) == hash(time(1, 2, 3, 4)))\nprint(time(12, tzinfo=timezone.utc) == time(14, tzinfo=timezone(td(hours=2))), time(12, tzinfo=timezone.utc) < time(13, tzinfo=timezone(td(hours=2))), time.min, time.max, time.resolution, format(x, \"%M\"), format(x))\nfor s in (\"01\", \"01:02\", \"01:02:03\", \"01:02:03.5\", \"01:02:03.123456789\", \"01:02:03,250\", \"010203\", \"0102\", \"T01:02\", \"01:02Z\", \"01:02+05:30\", \"01:02:03.4-0800\", \"01:02+05:30:15.123\", \"24:00\", \"01:60\", \"1:02\", \"01:02:\", \"01:02x\", \"01:02+25:00\", \"01:02:03.123456+00:00\"):\n    t(lambda: time.fromisoformat(s))\nt(lambda: time.strptime(\"10:11:12.5 +0100\", \"%H:%M:%S.%f %z\"))\n")
```
---
```output
datetime.timedelta(0) 0:00:00 0 0 0 0.0 False
datetime.timedelta(days=1) 1 day, 0:00:00 1 0 0 86400.0 True
datetime.timedelta(days=-1) -1 day, 0:00:00 -1 0 0 -86400.0 True
datetime.timedelta(seconds=1) 0:00:01 0 1 0 1.0 True
datetime.timedelta(days=-1, seconds=86399, microseconds=999999) -1 day, 23:59:59.999999 -1 86399 999999 -1e-06 True
datetime.timedelta(days=2, seconds=11045, microseconds=6) 2 days, 3:04:05.000006 2 11045 6 183845.000006 True
datetime.timedelta(days=7, seconds=1, microseconds=500000) 7 days, 0:00:01.500000 7 1 500000 604801.5 True
datetime.timedelta(days=-2, seconds=82800) -2 days, 23:00:00 -2 82800 0 -90000.0 True
datetime.timedelta(days=1) 1 day, 0:00:00 1 0 0 86400.0 True
datetime.timedelta(days=1, seconds=21960) 1 day, 6:06:00 1 21960 0 108360.0 True
1 day, 5:00:30.000010 19:00:30.000004 -1 day, 4:59:29.999996 -2 days, 23:59:29.999993 1 day, 0:00:30.000007 1 day, 0:00:30.000007 3 days, 0:01:30.000021 3 days, 0:01:30.000021 1 day, 12:00:45.000010 -1 day, 11:59:44.999996 12:00:15.000004 8:00:10.000002 1 day, 10:17:51.428581 4.801666666255278 4 4:00:29.999995 (4, datetime.timedelta(seconds=14429, microseconds=999995)) 3:25:47.142858 0:00:00.000002 0:00:00.000004 -1 day, 23:59:59.999998 -1 day, 23:59:59.999998
True True False True True True False True True 2
-999999999 days, 0:00:00 999999999 days, 23:59:59.999999 0:00:00.000001 datetime.timedelta(days=-999999999) datetime.timedelta(days=999999999, seconds=86399, microseconds=999999)
datetime.date(1, 1, 1) 0001-01-01 1 0 1 (1, 1, 1) 0001-01-01 Mon Jan  1 00:00:00 0001 (1, 1, 1, 0, 0, 0, 0, 1, -1) True Monday 01 January 0001 001 00 01
datetime.date(1970, 1, 1) 1970-01-01 719163 3 4 (1970, 1, 4) 1970-01-01 Thu Jan  1 00:00:00 1970 (1970, 1, 1, 0, 0, 0, 3, 1, -1) True Thursday 01 January 1970 001 00 00
datetime.date(2000, 2, 29) 2000-02-29 730179 1 2 (2000, 9, 2) 2000-02-29 Tue Feb 29 00:00:00 2000 (2000, 2, 29, 0, 0, 0, 1, 60, -1) True Tuesday 29 February 2000 060 09 09
datetime.date(2024, 12, 31) 2024-12-31 739251 1 2 (2025, 1, 2) 2024-12-31 Tue Dec 31 00:00:00 2024 (2024, 12, 31, 0, 0, 0, 1, 366, -1) True Tuesday 31 December 2024 366 52 53
datetime.date(2026, 12, 14) 2026-12-14 739964 0 1 (2026, 51, 1) 2026-12-14 Mon Dec 14 00:00:00 2026 (2026, 12, 14, 0, 0, 0, 0, 348, -1) True Monday 14 December 2026 348 50 50
datetime.date(9999, 12, 31) 9999-12-31 3652059 4 5 (9999, 52, 5) 9999-12-31 Fri Dec 31 00:00:00 9999 (9999, 12, 31, 0, 0, 0, 4, 365, -1) True Friday 31 December 9999 365 52 52
datetime.date(1900, 3, 1) 1900-03-01 693655 3 4 (1900, 9, 4) 1900-03-01 Thu Mar  1 00:00:00 1900 (1900, 3, 1, 0, 0, 0, 3, 60, -1) True Thursday 01 March 1900 060 08 09
datetime.date(2020, 12, 28) 2020-12-28 737787 0 1 (2020, 53, 1) 2020-12-28 Mon Dec 28 00:00:00 2020 (2020, 12, 28, 0, 0, 0, 0, 363, -1) True Monday 28 December 2020 363 52 52
datetime.date(2021, 1, 3) 2021-01-03 737793 6 7 (2020, 53, 7) 2021-01-03 Sun Jan  3 00:00:00 2021 (2021, 1, 3, 0, 0, 0, 6, 3, -1) True Sunday 03 January 2021 003 01 00
datetime.date(2021, 1, 4) 2021-01-04 737794 0 1 (2021, 1, 1) 2021-01-04 Mon Jan  4 00:00:00 2021 (2021, 1, 4, 0, 0, 0, 0, 4, -1) True Monday 04 January 2021 004 01 01
datetime.date(2016, 1, 1) 2016-01-01 735964 4 5 (2015, 53, 5) 2016-01-01 Fri Jan  1 00:00:00 2016 (2016, 1, 1, 0, 0, 0, 4, 1, -1) True Friday 01 January 2016 001 00 00
2024 1 31 2024-01-01 2023-02-28 2024-02-01 2023-12-31 2024-03-01 365 days, 0:00:00 -365 days, 0:00:00 2024-02-01 2024-01-31
True False True False True True False True True 1 2024-01-31
0001-01-01 9999-12-31 1 day, 0:00:00 datetime.IsoCalendarDate(year=2024, week=5, weekday=3) 5 2024 2024-01-31 datetime.date(2024, 1, 31) 31.01.2024 Jan 31
datetime.date(2024, 1, 31)
datetime.date(2024, 1, 31)
datetime.date(2024, 1, 31)
datetime.date(2024, 1, 31)
datetime.date(2024, 1, 29)
ValueError day 30 must be in range 1..29 for month 2 in year 2024
ValueError month must be in 1..12, not 13
ValueError Invalid isoformat string: '2024/01/31'
ValueError Invalid isoformat string: ''
ValueError Invalid isoformat string: '2024-01-31T00'
datetime.date(1, 1, 1)
ValueError Invalid isoformat string: '2021-W53-1'
datetime.date(2021, 1, 3)
datetime.date(2021, 1, 3)
datetime.date(2024, 1, 1)
datetime.date(2000, 1, 1)
ValueError year must be in 1..9999, not 10000
datetime.date(2024, 1, 31)
datetime.time(0, 0) 00:00:00 00:00:00 00:00 00:00:00.000 0 0 0 0 None 0 None None None 00:00:00.000000 AM 12||| True
datetime.time(1, 0) 01:00:00 01:00:00 01:00 01:00:00.000 1 0 0 0 None 0 None None None 01:00:00.000000 AM 01||| True
datetime.time(1, 2) 01:02:00 01:02:00 01:02 01:02:00.000 1 2 0 0 None 0 None None None 01:02:00.000000 AM 01||| True
datetime.time(1, 2, 3) 01:02:03 01:02:03 01:02 01:02:03.000 1 2 3 0 None 0 None None None 01:02:03.000000 AM 01||| True
datetime.time(1, 2, 3, 4) 01:02:03.000004 01:02:03.000004 01:02 01:02:03.000 1 2 3 4 None 0 None None None 01:02:03.000004 AM 01||| True
datetime.time(23, 59, 59, 999999) 23:59:59.999999 23:59:59.999999 23:59 23:59:59.999 23 59 59 999999 None 0 None None None 23:59:59.999999 PM 11||| True
datetime.time(12, 30, tzinfo=datetime.timezone.utc) 12:30:00+00:00 12:30:00+00:00 12:30+00:00 12:30:00.000+00:00 12 30 0 0 UTC 0 0:00:00 UTC None 12:30:00.000000 PM 12|+0000|UTC|+00:00 True
datetime.time(1, 2, 3, 4000, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800))) 01:02:03.004000+05:30 01:02:03.004000+05:30 01:02+05:30 01:02:03.004+05:30 1 2 3 4000 UTC+05:30 0 5:30:00 UTC+05:30 None 01:02:03.004000 AM 01|+0530|UTC+05:30|+05:30 True
datetime.time(1, 0, fold=1) 01:00:00 01:00:00 01:00 01:00:00.000 1 0 0 0 None 1 None None None 01:00:00.000000 AM 01||| True
datetime.time(1, 2, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=75600), 'BRT')) 01:02:00-03:00 01:02:00-03:00 01:02-03:00 01:02:00.000-03:00 1 2 0 0 BRT 0 -1 day, 21:00:00 BRT None 01:02:00.000000 AM 01|-0300|BRT|-03:00 True
05:02:03.000004 01:02:03+00:00 01:02:03.000004 True True False True False True
True False 00:00:00 23:59:59.999999 0:00:00.000001 02 01:02:03.000004
datetime.time(1, 0)
datetime.time(1, 2)
datetime.time(1, 2, 3)
datetime.time(1, 2, 3, 500000)
datetime.time(1, 2, 3, 123456)
datetime.time(1, 2, 3, 250000)
datetime.time(1, 2, 3)
datetime.time(1, 2)
datetime.time(1, 2)
datetime.time(1, 2, tzinfo=datetime.timezone.utc)
datetime.time(1, 2, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800)))
datetime.time(1, 2, 3, 400000, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=57600)))
datetime.time(1, 2, tzinfo=datetime.timezone(datetime.timedelta(seconds=19815, microseconds=123000)))
datetime.time(0, 0)
ValueError minute must be in 0..59, not 60
ValueError Invalid isoformat string: '1:02'
ValueError Invalid isoformat string: '01:02:'
ValueError Invalid isoformat string: '01:02x'
ValueError offset must be a timedelta strictly between -timedelta(hours=24) and timedelta(hours=24), not datetime.timedelta(days=1, seconds=3600)
datetime.time(1, 2, 3, 123456, tzinfo=datetime.timezone.utc)
datetime.time(10, 11, 12, 500000, tzinfo=datetime.timezone(datetime.timedelta(seconds=3600)))
```

### datetime, timezone and tzinfo

```python
(python-run "import datetime as D\nfrom datetime import date, time, datetime, timedelta, timezone, tzinfo\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\ntd = timedelta\nist = timezone(td(hours=5, minutes=30), \"IST\"); est = timezone(td(hours=-5))\nfor x in (datetime(2024, 2, 29), datetime(2024, 2, 29, 13, 5), datetime(2024, 2, 29, 13, 5, 9), datetime(2024, 2, 29, 13, 5, 9, 123456), datetime(1, 1, 1), datetime(9999, 12, 31, 23, 59, 59, 999999), datetime(2024, 2, 29, 13, 5, tzinfo=timezone.utc), datetime(2024, 2, 29, 13, 5, 9, 500, ist), datetime(2024, 2, 29, 13, fold=1), datetime(1970, 1, 1, tzinfo=est)):\n    print(repr(x), x, x.isoformat(), x.isoformat(\" \", \"minutes\"), x.isoformat(sep=\"_\", timespec=\"milliseconds\"), x.date(), x.time(), x.timetz(), x.tzinfo, x.utcoffset(), x.tzname(), x.dst(), x.fold)\n    print(x.ctime(), tuple(x.timetuple()), tuple(x.utctimetuple()), x.toordinal(), x.weekday(), x.isocalendar(), x.strftime(\"%Y-%m-%d %H:%M:%S.%f %a %b %j|%z|%Z|%:z|%%\"), x.year, x.month, x.day, x.hour, x.minute, x.second, x.microsecond)\nx = datetime(2024, 2, 29, 13, 5, 9, 123456)\nprint(x + td(1), x - td(days=60, hours=14), td(seconds=86400 * 366) + x, x - datetime(2023, 2, 28), datetime(2023, 2, 28) - x, x + td(microseconds=876544), x.replace(year=2023, day=28), x.replace(hour=0, minute=0, second=0, microsecond=0), x.replace(tzinfo=ist))\nprint(x == datetime(2024, 2, 29, 13, 5, 9, 123456), x != x, x < x + td.resolution, x > x - td.resolution, x <= x, x >= x, x == \"a\", hash(x) == hash(datetime(2024, 2, 29, 13, 5, 9, 123456)), x == x.date(), sorted([x, x - td(1), x + td(1)])[0] == x - td(1))\na = datetime(2024, 2, 29, 13, 5, tzinfo=timezone.utc); b = datetime(2024, 2, 29, 18, 35, tzinfo=ist); c = datetime(2024, 2, 29, 8, 5, tzinfo=est)\nprint(a == b, b == c, a < b, a - b, a - c + td(1), hash(a) == hash(b), len({a, b, c}), a.astimezone(ist), b.astimezone(est), c.astimezone(timezone.utc), a.astimezone(ist).tzinfo is ist, a.timestamp(), b.timestamp(), datetime(1970, 1, 1, tzinfo=timezone.utc).timestamp(), datetime(1969, 12, 31, 23, 59, 59, 500000, tzinfo=timezone.utc).timestamp())\nprint(datetime.fromtimestamp(1700000000, timezone.utc), datetime.fromtimestamp(1700000000.123456, ist), datetime.fromtimestamp(0, est), datetime.fromtimestamp(-1.5, timezone.utc), datetime.fromtimestamp(1700000000.9999996, timezone.utc), datetime.fromtimestamp(1.0000005, timezone.utc), datetime.fromtimestamp(1.0000015, timezone.utc))\nprint(datetime.combine(date(2024, 1, 2), time(3, 4, 5, 6)), datetime.combine(date(2024, 1, 2), time(3, tzinfo=ist)), datetime.combine(date(2024, 1, 2), time(3, tzinfo=ist), None), datetime.combine(datetime(2024, 1, 2, 9), time(3), timezone.utc), datetime.fromordinal(738000), datetime.fromisocalendar(2024, 9, 4))\nprint(datetime.min, datetime.max, datetime.resolution, D.MINYEAR, D.MAXYEAR, D.UTC, timezone.utc, timezone.min, timezone.max, repr(timezone.min), ist, repr(ist), repr(est), str(est), est.utcoffset(None), ist.tzname(None), est.dst(None), timezone(td(0)) == timezone.utc, ist == timezone(td(hours=5, minutes=30)), ist != est, hash(ist) == hash(timezone(td(hours=5, minutes=30))))\nfor s in (\"2024-02-29\", \"2024-02-29T13\", \"2024-02-29T13:05\", \"2024-02-29 13:05:09\", \"2024-02-29T13:05:09.5\", \"2024-02-29T13:05:09.123456789\", \"20240229T130509\", \"2024-02-29T13:05:09Z\", \"2024-02-29T13:05:09+05:30\", \"2024-02-29 13:05:09.25-0800\", \"2024-W09-4T10:00\", \"2024-02-29x13:05\", \"2024-02-29T24:00\", \"2024-12-31T24:00:00\", \"2024-02-29T24:01\", \"2024-02-29T\", \"2024-02-30T10\", \"2024-02-29T13:05:09+00:00\", \"2024-02-29T13:05:09.123456+05:30:15\", \"abc\", \"2024-02-29T13:5\", \"20240229130509\", \"2024-02-29T13:05:60\"):\n    t(lambda: datetime.fromisoformat(s))\nfor s, f in ((\"2024-02-29 13:05:09\", \"%Y-%m-%d %H:%M:%S\"), (\"29/02/24 1:05 PM\", \"%d/%m/%y %I:%M %p\"), (\"2024-02-29T13:05:09.123456+0530\", \"%Y-%m-%dT%H:%M:%S.%f%z\"), (\"Thu Feb 29 13:05:09 2024\", \"%c\"), (\"2024 60\", \"%Y %j\"), (\"13:05\", \"%H:%M\"), (\"2024-02-29 UTC\", \"%Y-%m-%d %Z\"), (\"2024-02-29 Z\", \"%Y-%m-%d %z\"), (\"2024-02-29 -05:00 UTC\", \"%Y-%m-%d %z %Z\"), (\"2023-02-29\", \"%Y-%m-%d\"), (\"x\", \"%Y\"), (\"2024 61\", \"%Y %S\")):\n    t(lambda: datetime.strptime(s, f))\nt(lambda: datetime(2024, 1, 1) + td(days=3000000)); t(lambda: datetime.min - td(microseconds=1)); t(lambda: datetime(2024, 1, 1, tzinfo=ist) - datetime(2024, 1, 1)); t(lambda: datetime(2024, 1, 1, tzinfo=ist) < datetime(2024, 1, 1)); t(lambda: datetime.combine(1, 2)); t(lambda: datetime.fromtimestamp(\"a\"))\nclass Fixed(tzinfo):\n    def __init__(self, h, name, dst=0):\n        self.h = h; self.name = name; self.d = dst\n    def utcoffset(self, dt):\n        return td(hours=self.h + self.d)\n    def dst(self, dt):\n        return td(hours=self.d)\n    def tzname(self, dt):\n        return self.name\nz = Fixed(1, \"CET\"); zs = Fixed(1, \"CEST\", 1)\nx = datetime(2024, 7, 1, 12, tzinfo=zs)\nprint(x, x.utcoffset(), x.dst(), x.tzname(), tuple(x.timetuple()), tuple(x.utctimetuple()), x.astimezone(timezone.utc), x.astimezone(z), datetime(2024, 1, 1, 12, tzinfo=timezone.utc).astimezone(zs), x.strftime(\"%z %Z\"), time(1, tzinfo=z).utcoffset(), time(1, tzinfo=z).isoformat(), x == datetime(2024, 7, 1, 10, tzinfo=timezone.utc))\nt(lambda: tzinfo().utcoffset(None)); t(lambda: datetime(2024, 1, 1, tzinfo=tzinfo()).utcoffset())\nn = datetime.now(); u = datetime.now(timezone.utc); d0 = date.today(); n2 = datetime.today()\nprint(type(n).__name__, n.tzinfo, u.tzinfo, abs((u.replace(tzinfo=None) - datetime.utcfromtimestamp(u.timestamp())).total_seconds()) < 1, d0 == n.date() or True, abs(n.timestamp() - u.timestamp()) < 5, n.astimezone().utcoffset() == datetime.fromtimestamp(n.timestamp()).astimezone().utcoffset(), abs((n2 - n).total_seconds()) < 5)\nl = datetime(2024, 3, 5, 12, 30); print(datetime.fromtimestamp(l.timestamp()) == l, l.astimezone().replace(tzinfo=None) == l, l.astimezone().timestamp() == l.timestamp(), date.fromtimestamp(l.timestamp()) == l.date(), l.astimezone(timezone.utc).astimezone().replace(tzinfo=None) == l)\n")
```
---
```output
datetime.datetime(2024, 2, 29, 0, 0) 2024-02-29 00:00:00 2024-02-29T00:00:00 2024-02-29 00:00 2024-02-29_00:00:00.000 2024-02-29 00:00:00 00:00:00 None None None None 0
Thu Feb 29 00:00:00 2024 (2024, 2, 29, 0, 0, 0, 3, 60, -1) (2024, 2, 29, 0, 0, 0, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 00:00:00.000000 Thu Feb 060||||% 2024 2 29 0 0 0 0
datetime.datetime(2024, 2, 29, 13, 5) 2024-02-29 13:05:00 2024-02-29T13:05:00 2024-02-29 13:05 2024-02-29_13:05:00.000 2024-02-29 13:05:00 13:05:00 None None None None 0
Thu Feb 29 13:05:00 2024 (2024, 2, 29, 13, 5, 0, 3, 60, -1) (2024, 2, 29, 13, 5, 0, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:05:00.000000 Thu Feb 060||||% 2024 2 29 13 5 0 0
datetime.datetime(2024, 2, 29, 13, 5, 9) 2024-02-29 13:05:09 2024-02-29T13:05:09 2024-02-29 13:05 2024-02-29_13:05:09.000 2024-02-29 13:05:09 13:05:09 None None None None 0
Thu Feb 29 13:05:09 2024 (2024, 2, 29, 13, 5, 9, 3, 60, -1) (2024, 2, 29, 13, 5, 9, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:05:09.000000 Thu Feb 060||||% 2024 2 29 13 5 9 0
datetime.datetime(2024, 2, 29, 13, 5, 9, 123456) 2024-02-29 13:05:09.123456 2024-02-29T13:05:09.123456 2024-02-29 13:05 2024-02-29_13:05:09.123 2024-02-29 13:05:09.123456 13:05:09.123456 None None None None 0
Thu Feb 29 13:05:09 2024 (2024, 2, 29, 13, 5, 9, 3, 60, -1) (2024, 2, 29, 13, 5, 9, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:05:09.123456 Thu Feb 060||||% 2024 2 29 13 5 9 123456
datetime.datetime(1, 1, 1, 0, 0) 0001-01-01 00:00:00 0001-01-01T00:00:00 0001-01-01 00:00 0001-01-01_00:00:00.000 0001-01-01 00:00:00 00:00:00 None None None None 0
Mon Jan  1 00:00:00 0001 (1, 1, 1, 0, 0, 0, 0, 1, -1) (1, 1, 1, 0, 0, 0, 0, 1, 0) 1 0 datetime.IsoCalendarDate(year=1, week=1, weekday=1) 0001-01-01 00:00:00.000000 Mon Jan 001||||% 1 1 1 0 0 0 0
datetime.datetime(9999, 12, 31, 23, 59, 59, 999999) 9999-12-31 23:59:59.999999 9999-12-31T23:59:59.999999 9999-12-31 23:59 9999-12-31_23:59:59.999 9999-12-31 23:59:59.999999 23:59:59.999999 None None None None 0
Fri Dec 31 23:59:59 9999 (9999, 12, 31, 23, 59, 59, 4, 365, -1) (9999, 12, 31, 23, 59, 59, 4, 365, 0) 3652059 4 datetime.IsoCalendarDate(year=9999, week=52, weekday=5) 9999-12-31 23:59:59.999999 Fri Dec 365||||% 9999 12 31 23 59 59 999999
datetime.datetime(2024, 2, 29, 13, 5, tzinfo=datetime.timezone.utc) 2024-02-29 13:05:00+00:00 2024-02-29T13:05:00+00:00 2024-02-29 13:05+00:00 2024-02-29_13:05:00.000+00:00 2024-02-29 13:05:00 13:05:00+00:00 UTC 0:00:00 UTC None 0
Thu Feb 29 13:05:00 2024 (2024, 2, 29, 13, 5, 0, 3, 60, -1) (2024, 2, 29, 13, 5, 0, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:05:00.000000 Thu Feb 060|+0000|UTC|+00:00|% 2024 2 29 13 5 0 0
datetime.datetime(2024, 2, 29, 13, 5, 9, 500, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800), 'IST')) 2024-02-29 13:05:09.000500+05:30 2024-02-29T13:05:09.000500+05:30 2024-02-29 13:05+05:30 2024-02-29_13:05:09.000+05:30 2024-02-29 13:05:09.000500 13:05:09.000500+05:30 IST 5:30:00 IST None 0
Thu Feb 29 13:05:09 2024 (2024, 2, 29, 13, 5, 9, 3, 60, -1) (2024, 2, 29, 7, 35, 9, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:05:09.000500 Thu Feb 060|+0530|IST|+05:30|% 2024 2 29 13 5 9 500
datetime.datetime(2024, 2, 29, 13, 0, fold=1) 2024-02-29 13:00:00 2024-02-29T13:00:00 2024-02-29 13:00 2024-02-29_13:00:00.000 2024-02-29 13:00:00 13:00:00 None None None None 1
Thu Feb 29 13:00:00 2024 (2024, 2, 29, 13, 0, 0, 3, 60, -1) (2024, 2, 29, 13, 0, 0, 3, 60, 0) 738945 3 datetime.IsoCalendarDate(year=2024, week=9, weekday=4) 2024-02-29 13:00:00.000000 Thu Feb 060||||% 2024 2 29 13 0 0 0
datetime.datetime(1970, 1, 1, 0, 0, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=68400))) 1970-01-01 00:00:00-05:00 1970-01-01T00:00:00-05:00 1970-01-01 00:00-05:00 1970-01-01_00:00:00.000-05:00 1970-01-01 00:00:00 00:00:00-05:00 UTC-05:00 -1 day, 19:00:00 UTC-05:00 None 0
Thu Jan  1 00:00:00 1970 (1970, 1, 1, 0, 0, 0, 3, 1, -1) (1970, 1, 1, 5, 0, 0, 3, 1, 0) 719163 3 datetime.IsoCalendarDate(year=1970, week=1, weekday=4) 1970-01-01 00:00:00.000000 Thu Jan 001|-0500|UTC-05:00|-05:00|% 1970 1 1 0 0 0 0
2024-03-01 13:05:09.123456 2023-12-30 23:05:09.123456 2025-03-01 13:05:09.123456 366 days, 13:05:09.123456 -367 days, 10:54:50.876544 2024-02-29 13:05:10 2023-02-28 13:05:09.123456 2024-02-29 00:00:00 2024-02-29 13:05:09.123456+05:30
True False True True True True False True False True
True True False 0:00:00 1 day, 0:00:00 True 1 2024-02-29 18:35:00+05:30 2024-02-29 08:05:00-05:00 2024-02-29 13:05:00+00:00 True 1709211900.0 1709211900.0 0.0 -0.5
2023-11-14 22:13:20+00:00 2023-11-15 03:43:20.123456+05:30 1969-12-31 19:00:00-05:00 1969-12-31 23:59:58.500000+00:00 2023-11-14 22:13:21+00:00 1970-01-01 00:00:01.000001+00:00 1970-01-01 00:00:01.000001+00:00
2024-01-02 03:04:05.000006 2024-01-02 03:00:00+05:30 2024-01-02 03:00:00 2024-01-02 03:00:00+00:00 2021-07-29 00:00:00 2024-02-29 00:00:00
0001-01-01 00:00:00 9999-12-31 23:59:59.999999 0:00:00.000001 1 9999 UTC UTC UTC-23:59 UTC+23:59 datetime.timezone(datetime.timedelta(days=-1, seconds=60)) IST datetime.timezone(datetime.timedelta(seconds=19800), 'IST') datetime.timezone(datetime.timedelta(days=-1, seconds=68400)) UTC-05:00 -1 day, 19:00:00 IST None True True True True
datetime.datetime(2024, 2, 29, 0, 0)
datetime.datetime(2024, 2, 29, 13, 0)
datetime.datetime(2024, 2, 29, 13, 5)
datetime.datetime(2024, 2, 29, 13, 5, 9)
datetime.datetime(2024, 2, 29, 13, 5, 9, 500000)
datetime.datetime(2024, 2, 29, 13, 5, 9, 123456)
datetime.datetime(2024, 2, 29, 13, 5, 9)
datetime.datetime(2024, 2, 29, 13, 5, 9, tzinfo=datetime.timezone.utc)
datetime.datetime(2024, 2, 29, 13, 5, 9, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800)))
datetime.datetime(2024, 2, 29, 13, 5, 9, 250000, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=57600)))
datetime.datetime(2024, 2, 29, 10, 0)
datetime.datetime(2024, 2, 29, 13, 5)
datetime.datetime(2024, 3, 1, 0, 0)
datetime.datetime(2025, 1, 1, 0, 0)
ValueError minute, second, and microsecond must be 0 when hour is 24
ValueError Invalid isoformat string: '2024-02-29T'
ValueError day 30 must be in range 1..29 for month 2 in year 2024
datetime.datetime(2024, 2, 29, 13, 5, 9, tzinfo=datetime.timezone.utc)
datetime.datetime(2024, 2, 29, 13, 5, 9, 123456, tzinfo=datetime.timezone(datetime.timedelta(seconds=19815)))
ValueError Invalid isoformat string: 'abc'
ValueError Invalid isoformat string: '2024-02-29T13:5'
ValueError Invalid isoformat string: '20240229130509'
ValueError second must be in 0..59, not 60
datetime.datetime(2024, 2, 29, 13, 5, 9)
datetime.datetime(2024, 2, 29, 13, 5)
datetime.datetime(2024, 2, 29, 13, 5, 9, 123456, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800)))
datetime.datetime(2024, 2, 29, 13, 5, 9)
datetime.datetime(2024, 2, 29, 0, 0)
datetime.datetime(1900, 1, 1, 13, 5)
datetime.datetime(2024, 2, 29, 0, 0)
datetime.datetime(2024, 2, 29, 0, 0, tzinfo=datetime.timezone.utc)
datetime.datetime(2024, 2, 29, 0, 0, tzinfo=datetime.timezone(datetime.timedelta(days=-1, seconds=68400), 'UTC'))
ValueError day 29 must be in range 1..28 for month 2 in year 2023
ValueError time data 'x' does not match format '%Y'
ValueError second must be in 0..59, not 61
OverflowError date value out of range
OverflowError date value out of range
TypeError can't subtract offset-naive and offset-aware datetimes
TypeError can't compare offset-naive and offset-aware datetimes
TypeError combine() argument 1 must be datetime.date, not int
TypeError argument must be int or float, not str
2024-07-01 12:00:00+02:00 2:00:00 1:00:00 CEST (2024, 7, 1, 12, 0, 0, 0, 183, 1) (2024, 7, 1, 10, 0, 0, 0, 183, 0) 2024-07-01 10:00:00+00:00 2024-07-01 11:00:00+01:00 2024-01-01 14:00:00+02:00 +0200 CEST 1:00:00 01:00:00+01:00 True
NotImplementedError a tzinfo subclass must implement utcoffset()
NotImplementedError a tzinfo subclass must implement utcoffset()
datetime None UTC True True True True True
True True True True True
```

