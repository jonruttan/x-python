# fractions: building a Fraction, its parts and limit_denominator

`stdlib/fractions.py`. Each expected output is a python3.14 run of the same
program.

### building a Fraction, its parts and limit_denominator

```python
(python-run "from fractions import Fraction as F\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nfor s in ['3 / 4', ' 3/4 ', '-10/4', '+3/-4', '1_0/2_0', '1__0', '_1', '1_', '.5', '5.', '5.e2', '.e2', '1e-3', '1E+2', '1/2.5', '', '-', '1.2_3e1_0', '3/0', '1 2', '-.5', '1/', '1._5', '-0.125']:\n    print(repr(s), end=' ')\n    t(lambda: F(s))\nfor a in [(), (3,), (6, -4), (0, 5), (None,), (1.5, 2), ('1', '2'), (1j,), ([],), (1, 0), (1, None), (True,), (0.1,), (float('nan'),), (float('inf'),), (int,), (F(1, 2), F(3, 4)), (F(7, 2),)]:\n    print(a, end=' ')\n    t(lambda: F(*a))\nfor m in [F.from_float, F.from_decimal, F.from_number]:\n    for v in [1, 1.5, True, '1', F(1, 2), 1j]:\n        t(lambda: m(v))\nclass Ratio:\n    def as_integer_ratio(self):\n        return (3, 2)\nprint(F(Ratio()), F.from_number(Ratio()))\na = F(-7, 3)\nprint(a.numerator, a.denominator, a.real, a.imag, a.conjugate(), a.is_integer(), F(4).is_integer(), a.as_integer_ratio())\nprint(str(a), repr(a), str(F(4)), [F(1, 2)])\nt(lambda: setattr(a, 'numerator', 2))\nfor v, m in [('3.141592653589793', 10), ('3.141592653589793', 100), ('3.141592653589793', 1000000), ('-4321/8765', 1000), ('1/2', 1), ('3/2', 1), ('0', 5)]:\n    print(F(v).limit_denominator(m), end=' ')\nprint(F(1.1).limit_denominator())\nt(lambda: F(1, 2).limit_denominator(0))\nclass Sub(F):\n    pass\ns = Sub(3, 6)\nprint(repr(s), type(s + 1).__name__, type(-s).__name__, s == F(1, 2), isinstance(s, F))\nimport copy\nprint(copy.copy(a) is a, copy.deepcopy(a) is a, repr(copy.copy(s)), a.__reduce__() == (F, (-7, 3)))\n")
```
---
```output
'3 / 4' Fraction(3, 4)
' 3/4 ' Fraction(3, 4)
'-10/4' Fraction(-5, 2)
'+3/-4' ValueError Invalid literal for Fraction: '+3/-4'
'1_0/2_0' Fraction(1, 2)
'1__0' ValueError Invalid literal for Fraction: '1__0'
'_1' ValueError Invalid literal for Fraction: '_1'
'1_' ValueError Invalid literal for Fraction: '1_'
'.5' Fraction(1, 2)
'5.' Fraction(5, 1)
'5.e2' Fraction(500, 1)
'.e2' ValueError Invalid literal for Fraction: '.e2'
'1e-3' Fraction(1, 1000)
'1E+2' Fraction(100, 1)
'1/2.5' ValueError Invalid literal for Fraction: '1/2.5'
'' ValueError Invalid literal for Fraction: ''
'-' ValueError Invalid literal for Fraction: '-'
'1.2_3e1_0' Fraction(12300000000, 1)
'3/0' ZeroDivisionError Fraction(3, 0)
'1 2' ValueError Invalid literal for Fraction: '1 2'
'-.5' Fraction(-1, 2)
'1/' ValueError Invalid literal for Fraction: '1/'
'1._5' ValueError Invalid literal for Fraction: '1._5'
'-0.125' Fraction(-1, 8)
() Fraction(0, 1)
(3,) Fraction(3, 1)
(6, -4) Fraction(-3, 2)
(0, 5) Fraction(0, 1)
(None,) TypeError argument should be a string or a Rational instance or have the as_integer_ratio() method
(1.5, 2) TypeError both arguments should be Rational instances
('1', '2') TypeError both arguments should be Rational instances
(1j,) TypeError argument should be a string or a Rational instance or have the as_integer_ratio() method
([],) TypeError argument should be a string or a Rational instance or have the as_integer_ratio() method
(1, 0) ZeroDivisionError Fraction(1, 0)
(1, None) Fraction(1, 1)
(True,) Fraction(1, 1)
(0.1,) Fraction(3602879701896397, 36028797018963968)
(nan,) ValueError cannot convert NaN to integer ratio
(inf,) OverflowError cannot convert Infinity to integer ratio
(<class 'int'>,) TypeError argument should be a string or a Rational instance or have the as_integer_ratio() method
(Fraction(1, 2), Fraction(3, 4)) Fraction(2, 3)
(Fraction(7, 2),) Fraction(7, 2)
Fraction(1, 1)
Fraction(3, 2)
Fraction(1, 1)
TypeError Fraction.from_float() only takes floats, not '1' (str)
TypeError Fraction.from_float() only takes floats, not Fraction(1, 2) (Fraction)
TypeError Fraction.from_float() only takes floats, not 1j (complex)
Fraction(1, 1)
TypeError Fraction.from_decimal() only takes Decimals, not 1.5 (float)
Fraction(1, 1)
TypeError Fraction.from_decimal() only takes Decimals, not '1' (str)
TypeError Fraction.from_decimal() only takes Decimals, not Fraction(1, 2) (Fraction)
TypeError Fraction.from_decimal() only takes Decimals, not 1j (complex)
Fraction(1, 1)
Fraction(3, 2)
Fraction(1, 1)
TypeError argument should be a Rational instance or have the as_integer_ratio() method
Fraction(1, 2)
TypeError argument should be a Rational instance or have the as_integer_ratio() method
3/2 3/2
-7 3 -7/3 0 -7/3 False True (-7, 3)
-7/3 Fraction(-7, 3) 4 [Fraction(1, 2)]
AttributeError property 'numerator' of 'Fraction' object has no setter
22/7 311/99 3126535/995207 -281/570 0 1 0 11/10
ValueError max_denominator should be at least 1
Sub(1, 2) Fraction Fraction True True
True True Sub(1, 2) True
```

