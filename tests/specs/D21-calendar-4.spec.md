# calendar: HTML year pages, HTMLCalendar subclasses and the locale calendars

`stdlib/calendar.py`, on the `datetime` module. Each expected output is a
python3.14 run of the same program.

### HTML year pages, HTMLCalendar subclasses and the locale calendars

```python
(python-run "import calendar as C\nimport datetime\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nh = C.HTMLCalendar()\np = h.formatyearpage(2024)\nprint(type(p).__name__, len(p), p[:120], p[-40:])\nprint(h.formatyearpage(2024, 4, None, \"ascii\")[:400].decode())\nprint(repr(h.formatday(0, 3)), repr(h.formatday(9, 3)), h.formatweekday(6), h.formatweekheader(), h.formatmonthname(2024, 5), h.formatmonthname(2024, 5, False), h.formatweek([(1, 0), (0, 1)]))\nclass Mine(C.HTMLCalendar):\n    cssclasses = [\"a\", \"b\", \"c\", \"d\", \"e\", \"f\", \"g\"]\n    cssclass_noday = \"x\"\nprint(Mine(6).formatweekheader(), Mine().formatweek([(0, 0), (5, 6)]))\nlc = C.LocaleTextCalendar(locale=\"C\")\nprint(lc.formatmonth(2024, 1), end=\"\")\nprint(C.LocaleHTMLCalendar(0, \"C\").formatmonthname(2024, 1), C.LocaleTextCalendar().formatweekheader(3), lc.locale)\nprint(isinstance(lc, C.TextCalendar), isinstance(h, C.Calendar), issubclass(C.LocaleHTMLCalendar, C.HTMLCalendar))\n")
```
---
```output
bytes 15162 b'<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" "http://www.w3.org/TR/xh' b'able>\n</td></tr></table></body>\n</html>\n'
<?xml version="1.0" encoding="ascii"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">
<html>
<head>
<meta http-equiv="Content-Type" content="text/html; charset=ascii" />
<title>Calendar for 2024</title>
</head>
<body>
<table border="0" cellpadding="0" cellspacing="0" class="year">
<tr><th colspan="4" class="year">2024</th></tr><tr><td>
'<td class="noday">&nbsp;</td>' '<td class="thu">9</td>' <th class="sun">Sun</th> <tr><th class="mon">Mon</th><th class="tue">Tue</th><th class="wed">Wed</th><th class="thu">Thu</th><th class="fri">Fri</th><th class="sat">Sat</th><th class="sun">Sun</th></tr> <tr><th colspan="7" class="month">May 2024</th></tr> <tr><th colspan="7" class="month">May</th></tr> <tr><td class="mon">1</td><td class="noday">&nbsp;</td></tr>
<tr><th class="sun">Sun</th><th class="mon">Mon</th><th class="tue">Tue</th><th class="wed">Wed</th><th class="thu">Thu</th><th class="fri">Fri</th><th class="sat">Sat</th></tr> <tr><td class="x">&nbsp;</td><td class="g">5</td></tr>
    January 2024
Mo Tu We Th Fr Sa Su
 1  2  3  4  5  6  7
 8  9 10 11 12 13 14
15 16 17 18 19 20 21
22 23 24 25 26 27 28
29 30 31
<tr><th colspan="7" class="month">January 2024</th></tr> Mon Tue Wed Thu Fri Sat Sun C
True True True
```

