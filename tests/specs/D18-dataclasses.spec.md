# dataclasses: classes that are mostly their fields

`stdlib/dataclasses.py`. Each expected output is a python3.14 run of the same
program.

### a dataclass's fields, defaults and generated methods

```python
(python-run "from dataclasses import dataclass, field, fields, InitVar\n@dataclass\nclass Point:\n    x: int\n    y: int = 0\np = Point(1, 2)\nprint(p, Point(3), Point(y=5, x=4), p == Point(1, 2), p != Point(2, 1), p == (1, 2))\nprint([f.name for f in fields(Point)], [f.type.__name__ for f in fields(p)], Point.__match_args__)\nprint(Point.__doc__, Point.y, 'x' in Point.__dict__)\n@dataclass\nclass Bag:\n    name: str\n    items: list = field(default_factory=list)\n    secret: str = field(default='s', repr=False)\n    tally: int = field(default=0, compare=False)\n    made: int = field(default=7, init=False)\nb1 = Bag('a'); b2 = Bag('a')\nb1.items.append(1)\nprint(b1, b2.items, b1.secret, b1.made, Bag('a', [1], 's', 9) == b1, Bag.__doc__)\nprint(Bag('z', [2], tally=3))\n@dataclass\nclass Box:\n    w: int\n    h: int\n    scale: InitVar[int] = 1\n    area: int = field(init=False)\n    def __post_init__(self, scale):\n        self.area = self.w * self.h * scale\nprint(Box(2, 3), Box(2, 3, 10).area, [f.name for f in fields(Box)], Box.__match_args__)\n@dataclass\nclass Own:\n    a: int\n    def __repr__(self):\n        return 'Own!'\n    def total(self):\n        return self.a * 2\nprint(Own(4), Own(4).total(), Own(1) == Own(1))\n@dataclass\nclass Empty:\n    pass\nprint(Empty(), Empty() == Empty(), fields(Empty), Empty.__doc__)\n")
```
---
```output
Point(x=1, y=2) Point(x=3, y=0) Point(x=4, y=5) True True False
['x', 'y'] ['int', 'int'] ('x', 'y')
Point(x: int, y: int = 0) 0 False
Bag(name='a', items=[1], tally=0, made=7) [] s 7 True Bag(name: str, items: list = <factory>, secret: str = 's', tally: int = 0)
Bag(name='z', items=[2], tally=3, made=7)
Box(w=2, h=3, area=6) 60 ['w', 'h', 'area'] ('w', 'h', 'scale')
Own! 8 True
Empty() True () Empty()
```

### ordering, frozen instances and what hashes

```python
(python-run "from dataclasses import dataclass, field, FrozenInstanceError\ndef show(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\n@dataclass(order=True)\nclass Ver:\n    major: int\n    minor: int = 0\n    note: str = field(default='', compare=False)\nprint(sorted([Ver(1, 2), Ver(1), Ver(0, 9, 'x')]), Ver(1) < Ver(1, 1), Ver(2) >= Ver(1, 9), Ver(1, 0, 'a') <= Ver(1, 0, 'b'))\nshow(lambda: Ver(1) < 3)\n@dataclass(frozen=True)\nclass Pt:\n    x: int\n    y: int\np = Pt(1, 2)\ndef assign():\n    p.x = 5\nshow(assign)\ndef remove():\n    del p.y\nshow(remove)\nshow(lambda: hash(p) == hash(Pt(1, 2)))\nshow(lambda: {p: 'here'}[Pt(1, 2)])\nprint(issubclass(FrozenInstanceError, AttributeError))\n@dataclass\nclass Plain:\n    x: int\nshow(lambda: hash(Plain(1)))\n@dataclass(unsafe_hash=True)\nclass Loose:\n    x: int\n    y: int = field(default=0, hash=False)\nshow(lambda: hash(Loose(1, 2)) == hash(Loose(1, 9)))\n@dataclass(eq=False)\nclass Ident:\n    x: int\na = Ident(1)\nprint(a == Ident(1), a == a, hash(a) == hash(a), {a: 1}[a])\n@dataclass(frozen=True, order=True)\nclass Card:\n    rank: int\n    suit: str\nprint(max(Card(3, 'h'), Card(3, 's'), Card(2, 'z')), len({Card(1, 'a'), Card(1, 'a')}))\n@dataclass\nclass Keep:\n    x: int\n    def __hash__(self):\n        return 42\nprint(hash(Keep(1)))\n")
```
---
```output
[Ver(major=0, minor=9, note='x'), Ver(major=1, minor=0, note=''), Ver(major=1, minor=2, note='')] True True True
TypeError '<' not supported between instances of 'Ver' and 'int'
FrozenInstanceError cannot assign to field 'x'
FrozenInstanceError cannot delete field 'y'
True
'here'
True
TypeError unhashable type: 'Plain'
True
False True True 1
Card(rank=3, suit='s') 1
42
```

