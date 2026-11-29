# enum: sets of named constants

`stdlib/enum.py`. Each expected output is a python3.14 run of the same
program.

### an Enum's members, reached by name, value and iteration

```python
(python-run "from enum import Enum, auto, unique\nclass Color(Enum):\n    RED = 1\n    GREEN = 2\n    BLUE = 3\n    CRIMSON = 1\nprint(Color.RED, repr(Color.RED), Color.RED.name, Color.RED.value)\nprint(Color(2), Color['BLUE'], Color.CRIMSON is Color.RED, type(Color.RED).__name__)\nprint(list(Color), len(Color), list(reversed(Color)))\nprint(list(Color.__members__), Color.RED in Color, 1 in Color, 'RED' in Color)\nprint(repr(Color), isinstance(Color.GREEN, Color), type(Color).__name__, bool(Color))\nprint(Color.RED == Color.RED, Color.RED == 1, Color.RED != Color.GREEN, hash(Color.RED) == hash('RED'))\nprint({Color.RED: 'r'}[Color.CRIMSON], sorted(Color, key=lambda c: c.value))\nprint(format(Color.RED), f'{Color.GREEN}', '%s' % Color.BLUE, f'{Color.RED:>12}|')\nclass Step(Enum):\n    ONE = auto()\n    TWO = auto()\n    TEN = 10\n    ELEVEN = auto()\nprint(list(Step), [s.value for s in Step])\nclass Planet(Enum):\n    EARTH = (5.97, 6.37)\n    MARS = (0.642, 3.39)\n    def __init__(self, mass, radius):\n        self.mass = mass\n        self.radius = radius\n    def surface(self):\n        return round(self.mass / self.radius ** 2, 3)\nprint(Planet.EARTH.value, Planet.EARTH.mass, Planet((0.642, 3.39)), Planet.MARS.surface())\n")
```
---
```output
Color.RED <Color.RED: 1> RED 1
Color.GREEN Color.BLUE True Color
[<Color.RED: 1>, <Color.GREEN: 2>, <Color.BLUE: 3>] 3 [<Color.BLUE: 3>, <Color.GREEN: 2>, <Color.RED: 1>]
['RED', 'GREEN', 'BLUE', 'CRIMSON'] True True False
<enum 'Color'> True EnumType True
True False True True
r [<Color.RED: 1>, <Color.GREEN: 2>, <Color.BLUE: 3>]
Color.RED Color.GREEN Color.BLUE    Color.RED|
[<Step.ONE: 1>, <Step.TWO: 2>, <Step.TEN: 10>, <Step.ELEVEN: 11>] [1, 2, 10, 11]
(5.97, 6.37) 5.97 Planet.MARS 0.056
```

### what an enum refuses, and what _missing_ and unique decide

```python
(python-run "from enum import Enum, unique\ndef show(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\nclass Color(Enum):\n    RED = 1\n    GREEN = 2\n    CRIMSON = 1\nshow(lambda: Color(5))\nshow(lambda: Color['PURPLE'])\nshow(lambda: Color.RED < Color.GREEN)\ndef extend():\n    class More(Color):\n        BLUE = 3\nshow(extend)\ndef reassign():\n    Color.RED = 5\nshow(reassign)\ndef remove():\n    del Color.RED\nshow(remove)\nshow(lambda: unique(Color))\ndef reserved():\n    class D(Enum):\n        _foo_ = 1\nshow(reserved)\ndef badname():\n    class D(Enum):\n        mro = 1\nshow(badname)\ndef badorder():\n    class D(Enum):\n        _order_ = 'Y X'\n        X = 1\n        Y = 2\nshow(badorder)\nclass Missing(Enum):\n    A = 1\n    @classmethod\n    def _missing_(cls, value):\n        if isinstance(value, str):\n            return cls.A\n        if value == 0:\n            return 'zero'\n        return None\nshow(lambda: Missing('anything'))\nshow(lambda: Missing(0))\nshow(lambda: Missing(9))\n@unique\nclass Fine(Enum):\n    A = 1\n    B = 2\nprint(list(Fine))\n")
```
---
```output
ValueError 5 is not a valid Color
KeyError 'PURPLE'
TypeError '<' not supported between instances of 'Color' and 'Color'
TypeError <enum 'More'> cannot extend <enum 'Color'>
AttributeError cannot reassign member 'RED'
AttributeError 'Color' cannot delete member 'RED'.
ValueError duplicate values found in <enum 'Color'>: CRIMSON -> RED
ValueError _sunder_ names, such as '_foo_', are reserved for future Enum use
ValueError invalid enum member name(s) 'mro'
TypeError member order does not match _order_:
  ['X', 'Y']
  ['Y', 'X']
<Missing.A: 1>
TypeError error in Missing._missing_: returned 'zero' instead of None or a valid member
ValueError 9 is not a valid Missing
[<Fine.A: 1>, <Fine.B: 2>]
```

### IntEnum, StrEnum and a mixed-in data type

```python
(python-run "from enum import IntEnum, StrEnum, Enum, auto\nclass Num(IntEnum):\n    ONE = 1\n    TWO = auto()\n    THREE = 3\nprint(Num.TWO, repr(Num.TWO), str(Num.TWO), format(Num.TWO, '03d'), f'{Num.ONE}')\nprint(Num.ONE + 1, Num.TWO * 3, Num.ONE == 1, Num.ONE < Num.THREE, Num.THREE > 2, hash(Num.ONE) == hash(1))\nprint(Num(2), sorted([Num.THREE, Num.ONE]), [1, 2, 3, 4][Num.TWO], isinstance(Num.ONE, int), int(Num.THREE))\nprint(list(Num), Num['THREE'], 2 in Num, type(Num.ONE + 0).__name__, max(Num))\nclass Shade(StrEnum):\n    LIGHT = auto()\n    DARK = 'dark-ish'\nprint(Shade.LIGHT, repr(Shade.LIGHT), format(Shade.DARK), Shade.LIGHT + '!', Shade.LIGHT.upper())\nprint(Shade.LIGHT == 'light', Shade('dark-ish'), isinstance(Shade.DARK, str), len(Shade.DARK), list(Shade))\ndef badstr():\n    class S(StrEnum):\n        A = 1\ntry:\n    badstr()\nexcept TypeError as e:\n    print('TypeError', e)\nclass Mixed(int, Enum):\n    A = 1\n    B = 2\nprint(Mixed.A, repr(Mixed.B), Mixed.A + Mixed.B, format(Mixed.A))\n")
```
---
```output
2 <Num.TWO: 2> 2 002 1
2 6 True True True True
2 [<Num.ONE: 1>, <Num.THREE: 3>] 3 True 3
[<Num.ONE: 1>, <Num.TWO: 2>, <Num.THREE: 3>] 3 True int 3
light <Shade.LIGHT: 'light'> dark-ish light! LIGHT
True dark-ish True 8 [<Shade.LIGHT: 'light'>, <Shade.DARK: 'dark-ish'>]
TypeError 1 is not a string
Mixed.A <Mixed.B: 2> 3 Mixed.A
```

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
