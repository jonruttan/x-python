# class annotations

A class body's annotated names are kept in its `__annotations__`.  Each
expected output is a python3.14 run of the same program.

### a class body keeps the names it annotates, in order

```python
(python-run "class A:\n    x: int = 1\n    y: str\n    z = 3\n    w: 'list[int]' = []\nprint(A.__annotations__, A.x, A.z, A.w, hasattr(A, 'y'))\nprint(list(A.__annotations__))\nclass B:\n    a: int = 1\n    def m(self):\n        local: int = 5\n        self.attr: str = 'v'\n        return local\n    class Inner:\n        q: float = 1.5\nprint(B.__annotations__, B().m(), B.Inner.__annotations__, B.Inner.q)\no = B()\no.m()\nprint(o.attr)\nclass C: c: int = 9\nprint(C.__annotations__, C.c)\nclass D:\n    def f(self) -> int:\n        return 1\n    def g(self, a: int = 2):\n        return a\nprint(D().f(), D().g())\n")
```
---
```output
{'x': <class 'int'>, 'y': <class 'str'>, 'w': 'list[int]'} 1 3 [] False
['x', 'y', 'w']
{'a': <class 'int'>} 5 {'q': <class 'float'>} 1.5
v
{'c': <class 'int'>} 9
1 2
```

### annotations outside a class body bind as before

```python
(python-run "m: int = 5\nn: str\nprint(m)\ndef f():\n    k: int\n    try:\n        return k\n    except UnboundLocalError as e:\n        return 'unbound'\nprint(f())\nclass G:\n    one: int = 1\n    one: str = 'two'\nprint(G.__annotations__, G.one)\n")
```
---
```output
5
unbound
{'one': <class 'str'>} two
```
