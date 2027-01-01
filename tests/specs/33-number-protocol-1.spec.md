# The numeric protocol

What a number type written in Python, such as `fractions.Fraction`, asks of int,
float and `math`. Each expected output is a python3.14 run of the same program.

### gcd and lcm, and a float's exact ratio

```python
(python-run "import math\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nprint(math.gcd(), math.gcd(-4), math.gcd(12, -18), math.gcd(12, 18, 27), math.gcd(0, 0), math.gcd(True, 5), math.gcd(10 ** 40, 6 ** 30))\nprint(math.lcm(), math.lcm(4, 6), math.lcm(-4, 10, 3), math.lcm(5, 0), math.lcm(10 ** 20, 15))\nt(lambda: math.gcd(1.0, 2))\nt(lambda: math.lcm(0, 'a'))\nfor x in [0.1, 0.5, -2.75, 0.0, -0.0, 3.0, 1e300, 5e-324, 2.5e-310, 1.7976931348623157e308, -1e22]:\n    n, d = x.as_integer_ratio()\n    print(n if n < 10 ** 30 else n % 10 ** 9, d if d < 10 ** 30 else d % 10 ** 9, n / d == x, x.is_integer(), hash(x))\nt(lambda: float('nan').as_integer_ratio())\nt(lambda: float('-inf').as_integer_ratio())\nprint(float('inf').is_integer(), float('nan').is_integer(), (1.5).real, (1.5).imag, (1.5).conjugate(), float.as_integer_ratio(0.75), hasattr(1.0, 'as_integer_ratio'), hasattr(1.0, 'numerator'))\nt(lambda: (1.0).numerator)\nclass G(float):\n    pass\nprint(G(2.5).as_integer_ratio(), G(2.5).is_integer(), G(2.0).is_integer(), hash(G(2.5)) == hash(2.5))\n")
```
---
```output
0 4 6 3 0 1 1073741824
1 12 60 0 300000000000000000000
TypeError 'float' object cannot be interpreted as an integer
TypeError 'str' object cannot be interpreted as an integer
3602879701896397 36028797018963968 True False 230584300921369408
1 2 True False 1152921504606846976
-11 4 True False -1729382256910270466
0 1 True True 0
0 1 True True 0
3 1 True True 3
400540160 1 True True 1224995262755759164
1 93494784 True False 16777216
12650140831707 273373696 True False 386353265232576880
124858368 1 True True 2234066890152476671
-10000000000000000000000 1 True True -1864712049423028464
ValueError cannot convert NaN to integer ratio
OverflowError cannot convert Infinity to integer ratio
False False 1.5 0.0 1.5 (3, 4) True False
AttributeError 'float' object has no attribute 'numerator'
(5, 2) False True True
```

