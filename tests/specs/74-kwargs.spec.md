# **kwargs: a function that takes the rest

### a function collects its keyword arguments

```python
(python-run "def f(a, **kw):\n    return a, kw\nprint(f(1))\nprint(f(1, x=2, y=3))\nprint(f(a=9, z=1))")
```
---
```output
(1, {})
(1, {'x': 2, 'y': 3})
(9, {'z': 1})
```

### kwargs alone

```python
(python-run "def g(**kw):\n    return kw\nprint(g())\nprint(g(one=1, two=2))")
```
---
```output
{}
{'one': 1, 'two': 2}
```

### kwargs beside a default and a star

```python
(python-run "def h(a, b=2, *rest, **kw):\n    return a, b, rest, kw\nprint(h(1))\nprint(h(1, 5))\nprint(h(1, 5, 6, 7))\nprint(h(1, 5, 6, k=9))")
```
---
```output
(1, 2, (), {})
(1, 5, (), {})
(1, 5, (6, 7), {})
(1, 5, (6,), {'k': 9})
```

### a method takes them too

```python
(python-run "class C:\n    def __init__(self, a, **kw):\n        self.a = a\n        self.kw = kw\nc = C(1, colour=\"red\")\nprint(c.a, c.kw)")
```
---
```output
1 {'colour': 'red'}
```

### a method that takes its self in *args

```python
(python-run "class C:\n    def __init__(*args, **kw):\n        self, *args = args\n        self.made = args, kw\n    def m(*args, **kw):\n        return len(args), args[1:], kw\n    def n(*args, k=0):\n        return len(args), k\n    def __call__(*args, **kw):\n        return args[1:], kw\nclass D(C):\n    def m(*args, **kw):\n        return super(D, args[0]).m(*args[1:], **kw)\nc = C(1, a=2)\nprint(c.made, c.m(1, x=2), c.m(x=2, self=3), c.n(5, k=6), c(7, y=8))\nf = c.m\nprint(f(1, x=2), C.m(c, 1, x=2), D(0).m(4, z=5))\n")
```
---
```output
([1], {'a': 2}) (2, (1,), {'x': 2}) (1, (), {'x': 2, 'self': 3}) (2, 6) ((7,), {'y': 8})
(2, (1,), {'x': 2}) (2, (1,), {'x': 2}) (2, (4,), {'z': 5})
```
