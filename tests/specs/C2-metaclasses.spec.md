# metaclasses

A class statement's metaclass makes the class, and a class whose metaclass
defines a dunder answers that operation through it. Each expected output is
a python3.14 run of the same program.

### metaclass= names a class's metaclass, and a subclass inherits it

```python
(python-run "class Meta(type):\n    pass\nclass A(metaclass=Meta):\n    x = 1\nclass B(A):\n    pass\nprint(type(A).__name__, type(B).__name__, isinstance(A, Meta), isinstance(B, type))\nprint(A.x, B.x, isinstance(B(), A), type(B()).__name__)\nclass Plain:\n    pass\nprint(type(Plain) is type, isinstance(Plain, Meta))\nC = Meta('C', (A,), {'y': 2})\nprint(type(C).__name__, C.x, C.y, C.__name__, [b.__name__ for b in C.__bases__])\nD = type('D', (), {'z': 3})\nprint(type(D).__name__, D.z)\nclass Sub(Meta):\n    pass\nclass E(A, metaclass=Sub):\n    pass\nprint(type(E).__name__)\nclass F(E, metaclass=Meta):\n    pass\nprint(type(F).__name__)\n")
```
---
```output
Meta Meta True True
1 1 True B
True False
Meta 1 2 C ['A']
type 3
Sub
Sub
```

### a metaclass's __new__ and __init__ make the class, keywords and all

```python
(python-run "class Meta(type):\n    def __new__(mcls, name, bases, ns, **kw):\n        print('new', mcls.__name__, name, [b.__name__ for b in bases],\n              sorted(k for k in ns if not k.startswith('__')), kw)\n        ns['made_by'] = mcls.__name__\n        cls = super().__new__(mcls, name, bases, ns)\n        cls.options = kw\n        return cls\n    def __init__(cls, name, bases, ns, **kw):\n        print('init', name, kw)\n        super().__init__(name, bases, ns)\nclass A(metaclass=Meta, color='red'):\n    x = 1\n    def f(self):\n        return 'f'\nprint(A.made_by, A.options, A.x, A().f())\nclass B(A):\n    pass\nprint(B.options, B.made_by)\ndef show(f):\n    try:\n        f()\n    except Exception as e:\n        print(type(e).__name__, e)\nshow(lambda: type.__new__(type, 'a'))\nshow(lambda: type.__new__(type))\nshow(lambda: type.__new__(type, 1, (), {}))\nshow(lambda: type.__new__(type, 'a', [], {}))\n")
```
---
```output
new Meta A [] ['f', 'x'] {'color': 'red'}
init A {'color': 'red'}
Meta {'color': 'red'} 1 f
new Meta B ['A'] [] {}
init B {}
{} Meta
TypeError type.__new__() takes exactly 3 arguments (1 given)
TypeError type.__new__() takes exactly 3 arguments (0 given)
TypeError type.__new__() argument 1 must be str, not int
TypeError type.__new__() argument 2 must be tuple, not list
```

### len, iteration, subscript, in, reversed, truth, repr and call ask the metaclass

```python
(python-run "class Registry(type):\n    def __iter__(cls):\n        return iter(cls._items)\n    def __len__(cls):\n        return len(cls._items)\n    def __getitem__(cls, i):\n        return cls._items[i]\n    def __contains__(cls, v):\n        return v in cls._items\n    def __reversed__(cls):\n        return reversed(cls._items)\n    def __repr__(cls):\n        return '<registry %s>' % cls.__name__\n    def __call__(cls, *args, **kw):\n        print('calling', cls.__name__, args, kw)\n        return super().__call__(*args, **kw)\nclass Colors(metaclass=Registry):\n    _items = ['red', 'green', 'blue']\n    def __init__(self, a, b=0):\n        self.total = a + b\nprint(list(Colors), len(Colors), Colors[1], 'red' in Colors, 'pink' in Colors)\nprint(list(reversed(Colors)), repr(Colors), str(Colors), bool(Colors))\nprint([c for c in Colors], sorted(Colors), dict.fromkeys(Colors, 0))\nfor c in Colors:\n    print(c, end=' ')\nprint()\nprint(Colors(1).total, Colors(1, b=2).total)\nclass Empty(metaclass=Registry):\n    _items = []\nprint(bool(Empty), len(Empty), Empty)\nclass Iterless(type):\n    def __bool__(cls):\n        return False\nclass G(metaclass=Iterless):\n    pass\nprint(bool(G), 'yes' if G else 'no')\n")
```
---
```output
['red', 'green', 'blue'] 3 green True False
['blue', 'green', 'red'] <registry Colors> <registry Colors> True
['red', 'green', 'blue'] ['blue', 'green', 'red'] {'red': 0, 'green': 0, 'blue': 0}
red green blue 
calling Colors (1,) {}
calling Colors (1,) {'b': 2}
1 3
False 0 <registry Empty>
False no
```

### a metaclass's methods, properties and setattr hooks reach its classes

