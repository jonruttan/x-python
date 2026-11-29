# int subclasses and class-level __get__

An instance of a class over int carries its int, and int's own methods give
it int's arithmetic, comparisons and conversions.  A descriptor the program
wrote is asked for its value when it is read from a class, as it is from an
instance.  Each expected output is a python3.14 run of the same program.

### an int subclass is made, converted and tested like an int

```python
(python-run "class C(int): pass\nc = C(3)\nprint(type(c).__name__, c, repr(c), isinstance(c, int), isinstance(c, C))\nprint(C(), C('12'), C('ff', 16), C(4.9), C(True))\nd = int.__new__(C, 5)\nprint(type(d).__name__, d)\nclass Tagged(int):\n    def __new__(cls, value, tag):\n        self = int.__new__(cls, value)\n        self.tag = tag\n        return self\nt = Tagged(7, 'seven')\nprint(t, t.tag, type(t).__name__)\nprint(int(c), type(int(c)).__name__, float(c), type(float(c)).__name__)\nprint(bool(C(0)), bool(C(2)), hash(C(9)) == hash(9))\n")
```
---
```output
C 3 3 True True
0 12 255 4 1
C 5
7 seven Tagged
3 int 3.0 float
False True True
```

### arithmetic on an int subclass answers a plain int, and refuses by the subclass's name

```python
(python-run "class C(int): pass\nc = C(6)\nprint(c + 1, 1 + c, c - C(1), 10 - c, c * 2, 2 * c, c / 4, 3 / c)\nprint(c // 4, 20 // c, c % 4, 20 % c, c ** 2, 2 ** c, divmod(c, 4), divmod(20, c))\nprint(c | 1, 1 | c, c & 3, c ^ 2, c << 1, 1 << c, c >> 1, -c, +c, ~c, abs(C(-2)))\nprint(c + 1.5, 1.5 * c, c + True, type(c + 0).__name__, type(-c).__name__, type(c * 1.0).__name__)\nfor f in (lambda: c + 'a', lambda: 'a' * C(2), lambda: c & 1.5, lambda: c << 1.0):\n    try:\n        print(f())\n    except TypeError as e:\n        print('TypeError', e)\nn = C(5)\nn += 1\nprint(n, type(n).__name__)\n")
```
---
```output
7 7 5 4 12 12 1.5 0.5
1 3 2 2 36 64 (1, 2) (3, 2)
7 7 2 4 12 64 3 -6 6 -7 2
7.5 9.0 7 int int float
TypeError unsupported operand type(s) for +: 'C' and 'str'
aa
TypeError unsupported operand type(s) for &: 'C' and 'float'
TypeError unsupported operand type(s) for <<: 'C' and 'float'
6 int
```

### an int subclass compares, hashes, formats and indexes as its int

```python
(python-run "class C(int): pass\nc = C(6)\nprint(c == 6, 6 == c, c != 6, c < 7, c > C(2), c <= 6, c >= 7, c == 6.0, c == 'a')\nprint({c: 'x'}[6], {6: 'y'}[c], sorted([C(3), 1, C(2), 2.5]), max(C(1), C(4)), sum([C(1), C(2)]))\nprint('%d %s %r %x %05d' % (c, c, c, c, c), '{} {:03d} {:x}'.format(c, c, c), f'{c:>4}|', str(c), format(c, 'b'))\nprint(list(range(C(3))), [10, 20, 30][C(1)], 'abc'[C(2)], hex(c), bin(c), oct(c), round(c), c.bit_length())\nprint(c.real, c.numerator, c.denominator, c.to_bytes(2, 'big'), (5).__add__(1), int.__add__(4, 2))\nprint((7).real, (7).imag, (7).denominator, True.numerator, (7).conjugate(), (6).as_integer_ratio(), (6).is_integer())\n")
```
---
```output
True True False True True True False True False
x y [1, 2, 2.5, 3] 4 3
6 6 6 6 00006 6 006 6    6| 6 110
[0, 1, 2] 20 c 0x6 0b110 0o6 6 3
6 6 1 b'\x00\x06' 6 6
7 0 1 1 7 (6, 1) True
```

### a subclass's own methods come first, and its hash follows its __eq__

```python
(python-run "class C(int):\n    def __add__(self, other):\n        return 'C.add'\n    def __str__(self):\n        return 'S'\n    def __repr__(self):\n        return 'R'\n    def __eq__(self, other):\n        return 'C.eq'\n    __hash__ = int.__hash__\nc = C(2)\nprint(c + 1, 1 + c, c * 3, str(c), repr(c), [c], '%s' % c, f'{c}', c == 1, hash(c) == hash(2))\nclass Flip(int):\n    def __radd__(self, other):\n        return ('radd', other)\nprint(1 + Flip(2), Flip(2) + 1, 1.5 + Flip(2))\nclass OnlyEq(int):\n    def __eq__(self, other):\n        return True\ntry:\n    hash(OnlyEq(1))\nexcept TypeError as e:\n    print('TypeError', e)\nclass Up(int):\n    def __add__(self, other):\n        return Up(int(self) + int(other))\nprint(type(Up(1) + 2).__name__, Up(1) + 2, type(Up(1) - 2).__name__)\n")
```
---
```output
C.add 3 6 S R [R] S S C.eq True
('radd', 1) 3 3.5
TypeError unhashable type: 'OnlyEq'
Up 3 int
```

### a descriptor read from a class is asked with __get__(None, cls)

```python
(python-run "class Desc:\n    def __get__(self, obj, owner=None):\n        return ('get', obj is None, owner.__name__)\nclass Plain:\n    pass\nclass A:\n    d = Desc()\n    p = Plain()\n    @property\n    def prop(self):\n        return 'prop'\nprint(A.d)\nprint(A().d)\nclass B(A):\n    pass\nprint(B.d, getattr(B, 'd'))\nprint(type(A.__dict__['d']).__name__, type(vars(A)['d']).__name__, type(A.p).__name__)\nprint(type(A.prop).__name__, A().prop)\nclass Meta(type):\n    m = Desc()\nclass E(metaclass=Meta):\n    pass\nprint(E.m)\nclass SelfIfClass:\n    def __get__(self, obj, owner=None):\n        return self if obj is None else 'on ' + type(obj).__name__\nclass F:\n    s = SelfIfClass()\nprint(type(F.s).__name__, F().s)\nclass Data:\n    def __get__(self, obj, owner=None):\n        return 'data' if obj is not None else 'class'\n    def __set__(self, obj, value):\n        print('set', value)\nclass G:\n    x = Data()\ng = G()\ng.x = 4\nprint(g.x, G.x)\n")
```
---
```output
('get', True, 'A')
('get', False, 'A')
('get', True, 'B') ('get', True, 'B')
Desc Desc Plain
property prop
('get', False, 'Meta')
SelfIfClass on F
set 4
data class
```
