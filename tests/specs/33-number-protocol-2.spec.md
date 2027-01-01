# The numeric protocol

What a number type written in Python, such as `fractions.Fraction`, asks of int,
float and `math`. Each expected output is a python3.14 run of the same program.

### Number hashes

```python
(python-run "import sys\nprint([hash(v) for v in [0, 1, -1, -2, 2 ** 61 - 2, 2 ** 61 - 1, 2 ** 61, -2 ** 61, 10 ** 40, -10 ** 40, 1 - 2 ** 61, True, float('inf'), float('-inf'), 1j, 1.5 + 2j]])\nprint(hash(2.0 ** 70) == hash(2 ** 70), hash(-1.0) == hash(-1), sys.hash_info.modulus == 2 ** 61 - 1, sys.hash_info.inf, sys.hash_info.imag)\nclass H:\n    def __init__(self, h):\n        self.h = h\n    def __hash__(self):\n        return self.h\nprint([hash(H(v)) for v in [-1, 7, 2 ** 63 - 1, 2 ** 63, 2 ** 64]])\n")
```
---
```output
[0, 1, -2, -2, 2305843009213693950, 0, 1, -2, 1388497483929617590, -1388497483929617590, 0, 1, 314159, -314159, 1000003, 1152921504608846983]
True True True 314159 1000003
[-2, 7, 9223372036854775807, 4, 8]
```

