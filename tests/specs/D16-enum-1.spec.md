# enum: sets of named constants

`stdlib/enum.py`. Each expected output is a python3.14 run of the same
program.

SPLIT TWO WAYS to keep each batch well under the runner's 300 s cap:
as one file it ran 214-290 s per CI shard and once died at the cap
(exit 124).  Every case imports enum, and each case used to parse
enum.py again; a file now parses it once a process (#286), so each
of these files pays that parse once.  The cases share no state.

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
