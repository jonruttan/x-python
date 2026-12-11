# enum: sets of named constants

`stdlib/enum.py`. Each expected output is a python3.14 run of the same
program.

SPLIT TWO WAYS to keep each batch well under the runner's 300 s cap:
as one file it ran 214-290 s per CI shard and once died at the cap
(exit 124).  Every case imports enum, and each case used to parse
enum.py again; a file now parses it once a process (#286), so each
of these files pays that parse once.  The cases share no state.

### a Flag's members combine, and its boundary judges stray bits

```python
(python-run "from enum import Flag, auto, CONFORM, EJECT\ndef show(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nclass Perm(Flag):\n    R = 4\n    W = 2\n    X = 1\nprint(Perm.R | Perm.W, repr(Perm.R | Perm.W), (Perm.R | Perm.W).name, list(Perm.R | Perm.X))\nprint(len(Perm.R | Perm.X), Perm.R in (Perm.R | Perm.W), Perm.X in Perm.R, bool(Perm(0)), str(Perm(0)))\nprint(repr(Perm(0)), Perm(0).name, repr(~Perm.R), repr(Perm(7)), repr(Perm), list(Perm), 1 in Perm)\nshow(lambda: Perm(8))\nshow(lambda: Perm.R | 1)\nshow(lambda: 2 in Perm.R)\nclass F(Flag):\n    A = auto()\n    B = auto()\n    C = auto()\n    AB = 3\nprint(list(F), repr(F.AB), repr(F(3)), repr(F(7)), list(F.__members__), repr(F.A & F.B), repr(F.A ^ F(3)))\nclass G(Flag, boundary=CONFORM):\n    A = 1\n    B = 2\nclass H(Flag, boundary=EJECT):\n    A = 1\n    B = 2\nprint(repr(G(7)), repr(H(7)), repr(~G.A))\n")
```
---
```output
Perm.R|W <Perm.R|W: 6> R|W [<Perm.R: 4>, <Perm.X: 1>]
2 True False False Perm(0)
<Perm: 0> None <Perm.W|X: 3> <Perm.R|W|X: 7> <flag 'Perm'> [<Perm.R: 4>, <Perm.W: 2>, <Perm.X: 1>] True
ValueError <flag 'Perm'> invalid value 8
    given 0b0 1000
  allowed 0b0 0111
TypeError unsupported operand type(s) for |: 'Perm' and 'int'
TypeError unsupported operand type(s) for 'in': 'int' and 'Perm'
[<F.A: 1>, <F.B: 2>, <F.C: 4>] <F.AB: 3> <F.AB: 3> <F.A|B|C: 7> ['A', 'B', 'C', 'AB'] <F: 0> <F.B: 2>
<G.A|B: 3> 7 <G.B: 2>
```

### an IntFlag is an int, and keeps the bits it has no member for

```python
(python-run "from enum import IntFlag, auto\nclass Perm(IntFlag):\n    R = 4\n    W = 2\n    X = 1\nprint(Perm.R | Perm.W, repr(Perm.R | Perm.W), repr(Perm(8)), repr(Perm.R | 8), repr(~Perm.R))\nprint(Perm.R + 1, str(Perm.R | Perm.W), format(Perm.R), repr(Perm(9)), list(Perm(9)), repr(Perm.R | 1))\nclass I(IntFlag):\n    A = auto()\n    B = auto()\nprint(repr(I(7)), repr(I.A | I.B), repr(I.A & 3), repr(I.A ^ 1), repr(3 | I.A), I.A + I.B, -I.A)\nprint(repr(~I(7)), repr(I(0)), bool(I(0)), I.A == 1, list(I(7)), repr(I), I(7).name, I(3).name)\nprint(isinstance(I.A, int), I.B << 1, I.A in I(3), hash(I.B) == hash(2))\n")
```
---
```output
6 <Perm.R|W: 6> <Perm: 8> <Perm.R|8: 12> <Perm.W|X: 3>
5 6 4 <Perm.X|8: 9> [<Perm.X: 1>] <Perm.R|X: 5>
<I.A|B|4: 7> <I.A|B: 3> <I.A: 1> <I: 0> <I.A|B: 3> 3 -1
<I: 8> <I: 0> False True [<I.A: 1>, <I.B: 2>] <flag 'I'> A|B|4 A|B
True 4 True True
```

### the functional form, methods and properties, and copying

```python
(python-run "from enum import Enum, IntEnum, Flag, StrEnum, nonmember, member\nAnimal = Enum('Animal', 'ANT BEE CAT')\nprint(repr(Animal), list(Animal), Animal.BEE.value)\nPairs = Enum('Pairs', [('X', 5), ('Y', 6)])\nprint(list(Pairs), list(Enum('Mapped', {'P': 'p', 'Q': 'q'})))\nprint(list(IntEnum('Count', 'ONE, TWO')), list(Enum('Start', 'A B', start=10)))\nBits = Flag('Bits', 'X Y Z')\nprint(list(Bits), repr(Bits.X | Bits.Z))\nprint(list(StrEnum('Names', 'AB CD')))\nclass Shape(Enum):\n    SQUARE = 4\n    TRIANGLE = 3\n    @property\n    def sides(self):\n        return self.value\n    def describe(self):\n        return '%s has %d sides' % (self.name.lower(), self.sides)\n    @classmethod\n    def biggest(cls):\n        return max(cls, key=lambda s: s.value)\n    COLORS = nonmember(['red'])\nprint(Shape.SQUARE.describe(), Shape.biggest(), Shape.SQUARE.sides, list(Shape)[:2], Shape.COLORS)\nclass Holder(Enum):\n    SIZE = member(len)\n    PLAIN = 2\nprint(list(Holder.__members__), Holder.SIZE.value is len)\nclass Base(Enum):\n    def hello(self):\n        return 'hello ' + self.name\nclass Child(Base):\n    A = 1\nprint(Child.A.hello(), list(Child))\nimport copy\nprint(copy.copy(Shape.SQUARE) is Shape.SQUARE, copy.deepcopy(Shape.TRIANGLE) is Shape.TRIANGLE)\n")
```
---
```output
<enum 'Animal'> [<Animal.ANT: 1>, <Animal.BEE: 2>, <Animal.CAT: 3>] 2
[<Pairs.X: 5>, <Pairs.Y: 6>] [<Mapped.P: 'p'>, <Mapped.Q: 'q'>]
[<Count.ONE: 1>, <Count.TWO: 2>] [<Start.A: 10>, <Start.B: 11>]
[<Bits.X: 1>, <Bits.Y: 2>, <Bits.Z: 4>] <Bits.X|Z: 5>
[<Names.AB: 'ab'>, <Names.CD: 'cd'>]
square has 4 sides Shape.SQUARE 4 [<Shape.SQUARE: 4>, <Shape.TRIANGLE: 3>] ['red']
['SIZE', 'PLAIN'] True
hello A [<Child.A: 1>]
True True
```
