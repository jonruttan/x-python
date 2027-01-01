# The numeric protocol

What a number type written in Python, such as `fractions.Fraction`, asks of int,
float and `math`. Each expected output is a python3.14 run of the same program.

### Dividing big ints, and floor, ceil and trunc of an object

```python
(python-run "import math\ndef t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nclass I(int):\n    pass\nprint(10 ** 400 / 10 ** 399, -10 ** 400 / 10 ** 399, 10 ** 400 / -3 ** 800, (10 ** 30 + 1) / 10 ** 30, 2 ** 70 / 3 ** 50, 1 / 10 ** 320, 1 / 10 ** 400, 0 / 10 ** 400)\nprint((2 ** 53 + 1) / 1, (2 ** 53 + 3) / 1, (2 ** 54 + 2) / 2, 9007199254740993 / 9007199254740995, (2 ** 1024 - 2 ** 970 - 1) / 1, 123456789012345678 / 7, 10 ** 17 / 2.5, 7 / 2, True / 2)\nprint((2 ** 1075 - 1) / 2 ** 2149, 3 / 2 ** 1075, 1 / 2 ** 1075, 5 / 2 ** 1076)\nt(lambda: 10 ** 400 / 1)\nt(lambda: (2 ** 1024 - 2 ** 970) / 1)\nt(lambda: 10 ** 400 / 0)\nclass W:\n    def __floor__(self):\n        return 'floor'\n    def __ceil__(self):\n        return 'ceil'\n    def __trunc__(self):\n        return 'trunc'\nclass X:\n    def __float__(self):\n        return -2.5\nprint(math.floor(W()), math.ceil(W()), math.trunc(W()), math.floor(X()), math.ceil(X()), math.floor(I(3)), math.trunc(-2.5), math.floor(10 ** 30))\n")
```
---
```output
10.0 -10.0 -2.0090753457532982e+18 1.0 0.0016445116729093875 1e-320 0.0 0.0
9007199254740992.0 9007199254740996.0 9007199254740992.0 0.9999999999999998 1.7976931348623157e+308 1.7636684144620812e+16 4e+16 3.5 0.5
5e-324 1e-323 0.0 5e-324
OverflowError integer division result too large for a float
OverflowError integer division result too large for a float
ZeroDivisionError division by zero
floor ceil trunc -3 -2 3 -2 1000000000000000000000000000000
```