### inheritance, keyword-only fields, and what a dataclass refuses

```python
(python-run "from dataclasses import dataclass, field, fields, KW_ONLY\ndef show(f):\n    try:\n        r = f()\n        print('ok', r)\n    except Exception as e:\n        print(type(e).__name__, e)\n@dataclass\nclass Animal:\n    name: str\n    legs: int = 4\n@dataclass\nclass Bird(Animal):\n    legs: int = 2\n    wings: int = 2\nprint(Bird('tit'), [f.name for f in fields(Bird)], Bird.__match_args__, isinstance(Bird('x'), Animal))\n@dataclass(kw_only=True)\nclass Opts:\n    a: int\n    b: int = 2\nprint(Opts(a=1), Opts.__doc__, Opts.__match_args__)\nshow(lambda: Opts(1))\n@dataclass\nclass Mixed:\n    a: int\n    _: KW_ONLY\n    b: int\n    c: int = 3\n    d: int = field(default=4, kw_only=False)\nprint(Mixed(1, 9, b=2), Mixed.__doc__, Mixed.__match_args__)\nshow(lambda: Mixed(1))\nshow(lambda: Mixed())\ndef late():\n    @dataclass\n    class D:\n        x: int = 1\n        y: int\nshow(late)\ndef mutable():\n    @dataclass\n    class D:\n        x: list = []\nshow(mutable)\ndef unannotated():\n    @dataclass\n    class D:\n        x = field(default=1)\nshow(unannotated)\ndef both():\n    field(default=1, default_factory=list)\nshow(both)\ndef order_no_eq():\n    @dataclass(order=True, eq=False)\n    class D:\n        x: int\nshow(order_no_eq)\ndef order_own():\n    @dataclass(order=True)\n    class D:\n        x: int\n        def __lt__(self, o):\n            return True\nshow(order_own)\ndef frozen_mix():\n    @dataclass\n    class A:\n        x: int\n    @dataclass(frozen=True)\n    class B(A):\n        y: int\nshow(frozen_mix)\ndef thaw():\n    @dataclass(frozen=True)\n    class A:\n        x: int\n    @dataclass\n    class B(A):\n        y: int\nshow(thaw)\ndef two_kw():\n    @dataclass\n    class D:\n        a: int\n        _: KW_ONLY\n        b: int\n        c: KW_ONLY\nshow(two_kw)\ndef unsafe_own():\n    @dataclass(unsafe_hash=True)\n    class D:\n        x: int\n        def __hash__(self):\n            return 1\nshow(unsafe_own)\n")
```
---
```output
Bird(name='tit', legs=2, wings=2) ['name', 'legs', 'wings'] ('name', 'legs', 'wings') True
Opts(a=1, b=2) Opts(*, a: int, b: int = 2) ()
TypeError Opts.__init__() takes 1 positional argument but 2 were given
Mixed(a=1, b=2, c=3, d=9) Mixed(a: int, d: int = 4, *, b: int, c: int = 3) ('a', 'd')
TypeError Mixed.__init__() missing 1 required keyword-only argument: 'b'
TypeError Mixed.__init__() missing 1 required positional argument: 'a'
TypeError non-default argument 'y' follows default argument 'x'
ValueError mutable default <class 'list'> for field x is not allowed: use default_factory
TypeError 'x' is a field but has no type annotation
ValueError cannot specify both default and default_factory
ValueError eq must be true if order is true
TypeError Cannot overwrite attribute __lt__ in class D Consider using functools.total_ordering
TypeError cannot inherit frozen dataclass from a non-frozen one
TypeError cannot inherit non-frozen dataclass from a frozen one
TypeError 'c' is KW_ONLY, but KW_ONLY has already been specified
TypeError Cannot overwrite attribute __hash__ in class D
```

### asdict, astuple, replace and make_dataclass

