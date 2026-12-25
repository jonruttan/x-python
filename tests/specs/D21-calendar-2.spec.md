# calendar: Calendar's iterators and TextCalendar

`stdlib/calendar.py`, on the `datetime` module. Each expected output is a
python3.14 run of the same program.

### Calendar's iterators and TextCalendar

```python
(python-run "import calendar as C\nimport datetime\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nfor fw in (0, 3, 6, 7, -1, 13):\n    k = C.Calendar(fw)\n    print(fw, k.firstweekday, k.getfirstweekday(), list(k.iterweekdays()))\nk = C.Calendar()\nprint(list(k.itermonthdays(2024, 2)), list(k.itermonthdays2(2024, 3))[:9])\nprint(list(k.itermonthdays3(2024, 3))[:3], list(k.itermonthdays3(2024, 3))[-3:], list(k.itermonthdays4(2024, 12))[-3:])\nprint([str(d) for d in k.itermonthdates(2024, 2)][:3], len(list(k.itermonthdates(2024, 2))))\nprint(k.monthdatescalendar(2024, 2)[0][0], k.monthdays2calendar(2024, 2)[-1], k.monthdayscalendar(2021, 2))\nk.firstweekday = 6\nprint(k.monthdayscalendar(2021, 2), k.monthdayscalendar(2026, 12), list(k.itermonthdays4(2026, 12))[:2])\nk.setfirstweekday(2)\nprint(k.firstweekday, list(k.itermonthdays(2026, 12)))\ny = C.Calendar().yeardayscalendar(2024)\nprint(len(y), [len(r) for r in y], y[0][1][:2], y[3][2][-1])\ny = C.Calendar(6).yeardays2calendar(2024, 5)\nprint(len(y), [len(r) for r in y], y[2][1][0])\ny = C.Calendar().yeardatescalendar(2024, 4)\nprint(len(y), [len(r) for r in y], y[0][0][0][0], y[-1][-1][-1][-1])\nt(lambda: list(C.Calendar().itermonthdates(1, 1)))\nt(lambda: list(C.Calendar().itermonthdates(9999, 12)))\nprint(list(C.Calendar().itermonthdays(1, 1))[:3], list(C.Calendar().itermonthdays3(9999, 12))[-2:])\nt(lambda: list(C.Calendar().itermonthdays(2024, 13)))\ntc = C.TextCalendar(C.SUNDAY)\nprint(tc.formatmonth(2024, 9, 4), end=\"\")\nprint(repr(tc.formatday(0, 1, 3)), repr(tc.formatday(7, 1, 4)), repr(tc.formatweekday(3, 2)), repr(tc.formatweekday(3, 9)), repr(tc.formatweekday(3, 12)), repr(tc.formatweekday(3, 5)), repr(tc.formatweekheader(4)))\nprint(repr(tc.formatmonthname(2024, 9, 20)), repr(tc.formatmonthname(2024, 9, 20, False)), repr(tc.formatmonthname(-5, 1, 10)))\nprint(tc.formatyear(2024, 2, 1, 6, 2), end=\"\")\ntc.pryear(2023, 3)\ntc.prmonth(2024, 2, l=2)\n")
```
---
```output
0 0 0 [0, 1, 2, 3, 4, 5, 6]
3 3 3 [3, 4, 5, 6, 0, 1, 2]
6 6 6 [6, 0, 1, 2, 3, 4, 5]
7 0 0 [0, 1, 2, 3, 4, 5, 6]
-1 6 6 [6, 0, 1, 2, 3, 4, 5]
13 6 6 [6, 0, 1, 2, 3, 4, 5]
[0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 0, 0, 0] [(0, 0), (0, 1), (0, 2), (0, 3), (1, 4), (2, 5), (3, 6), (4, 0), (5, 1)]
[(2024, 2, 26), (2024, 2, 27), (2024, 2, 28)] [(2024, 3, 29), (2024, 3, 30), (2024, 3, 31)] [(2025, 1, 3, 4), (2025, 1, 4, 5), (2025, 1, 5, 6)]
['2024-01-29', '2024-01-30', '2024-01-31'] 35
2024-01-29 [(26, 0), (27, 1), (28, 2), (29, 3), (0, 4), (0, 5), (0, 6)] [[1, 2, 3, 4, 5, 6, 7], [8, 9, 10, 11, 12, 13, 14], [15, 16, 17, 18, 19, 20, 21], [22, 23, 24, 25, 26, 27, 28]]
[[0, 1, 2, 3, 4, 5, 6], [7, 8, 9, 10, 11, 12, 13], [14, 15, 16, 17, 18, 19, 20], [21, 22, 23, 24, 25, 26, 27], [28, 0, 0, 0, 0, 0, 0]] [[0, 0, 1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11, 12], [13, 14, 15, 16, 17, 18, 19], [20, 21, 22, 23, 24, 25, 26], [27, 28, 29, 30, 31, 0, 0]] [(2026, 11, 29, 6), (2026, 11, 30, 0)]
2 [0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 0, 0, 0, 0, 0]
4 [3, 3, 3, 3] [[0, 0, 0, 1, 2, 3, 4], [5, 6, 7, 8, 9, 10, 11]] [30, 31, 0, 0, 0, 0, 0]
3 [5, 5, 2] [(1, 6), (2, 0), (3, 1), (4, 2), (5, 3), (6, 4), (7, 5)]
3 [4, 4, 4] 2024-01-01 2025-01-05
[datetime.date(1, 1, 1), datetime.date(1, 1, 2), datetime.date(1, 1, 3), datetime.date(1, 1, 4), datetime.date(1, 1, 5), datetime.date(1, 1, 6), datetime.date(1, 1, 7), datetime.date(1, 1, 8), datetime.date(1, 1, 9), datetime.date(1, 1, 10), datetime.date(1, 1, 11), datetime.date(1, 1, 12), datetime.date(1, 1, 13), datetime.date(1, 1, 14), datetime.date(1, 1, 15), datetime.date(1, 1, 16), datetime.date(1, 1, 17), datetime.date(1, 1, 18), datetime.date(1, 1, 19), datetime.date(1, 1, 20), datetime.date(1, 1, 21), datetime.date(1, 1, 22), datetime.date(1, 1, 23), datetime.date(1, 1, 24), datetime.date(1, 1, 25), datetime.date(1, 1, 26), datetime.date(1, 1, 27), datetime.date(1, 1, 28), datetime.date(1, 1, 29), datetime.date(1, 1, 30), datetime.date(1, 1, 31), datetime.date(1, 2, 1), datetime.date(1, 2, 2), datetime.date(1, 2, 3), datetime.date(1, 2, 4)]
ValueError year must be in 1..9999, not 10000
[1, 2, 3] [(10000, 1, 1), (10000, 1, 2)]
IllegalMonthError bad month number 13; must be 1-12
          September 2024
Sun  Mon  Tue  Wed  Thu  Fri  Sat
  1    2    3    4    5    6    7
  8    9   10   11   12   13   14
 15   16   17   18   19   20   21
 22   23   24   25   26   27   28
 29   30
'   ' '  7 ' 'Th' ' Thursday' '  Thursday  ' ' Thu ' 'Sun  Mon  Tue  Wed  Thu  Fri  Sat '
'   September 2024   ' '     September      ' 'January -5'
                     2024

      January                   February
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
    1  2  3  4  5  6                   1  2  3
 7  8  9 10 11 12 13       4  5  6  7  8  9 10
14 15 16 17 18 19 20      11 12 13 14 15 16 17
21 22 23 24 25 26 27      18 19 20 21 22 23 24
28 29 30 31               25 26 27 28 29

       March                     April
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
                1  2          1  2  3  4  5  6
 3  4  5  6  7  8  9       7  8  9 10 11 12 13
10 11 12 13 14 15 16      14 15 16 17 18 19 20
17 18 19 20 21 22 23      21 22 23 24 25 26 27
24 25 26 27 28 29 30      28 29 30
31

        May                       June
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
          1  2  3  4                         1
 5  6  7  8  9 10 11       2  3  4  5  6  7  8
12 13 14 15 16 17 18       9 10 11 12 13 14 15
19 20 21 22 23 24 25      16 17 18 19 20 21 22
26 27 28 29 30 31         23 24 25 26 27 28 29
                          30

        July                     August
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
    1  2  3  4  5  6                   1  2  3
 7  8  9 10 11 12 13       4  5  6  7  8  9 10
14 15 16 17 18 19 20      11 12 13 14 15 16 17
21 22 23 24 25 26 27      18 19 20 21 22 23 24
28 29 30 31               25 26 27 28 29 30 31

     September                  October
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
 1  2  3  4  5  6  7             1  2  3  4  5
 8  9 10 11 12 13 14       6  7  8  9 10 11 12
15 16 17 18 19 20 21      13 14 15 16 17 18 19
22 23 24 25 26 27 28      20 21 22 23 24 25 26
29 30                     27 28 29 30 31

      November                  December
Su Mo Tu We Th Fr Sa      Su Mo Tu We Th Fr Sa
                1  2       1  2  3  4  5  6  7
 3  4  5  6  7  8  9       8  9 10 11 12 13 14
10 11 12 13 14 15 16      15 16 17 18 19 20 21
17 18 19 20 21 22 23      22 23 24 25 26 27 28
24 25 26 27 28 29 30      29 30 31
                                             2023

          January                          February                          March
Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat
  1   2   3   4   5   6   7                    1   2   3   4                    1   2   3   4
  8   9  10  11  12  13  14        5   6   7   8   9  10  11        5   6   7   8   9  10  11
 15  16  17  18  19  20  21       12  13  14  15  16  17  18       12  13  14  15  16  17  18
 22  23  24  25  26  27  28       19  20  21  22  23  24  25       19  20  21  22  23  24  25
 29  30  31                       26  27  28                       26  27  28  29  30  31

           April                             May                              June
Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat
                          1            1   2   3   4   5   6                        1   2   3
  2   3   4   5   6   7   8        7   8   9  10  11  12  13        4   5   6   7   8   9  10
  9  10  11  12  13  14  15       14  15  16  17  18  19  20       11  12  13  14  15  16  17
 16  17  18  19  20  21  22       21  22  23  24  25  26  27       18  19  20  21  22  23  24
 23  24  25  26  27  28  29       28  29  30  31                   25  26  27  28  29  30
 30

            July                            August                         September
Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat
                          1                1   2   3   4   5                            1   2
  2   3   4   5   6   7   8        6   7   8   9  10  11  12        3   4   5   6   7   8   9
  9  10  11  12  13  14  15       13  14  15  16  17  18  19       10  11  12  13  14  15  16
 16  17  18  19  20  21  22       20  21  22  23  24  25  26       17  18  19  20  21  22  23
 23  24  25  26  27  28  29       27  28  29  30  31               24  25  26  27  28  29  30
 30  31

          October                          November                         December
Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat      Sun Mon Tue Wed Thu Fri Sat
  1   2   3   4   5   6   7                    1   2   3   4                            1   2
  8   9  10  11  12  13  14        5   6   7   8   9  10  11        3   4   5   6   7   8   9
 15  16  17  18  19  20  21       12  13  14  15  16  17  18       10  11  12  13  14  15  16
 22  23  24  25  26  27  28       19  20  21  22  23  24  25       17  18  19  20  21  22  23
 29  30  31                       26  27  28  29  30               24  25  26  27  28  29  30
                                                                   31
   February 2024

Su Mo Tu We Th Fr Sa

             1  2  3

 4  5  6  7  8  9 10

11 12 13 14 15 16 17

18 19 20 21 22 23 24

25 26 27 28 29

```

