# calendar: leap years, weekdays, month ranges and text calendars

`stdlib/calendar.py`, on the `datetime` module. Each expected output is a
python3.14 run of the same program.

### leap years, weekdays, month ranges and the module's text calendars

```python
(python-run "import sys\nimport calendar as C\ndef t(f):\n    try:\n        r = f()\n        print(repr(r))\n    except Exception as e:\n        print(type(e).__name__, e)\nprint(C.MONDAY, repr(C.MONDAY), repr(C.SUNDAY), repr(C.JANUARY), repr(C.DECEMBER), C.DECEMBER, C.Month(3), repr(C.Day(4)), C.MAY + 1, int(C.FRIDAY), C.Day.SATURDAY.name, C.Month.MAY.value, f\"{C.MARCH}\", \"%d\" % C.APRIL, C.MONDAY == 0, len(C.Month), len(C.Day))\nprint(list(C.day_name), list(C.day_abbr), list(C.month_name), list(C.month_abbr))\nprint(C.day_name[0], C.day_name[-1], C.month_name[1:4], C.month_abbr[12], len(C.day_name), len(C.month_abbr), C.day_abbr[2:5])\nfor y in (1, 4, 100, 400, 1900, 2000, 2023, 2024, 2100, 9999, 0, -4):\n    print(y, C.isleap(y), end=\" \")\nprint()\nprint(C.leapdays(2000, 2024), C.leapdays(1, 10000), C.leapdays(2024, 2000), C.leapdays(1900, 1901), C.leapdays(-100, 100), C.leapdays(5, 5))\nfor args in ((2024, 1, 1), (2000, 2, 29), (1, 1, 1), (9999, 12, 31), (10000, 1, 1), (0, 1, 1), (-1, 3, 1), (12345, 6, 7), (1970, 1, 1)):\n    t(lambda: C.weekday(*args))\nfor args in ((2024, 2), (2023, 2), (1900, 2), (2000, 2), (2024, 12), (2024, 0), (2024, 13), (1, 1), (9999, 12), (2026, 7)):\n    t(lambda: C.monthrange(*args))\ntry:\n    C.monthrange(2024, 13)\nexcept IndexError as e:\n    print(\"IndexError too:\", e, isinstance(e, ValueError), isinstance(e, C.IllegalMonthError), e.month)\nt(lambda: C.setfirstweekday(7)); t(lambda: C.setfirstweekday(-1))\ntry:\n    C.setfirstweekday(9)\nexcept C.IllegalWeekdayError as e:\n    print(e, e.weekday, isinstance(e, ValueError), C.error is ValueError)\nprint(C.firstweekday(), C.monthcalendar(2024, 2), C.weekheader(2), C.weekheader(3), C.weekheader(9), C.weekheader(1))\nC.setfirstweekday(C.SUNDAY)\nprint(C.firstweekday(), C.monthcalendar(2024, 2), C.weekheader(2))\nprint(C.month(2024, 2), end=\"\")\nC.setfirstweekday(0)\nprint(C.month(2024, 2), end=\"\")\nprint(C.month(2026, 12, 3, 2), end=\"\")\nprint(C.month(2015, 2), end=\"\")\nC.prmonth(1, 1)\nC.prmonth(9999, 12, 4)\nprint(repr(C.week([(1, 0), (2, 1), (0, 2)], 3)))\nC.prweek([(29, 3), (30, 4), (0, 5), (0, 6)], 2); print(\"|\")\nprint(C.calendar(2024), end=\"\")\nprint(C.calendar(2025, 3, 1, 4, 4), end=\"\")\nprint(C.calendar(1, 2, 2, 2, 2)[:400], end=\"|\\n\")\nC.prcal(2026, m=6)\nprint(C.timegm((1970, 1, 1, 0, 0, 0)), C.timegm((2024, 2, 29, 12, 30, 15, 3, 60, 0)), C.timegm((1969, 12, 31, 23, 59, 59)), C.timegm((2000, 1, 1, 0, 0, 0)), C.timegm((2024, 1, 32, 25, 61, 61)), C.timegm((1, 1, 1, 0, 0, 0)))\nt(lambda: C.timegm((2024, 13, 1, 0, 0, 0)))\nprint(repr(C.formatstring([\"a\", \"bb\", \"ccc\"], 5, 2)), repr(C.formatstring([\"x\"])))\nC.format([\"a\", \"b\"], 4, 1)\nprint(C.mdays, C.EPOCH)\n")
```
---
```output
0 calendar.MONDAY calendar.SUNDAY calendar.JANUARY calendar.DECEMBER 12 3 calendar.FRIDAY 6 4 SATURDAY 5 3 4 True 12 7
['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'] ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'] ['', 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'] ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
Monday Sunday ['January', 'February', 'March'] Dec 7 13 ['Wed', 'Thu', 'Fri']
1 False 4 True 100 False 400 True 1900 False 2000 True 2023 False 2024 True 2100 False 9999 False 0 True -4 True 
6 2424 -6 0 49 0
calendar.MONDAY
calendar.TUESDAY
calendar.MONDAY
calendar.FRIDAY
calendar.SATURDAY
calendar.SATURDAY
calendar.MONDAY
calendar.THURSDAY
calendar.THURSDAY
(calendar.THURSDAY, 29)
(calendar.WEDNESDAY, 28)
(calendar.THURSDAY, 28)
(calendar.TUESDAY, 29)
(calendar.SUNDAY, 31)
IllegalMonthError bad month number 0; must be 1-12
IllegalMonthError bad month number 13; must be 1-12
(calendar.MONDAY, 31)
(calendar.WEDNESDAY, 31)
(calendar.WEDNESDAY, 31)
IndexError too: bad month number 13; must be 1-12 True True 13
IllegalWeekdayError bad weekday number 7; must be 0 (Monday) to 6 (Sunday)
IllegalWeekdayError bad weekday number -1; must be 0 (Monday) to 6 (Sunday)
bad weekday number 9; must be 0 (Monday) to 6 (Sunday) 9 True True
0 [[0, 0, 0, 1, 2, 3, 4], [5, 6, 7, 8, 9, 10, 11], [12, 13, 14, 15, 16, 17, 18], [19, 20, 21, 22, 23, 24, 25], [26, 27, 28, 29, 0, 0, 0]] Mo Tu We Th Fr Sa Su Mon Tue Wed Thu Fri Sat Sun   Monday   Tuesday  Wednesday  Thursday   Friday   Saturday   Sunday  M T W T F S S
6 [[0, 0, 0, 0, 1, 2, 3], [4, 5, 6, 7, 8, 9, 10], [11, 12, 13, 14, 15, 16, 17], [18, 19, 20, 21, 22, 23, 24], [25, 26, 27, 28, 29, 0, 0]] Su Mo Tu We Th Fr Sa
   February 2024
Su Mo Tu We Th Fr Sa
             1  2  3
 4  5  6  7  8  9 10
11 12 13 14 15 16 17
18 19 20 21 22 23 24
25 26 27 28 29
   February 2024
Mo Tu We Th Fr Sa Su
          1  2  3  4
 5  6  7  8  9 10 11
12 13 14 15 16 17 18
19 20 21 22 23 24 25
26 27 28 29
       December 2026

Mon Tue Wed Thu Fri Sat Sun

      1   2   3   4   5   6

  7   8   9  10  11  12  13

 14  15  16  17  18  19  20

 21  22  23  24  25  26  27

 28  29  30  31

   February 2015
Mo Tu We Th Fr Sa Su
                   1
 2  3  4  5  6  7  8
 9 10 11 12 13 14 15
16 17 18 19 20 21 22
23 24 25 26 27 28
     January 1
Mo Tu We Th Fr Sa Su
 1  2  3  4  5  6  7
 8  9 10 11 12 13 14
15 16 17 18 19 20 21
22 23 24 25 26 27 28
29 30 31
          December 9999
Mon  Tue  Wed  Thu  Fri  Sat  Sun
            1    2    3    4    5
  6    7    8    9   10   11   12
 13   14   15   16   17   18   19
 20   21   22   23   24   25   26
 27   28   29   30   31
'  1   2    '
29 30      |
                                  2024

      January                   February                   March
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
 1  2  3  4  5  6  7                1  2  3  4                   1  2  3
 8  9 10 11 12 13 14       5  6  7  8  9 10 11       4  5  6  7  8  9 10
15 16 17 18 19 20 21      12 13 14 15 16 17 18      11 12 13 14 15 16 17
22 23 24 25 26 27 28      19 20 21 22 23 24 25      18 19 20 21 22 23 24
29 30 31                  26 27 28 29               25 26 27 28 29 30 31

       April                      May                       June
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
 1  2  3  4  5  6  7             1  2  3  4  5                      1  2
 8  9 10 11 12 13 14       6  7  8  9 10 11 12       3  4  5  6  7  8  9
15 16 17 18 19 20 21      13 14 15 16 17 18 19      10 11 12 13 14 15 16
22 23 24 25 26 27 28      20 21 22 23 24 25 26      17 18 19 20 21 22 23
29 30                     27 28 29 30 31            24 25 26 27 28 29 30

        July                     August                  September
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
 1  2  3  4  5  6  7                1  2  3  4                         1
 8  9 10 11 12 13 14       5  6  7  8  9 10 11       2  3  4  5  6  7  8
15 16 17 18 19 20 21      12 13 14 15 16 17 18       9 10 11 12 13 14 15
22 23 24 25 26 27 28      19 20 21 22 23 24 25      16 17 18 19 20 21 22
29 30 31                  26 27 28 29 30 31         23 24 25 26 27 28 29
                                                    30

      October                   November                  December
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
    1  2  3  4  5  6                   1  2  3                         1
 7  8  9 10 11 12 13       4  5  6  7  8  9 10       2  3  4  5  6  7  8
14 15 16 17 18 19 20      11 12 13 14 15 16 17       9 10 11 12 13 14 15
21 22 23 24 25 26 27      18 19 20 21 22 23 24      16 17 18 19 20 21 22
28 29 30 31               25 26 27 28 29 30         23 24 25 26 27 28 29
                                                    30 31
                                                          2025

          January                        February                        March                          April
Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun
          1   2   3   4   5                          1   2                          1   2          1   2   3   4   5   6
  6   7   8   9  10  11  12      3   4   5   6   7   8   9      3   4   5   6   7   8   9      7   8   9  10  11  12  13
 13  14  15  16  17  18  19     10  11  12  13  14  15  16     10  11  12  13  14  15  16     14  15  16  17  18  19  20
 20  21  22  23  24  25  26     17  18  19  20  21  22  23     17  18  19  20  21  22  23     21  22  23  24  25  26  27
 27  28  29  30  31             24  25  26  27  28             24  25  26  27  28  29  30     28  29  30
                                                               31

            May                            June                           July                          August
Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun
              1   2   3   4                              1          1   2   3   4   5   6                      1   2   3
  5   6   7   8   9  10  11      2   3   4   5   6   7   8      7   8   9  10  11  12  13      4   5   6   7   8   9  10
 12  13  14  15  16  17  18      9  10  11  12  13  14  15     14  15  16  17  18  19  20     11  12  13  14  15  16  17
 19  20  21  22  23  24  25     16  17  18  19  20  21  22     21  22  23  24  25  26  27     18  19  20  21  22  23  24
 26  27  28  29  30  31         23  24  25  26  27  28  29     28  29  30  31                 25  26  27  28  29  30  31
                                30

         September                       October                        November                       December
Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun    Mon Tue Wed Thu Fri Sat Sun
  1   2   3   4   5   6   7              1   2   3   4   5                          1   2      1   2   3   4   5   6   7
  8   9  10  11  12  13  14      6   7   8   9  10  11  12      3   4   5   6   7   8   9      8   9  10  11  12  13  14
 15  16  17  18  19  20  21     13  14  15  16  17  18  19     10  11  12  13  14  15  16     15  16  17  18  19  20  21
 22  23  24  25  26  27  28     20  21  22  23  24  25  26     17  18  19  20  21  22  23     22  23  24  25  26  27  28
 29  30                         27  28  29  30  31             24  25  26  27  28  29  30     29  30  31
                    1



      January               February

Mo Tu We Th Fr Sa Su  Mo Tu We Th Fr Sa Su

 1  2  3  4  5  6  7            1  2  3  4

 8  9 10 11 12 13 14   5  6  7  8  9 10 11

15 16 17 18 19 20 21  12 13 14 15 16 17 18

22 23 24 25 26 27 28  19 20 21 22 23 24 25

29 30 31              26 27 28



       March                 April

Mo Tu We Th Fr Sa Su  Mo Tu We Th Fr Sa Su

   |
                                                                         2026

      January                   February                   March                     April                      May                       June
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
          1  2  3  4                         1                         1             1  2  3  4  5                   1  2  3       1  2  3  4  5  6  7
 5  6  7  8  9 10 11       2  3  4  5  6  7  8       2  3  4  5  6  7  8       6  7  8  9 10 11 12       4  5  6  7  8  9 10       8  9 10 11 12 13 14
12 13 14 15 16 17 18       9 10 11 12 13 14 15       9 10 11 12 13 14 15      13 14 15 16 17 18 19      11 12 13 14 15 16 17      15 16 17 18 19 20 21
19 20 21 22 23 24 25      16 17 18 19 20 21 22      16 17 18 19 20 21 22      20 21 22 23 24 25 26      18 19 20 21 22 23 24      22 23 24 25 26 27 28
26 27 28 29 30 31         23 24 25 26 27 28         23 24 25 26 27 28 29      27 28 29 30               25 26 27 28 29 30 31      29 30
                                                    30 31

        July                     August                  September                  October                   November                  December
Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su      Mo Tu We Th Fr Sa Su
       1  2  3  4  5                      1  2          1  2  3  4  5  6                1  2  3  4                         1          1  2  3  4  5  6
 6  7  8  9 10 11 12       3  4  5  6  7  8  9       7  8  9 10 11 12 13       5  6  7  8  9 10 11       2  3  4  5  6  7  8       7  8  9 10 11 12 13
13 14 15 16 17 18 19      10 11 12 13 14 15 16      14 15 16 17 18 19 20      12 13 14 15 16 17 18       9 10 11 12 13 14 15      14 15 16 17 18 19 20
20 21 22 23 24 25 26      17 18 19 20 21 22 23      21 22 23 24 25 26 27      19 20 21 22 23 24 25      16 17 18 19 20 21 22      21 22 23 24 25 26 27
27 28 29 30 31            24 25 26 27 28 29 30      28 29 30                  26 27 28 29 30 31         23 24 25 26 27 28 29      28 29 30 31
                          31                                                                            30
0 1709209815 -1 946684800 1706839321 -62135596800
ValueError month must be in 1..12, not 13
'  a      bb    ccc ' '         x          '
 a    b  
[0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31] 1970
```

