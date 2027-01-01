# fractions: format specs

`stdlib/fractions.py`. Each expected output is a python3.14 run of the same
program.

### format specs

```python
(python-run "from fractions import Fraction as F\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nv = F(-1234567, 1000)\nfor s in ['', '05', '>05', '=18', '<18', '^18', '+', '#', 'z', '.2', '05.1f', '<05.1f', 'z.0f', 'n', 'd', '*^19', '-,', '_.2f', '010,.2f', '.,f', '.4,f', '.f', '0f', '0<12.1f', '#g', '#.0f', '.0%', ' .1e', '.3G', '}>16']:\n    print(repr(s), end=' ')\n    t(lambda: format(v, s))\nfor n, d, s in [(1, 3, '.30f'), (2, 3, '.5f'), (1, 8, '.2f'), (3, 8, '.2f'), (1, 7, 'g'), (1, 7, '.3e'), (1, 70000, 'g'), (10 ** 7, 1, 'g'), (999999, 1, '.3g'), (0, 1, 'e'), (0, 1, 'g'), (0, 1, '.1%'), (-1, 1000, '.1f'), (-1, 1000, 'z.1f'), (1, 2, '+.0f'), (3, 2, '.0f'), (5, 1, '#'), (5, 1, '>8'), (10 ** 20, 7, ',.3f'), (1, 3, '012,.1f'), (1, 3, '.7_f'), (1, 10 ** 12, '.2E'), (2, 3, '8.1%')]:\n    print(repr(format(F(n, d), s)), end=' ')\nprint()\nprint(f\"{F(22, 7):.4f} {F(3, 4)} {F(3, 4)!r:>16}\", \"{:>6}|{:.2e}\".format(F(1, 2), F(1, 3)), \"%s %.2f\" % (F(1, 2), F(1, 3)))\n")
```
---
```output
'' '-1234567/1000'
'05' ValueError Invalid format specifier '05' for object of type 'Fraction'
'>05' ValueError Invalid format specifier '>05' for object of type 'Fraction'
'=18' '-     1234567/1000'
'<18' '-1234567/1000     '
'^18' '  -1234567/1000   '
'+' '-1234567/1000'
'#' '-1234567/1000'
'z' ValueError Invalid format specifier 'z' for object of type 'Fraction'
'.2' ValueError Invalid format specifier '.2' for object of type 'Fraction'
'05.1f' '-1234.6'
'<05.1f' ValueError Invalid format specifier '<05.1f' for object of type 'Fraction'
'z.0f' '-1235'
'n' ValueError Invalid format specifier 'n' for object of type 'Fraction'
'd' ValueError Invalid format specifier 'd' for object of type 'Fraction'
'*^19' '***-1234567/1000***'
'-,' '-1,234,567/1,000'
'_.2f' '-1_234.57'
'010,.2f' '-01,234.57'
'.,f' '-1234.567,000'
'.4,f' '-1234.567,0'
'.f' ValueError Invalid format specifier '.f' for object of type 'Fraction'
'0f' '-1234.567000'
'0<12.1f' '-1234.600000'
'#g' '-1234.57'
'#.0f' '-1235.'
'.0%' '-123457%'
' .1e' '-1.2e+03'
'.3G' '-1.23E+03'
'}>16' '}}}-1234567/1000'
'0.333333333333333333333333333333' '0.66667' '0.12' '0.38' '0.142857' '1.429e-01' '1.42857e-05' '1e+07' '1e+06' '0.000000e+00' '0' '0.0%' '-0.0' '0.0' '+0' '2' '5/1' '       5' '14,285,714,285,714,285,714.286' '00,000,000.3' '0.333_333_3' '1.00E-12' '   66.7%' 
3.1429 3/4   Fraction(3, 4)    1/2|3.33e-01 1/2 0.33
```

