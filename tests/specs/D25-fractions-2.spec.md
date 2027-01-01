# fractions: arithmetic, comparison, rounding and hashing

`stdlib/fractions.py`. Each expected output is a python3.14 run of the same
program.

### arithmetic, comparison, rounding and hashing

```python
(python-run "from fractions import Fraction as F\nimport math\nimport operator as o\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\na, b = F(-7, 3), F(5, 4)\nfor n, f in [('add', o.add), ('sub', o.sub), ('mul', o.mul), ('truediv', o.truediv), ('floordiv', o.floordiv), ('mod', o.mod), ('divmod', divmod)]:\n    print(n, f(a, b), f(b, a), f(a, 2), f(2, a), f(b, 0.5), f(0.5, b), repr(f(F(1, 2), F(1, 2))))\nfor f in [o.lt, o.le, o.gt, o.ge, o.eq, o.ne]:\n    print(f.__name__, [f(a, v) for v in (b, a, -2, 0, -2.5, float('nan'), float('inf'))], [f(v, b) for v in (a, b, 1, 1.25, 2)])\nprint(b + 1j, 1j * b, b == 1.25, b == (1.25 + 0j), 1.25 == b, F(3) == 3, 3 == F(3), F(1, 2) == 'a', F(1, 3) == 1 / 3)\nprint(F(2, 3) ** 2, F(-2, 3) ** -3, F(2, 3) ** 0, F(1, 4) ** F(1, 2), 2 ** F(3), 2 ** F(-3), 4 ** F(1, 2), F(1, 4) ** 0.5, 0.5 ** F(2), F(4) ** F(1, 2))\nfor f in [lambda: pow(F(2), 3, 5), lambda: F(0) ** -2, lambda: F(1) // 0, lambda: F(3) / 0, lambda: F(-3) / F(0), lambda: 1 / F(0), lambda: divmod(F(1), 0), lambda: F(1) % F(0), lambda: F(1) + 'a', lambda: 'a' + F(1), lambda: [] + F(1), lambda: () + F(1), lambda: F(1) // 1j, lambda: F(1) < 1j, lambda: F(1) < 'a', lambda: [] * F(2)]:\n    t(f)\nfor v in [F(7, 2), F(-7, 2), F(5, 2), F(1, 3), F(-9), F(0)]:\n    print(int(v), float(v), complex(v), math.trunc(v), math.floor(v), math.ceil(v), round(v), bool(v), abs(v), -v, +v)\nv = F(-123456, 1000)\nprint([str(round(v, n)) for n in (-3, -2, -1, 0, 1, 2, 3, 4)], repr(round(F(25, 100), 1)), repr(round(F(25), -1)))\nprint(hash(F(3)) == hash(3), hash(F(1, 2)) == hash(0.5), hash(F(-5, 4)) == hash(-1.25), hash(F(0.1)) == hash(0.1), hash(F(-1)))\nprint({F(1, 2): 'half', 3: 'three'}[0.5], {F(6, 2): 1}[3], len({F(1, 2), 0.5, F(2, 4)}))\nprint(sum([F(1, n) for n in range(1, 11)]), sum([F(1, 10)] * 10) == 1, max(F(1, 3), F(2, 5), 0.25), sorted([F(3, 4), 0.5, F(1, 3), 1]))\ne = s = F(1)\nfor n in range(1, 20):\n    s /= n\n    e += s\nprint(e, float(e), float(F(10 ** 40 + 1, 3 * 10 ** 39)))\n")
```
---
```output
add -13/12 -13/12 -1/3 -1/3 1.75 1.75 Fraction(1, 1)
sub -43/12 43/12 -13/3 13/3 0.75 -0.75 Fraction(0, 1)
mul -35/12 -35/12 -14/3 -14/3 0.625 0.625 Fraction(1, 4)
truediv -28/15 -15/28 -7/6 -6/7 2.5 0.4 Fraction(1, 1)
floordiv -2 -1 -2 -1 2.0 0.0 1
mod 1/6 -13/12 5/3 -1/3 0.25 0.5 Fraction(0, 1)
divmod (-2, Fraction(1, 6)) (-1, Fraction(-13, 12)) (-2, Fraction(5, 3)) (-1, Fraction(-1, 3)) (2.0, 0.25) (0.0, 0.5) (1, Fraction(0, 1))
lt [True, False, True, True, False, False, True] [True, False, True, False, False]
le [True, True, True, True, False, False, True] [True, True, True, True, False]
gt [False, False, False, False, True, False, False] [False, False, False, False, True]
ge [False, True, False, False, True, False, False] [False, True, False, True, True]
eq [False, True, False, False, False, False, False] [False, True, False, True, False]
ne [True, False, True, True, True, True, True] [True, False, True, False, True]
(1.25+1j) 1.25j True True True True True False False
4/9 -27/8 1 0.5 8 1/8 2.0 0.5 0.25 2.0
TypeError unsupported operand type(s) for ** or pow(): 'Fraction', 'int', 'int'
ZeroDivisionError Fraction(1, 0)
ZeroDivisionError division by zero
ZeroDivisionError Fraction(1, 0)
ZeroDivisionError Fraction(1, 0)
ZeroDivisionError Fraction(1, 0)
ZeroDivisionError division by zero
ZeroDivisionError division by zero
TypeError unsupported operand type(s) for +: 'Fraction' and 'str'
TypeError can only concatenate str (not "Fraction") to str
TypeError can only concatenate list (not "Fraction") to list
TypeError can only concatenate tuple (not "Fraction") to tuple
TypeError unsupported operand type(s) for //: 'Fraction' and 'complex'
TypeError '<' not supported between instances of 'Fraction' and 'complex'
TypeError '<' not supported between instances of 'Fraction' and 'str'
TypeError can't multiply sequence by non-int of type 'Fraction'
3 3.5 (3.5+0j) 3 3 4 4 True 7/2 -7/2 7/2
-3 -3.5 (-3.5+0j) -3 -4 -3 -4 True 7/2 7/2 -7/2
2 2.5 (2.5+0j) 2 2 3 2 True 5/2 -5/2 5/2
0 0.3333333333333333 (0.3333333333333333+0j) 0 0 1 0 True 1/3 -1/3 1/3
-9 -9.0 (-9+0j) -9 -9 -9 -9 True 9 9 -9
0 0.0 0j 0 0 0 0 False 0 0 0
['0', '-100', '-120', '-123', '-247/2', '-6173/50', '-15432/125', '-15432/125'] Fraction(1, 5) Fraction(20, 1)
True True True True -2
half 1 1
7381/2520 True 2/5 [Fraction(1, 3), 0.5, Fraction(3, 4), 1]
82666416490601/30411275102208 2.718281828459045 3.3333333333333335
```