```python
(python-run "from dataclasses import dataclass, field, fields, asdict, astuple, replace, is_dataclass, make_dataclass, InitVar\ndef show(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\n@dataclass\nclass Leaf:\n    v: int\n@dataclass\nclass Tree:\n    name: str\n    leaves: list = field(default_factory=list)\n    meta: dict = field(default_factory=dict)\n    pair: tuple = (0, 0)\nt = Tree('t', [Leaf(1), Leaf(2)], {'k': Leaf(3)}, (Leaf(4), 5))\nd = asdict(t)\nprint(d, type(d['leaves'][0]).__name__)\nprint(astuple(t))\nd['leaves'].append(9)\nprint(len(t.leaves), asdict(Leaf(1), dict_factory=lambda kv: sorted(kv)), astuple(Leaf(2), tuple_factory=list))\nshow(lambda: asdict(Leaf))\nshow(lambda: astuple(3))\nprint(is_dataclass(t), is_dataclass(Tree), is_dataclass(3), is_dataclass(int))\nt2 = replace(t, name='u')\nprint(t2.name, t2.leaves is t.leaves, t2 == t, replace(Leaf(1)) == Leaf(1))\n@dataclass\nclass Cfg:\n    a: int\n    b: int = field(default=0, init=False)\n    c: InitVar[int] = None\n    def __post_init__(self, c):\n        if c is not None:\n            self.b = c\nshow(lambda: replace(Cfg(1), b=2))\nshow(lambda: replace(Cfg(1, 5), a=2))\nshow(lambda: replace(3))\nshow(lambda: fields(3))\nP = make_dataclass('P', ['x', ('y', int), ('z', int, field(default=5))])\nprint(P(1, 2), [f.name for f in fields(P)], P(1, 2, 3) == P(1, 2, 3), is_dataclass(P), P.__name__)\nshow(lambda: make_dataclass('Q', [('a', int)], bases=(Leaf,), frozen=True))\nQ = make_dataclass('Q', [('a', int)], bases=(Leaf,))\nshow(lambda: Q(1, 2))\nF = make_dataclass('F', [('a', int)], frozen=True, order=True, namespace={'twice': lambda self: self.a * 2})\nprint(F(3).twice(), F(1) < F(2), hash(F(1)) == hash(F(1)))\nshow(lambda: make_dataclass('B', ['x', 'x']))\nshow(lambda: make_dataclass('B', ['class']))\nshow(lambda: make_dataclass('B', ['1x']))\n")
```
---
```output
{'name': 't', 'leaves': [{'v': 1}, {'v': 2}], 'meta': {'k': {'v': 3}}, 'pair': ({'v': 4}, 5)} dict
('t', [(1,), (2,)], {'k': (3,)}, ((4,), 5))
2 [('v', 1)] [2]
TypeError asdict() should be called on dataclass instances
TypeError astuple() should be called on dataclass instances
True True False False
u True False True
TypeError field b is declared with init=False, it cannot be specified with replace()
Cfg(a=2, b=0)
TypeError replace() should be called on dataclass instances
TypeError must be called with a dataclass type or instance
P(x=1, y=2, z=5) ['x', 'y', 'z'] True True P
TypeError cannot inherit frozen dataclass from a non-frozen one
Q(v=1, a=2)
6 True True
TypeError Field name duplicated: 'x'
TypeError Field names must not be keywords: 'class'
TypeError Field names must be valid identifiers: '1x'
```

### what the generated __init__ says when a call is wrong

```python
(python-run "from dataclasses import dataclass, field, KW_ONLY\ndef show(f):\n    try:\n        print(repr(f()))\n    except Exception as e:\n        print(type(e).__name__, e)\n@dataclass\nclass A:\n    x: int\n    y: str = 'b'\n    z: list = field(default_factory=list)\nshow(lambda: A())\nshow(lambda: A(1, 2, 3, 4))\nshow(lambda: A(1, x=2))\nshow(lambda: A(1, q=2))\n@dataclass\nclass Two:\n    a: int\n    b: int\n    c: int\nshow(lambda: Two())\nshow(lambda: Two(1))\nshow(lambda: Two(1, 2, 3, 4))\n@dataclass\nclass K:\n    a: int\n    _: KW_ONLY\n    b: int\n    c: int\nshow(lambda: K(1))\nshow(lambda: K(1, c=3))\nshow(lambda: K())\n@dataclass\nclass None_:\n    pass\nshow(lambda: None_(1))\n@dataclass\nclass Node:\n    val: int\n    kids: list = field(default_factory=list)\nn = Node(1)\nn.kids.append(n)\nprint(n)\n")
```
---
```output
TypeError A.__init__() missing 1 required positional argument: 'x'
TypeError A.__init__() takes from 2 to 4 positional arguments but 5 were given
TypeError A.__init__() got multiple values for argument 'x'
TypeError A.__init__() got an unexpected keyword argument 'q'
TypeError Two.__init__() missing 3 required positional arguments: 'a', 'b', and 'c'
TypeError Two.__init__() missing 2 required positional arguments: 'b' and 'c'
TypeError Two.__init__() takes 4 positional arguments but 5 were given
TypeError K.__init__() missing 2 required keyword-only arguments: 'b' and 'c'
TypeError K.__init__() missing 1 required keyword-only argument: 'b'
TypeError K.__init__() missing 1 required positional argument: 'a'
TypeError None_.__init__() takes 1 positional argument but 2 were given
Node(val=1, kids=[...])
```
