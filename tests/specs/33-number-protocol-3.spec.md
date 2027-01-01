# The numeric protocol

What a number type written in Python, such as `fractions.Fraction`, asks of int,
float and `math`. Each expected output is a python3.14 run of the same program.

### pow() with a modulus: inverses and operands that are objects

```python
(python-run "def t(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nprint(pow(38, -1, 97), pow(38, -2, 97), pow(-3, -1, 7), pow(3, -1, -7), pow(3, -1, 2 ** 61 - 1), pow(5, -3, 1), pow(3, 4, 5), pow(3, 4, None))\nt(lambda: pow(2, -1, 4))\nt(lambda: pow(0, -1, 5))\nt(lambda: pow(2, -1, 0))\nclass P:\n    def __pow__(self, o, m=None):\n        return ('pow', o, m)\n    def __rpow__(self, o, m=None):\n        return ('rpow', o, m)\nclass N:\n    def __pow__(self, o, m=None):\n        return NotImplemented\nclass I(int):\n    pass\nprint(pow(P(), 2, 5), pow(2, P(), 5), pow(N(), P(), 5)[0], P() ** 3, pow(I(3), 4, 5), pow(3, I(4), I(5)))\nt(lambda: pow(N(), 2, 5))\nt(lambda: pow([], 2))\n")
```
---
```output
23 44 2 -2 1537228672809129301 0 1 81
ValueError base is not invertible for the given modulus
ValueError base is not invertible for the given modulus
ValueError pow() 3rd argument cannot be 0
('pow', 2, 5) ('rpow', 2, 5) rpow ('pow', 3, None) 1 1
TypeError unsupported operand type(s) for ** or pow(): 'N', 'int', 'int'
TypeError unsupported operand type(s) for ** or pow(): 'list' and 'int'
```