```python
(python-run "class Meta(type):\n    @property\n    def label(cls):\n        return 'label of ' + cls.__name__\n    def describe(cls, extra=''):\n        return cls.__name__ + extra\n    @classmethod\n    def kind(mcls):\n        return mcls.__name__\n    @staticmethod\n    def helper(x):\n        return x * 2\n    def __setattr__(cls, name, value):\n        if name.startswith('locked'):\n            raise AttributeError('cannot set %s' % name)\n        print('set', name)\n        type.__setattr__(cls, name, value)\n    def __delattr__(cls, name):\n        print('del', name)\n        type.__delattr__(cls, name)\nclass A(metaclass=Meta):\n    own = 'own'\nprint(A.label, A.describe(), A.describe('!'), A.kind(), A.helper(21), A.own)\nA.extra = 5\nprint(A.extra)\ntry:\n    A.locked = 1\nexcept AttributeError as e:\n    print('AttributeError', e)\ndel A.extra\nprint(hasattr(A, 'extra'), hasattr(A, 'locked'))\nclass B(A):\n    pass\nprint(B.label, B.describe())\ntry:\n    A().label\nexcept AttributeError as e:\n    print('AttributeError')\n")
```
---
```output
label of A A A! Meta 42 own
set extra
5
AttributeError cannot set locked
del extra
False False
label of B B
AttributeError
```

### __prepare__ supplies the namespace, and __init_subclass__ sees each subclass

```python
(python-run "class Recorder(dict):\n    def __init__(self):\n        super().__init__()\n        self.order = []\n    def __setitem__(self, k, v):\n        if not k.startswith('__'):\n            self.order.append(k)\n        super().__setitem__(k, v)\nclass Meta(type):\n    @classmethod\n    def __prepare__(mcls, name, bases, **kw):\n        print('prepare', name, kw)\n        return Recorder()\n    def __new__(mcls, name, bases, ns, **kw):\n        cls = super().__new__(mcls, name, bases, dict(ns))\n        cls.order = ns.order\n        return cls\nclass A(metaclass=Meta, tag=1):\n    b = 2\n    a = 1\n    def m(self):\n        pass\n    c = 3\nprint(A.order, A.a, A.b, A.c)\nclass Plugin:\n    found = []\n    def __init_subclass__(cls, name=None, **kw):\n        super().__init_subclass__(**kw)\n        cls.plugin_name = name or cls.__name__.lower()\n        Plugin.found.append(cls.plugin_name)\nclass Alpha(Plugin):\n    pass\nclass Beta(Plugin, name='b'):\n    pass\nclass Gamma(Beta):\n    pass\nprint(Plugin.found, Beta.plugin_name, Gamma.plugin_name)\nprint(hasattr(Plugin, 'plugin_name'))\nclass Base:\n    @classmethod\n    def __init_subclass__(cls, **kw):\n        print('subclass', cls.__name__, kw)\nclass Child(Base, x=1):\n    pass\nT = type('T', (Base,), {})\nprint(T.__name__)\n")
```
---
```output
prepare A {'tag': 1}
['b', 'a', 'm', 'c'] 1 2 3
['alpha', 'b', 'gamma'] b gamma
False
subclass Child {'x': 1}
subclass T {}
T
```

### what a class header refuses

```python
(python-run "def show(src):\n    try:\n        exec(src, {})\n    except Exception as e:\n        print(type(e).__name__, e)\nshow('class A: pass\\nclass B(A, x=1): pass')\nshow('class M1(type): pass\\nclass M2(type): pass\\nclass A(metaclass=M1): pass\\nclass B(metaclass=M2): pass\\nclass C(A, B): pass')\nshow('def f(name, bases, ns, **kw):\\n    return (name, [b.__name__ for b in bases], sorted(k for k in ns if not k.startswith(\"__\")), kw)\\nclass C(int, metaclass=f, q=2):\\n    x = 1\\nprint(C)')\nshow('kw = {\"metaclass\": type}\\nclass K(**kw):\\n    pass\\nprint(type(K).__name__)')\nshow('class M(type):\\n    pass\\nclass A(metaclass=M):\\n    pass\\nprint(A.__class__ is M if hasattr(A, \"__class__\") else \"?\", M.__name__)')\n")
```
---
```output
TypeError B.__init_subclass__() takes no keyword arguments
TypeError metaclass conflict: the metaclass of a derived class must be a (non-strict) subclass of the metaclasses of all its bases
('C', ['int'], ['x'], {'q': 2})
type
True M
```

### a metaclass answers isinstance and issubclass

```python
(python-run "class M(type):\n    def __instancecheck__(cls, o): return hasattr(o, 'quack') or super().__instancecheck__(o)\n    def __subclasscheck__(cls, c): return 'quack' in dir(c) or type.__subclasscheck__(cls, c)\nclass Duck(metaclass=M): pass\nclass Mallard(Duck): pass\nclass Robot:\n    quack = 1\nprint(isinstance(Robot(), Duck), isinstance(3, Duck), isinstance(Duck(), Duck), isinstance(Mallard(), Duck), isinstance(3, (Duck, int)), isinstance(Duck(), Mallard))\nprint(issubclass(Robot, Duck), issubclass(int, Duck), issubclass(Mallard, Duck), issubclass(int, (Duck, int)), issubclass(Duck, Duck))\n")
```
---
```output
True False True True True False
True False True True True
```
