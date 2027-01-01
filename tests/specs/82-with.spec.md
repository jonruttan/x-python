# the with statement

### enter binds, exit follows

```python
(python-run "class C:\n    def __enter__(self):\n        print(\"enter\")\n        return self\n    def __exit__(self, a, b, c):\n        print(\"exit\", repr(a), repr(b))\nwith C() as x:\n    print(isinstance(x, C))")
```
---
```output
enter
True
exit None None
```

### what exit is told about an exception

Python hands __exit__ the exception's class, the instance, and its traceback,
which is why `c is None` answers False.

```python
(python-run "class C:\n    def __enter__(self):\n        return self\n    def __exit__(self, a, b, c):\n        print(\"exit\", repr(a), repr(b), c is None)\ntry:\n    with C():\n        raise ValueError(\"v\")\nexcept ValueError:\n    print(\"propagated\")")
```
---
```output
exit <class 'ValueError'> ValueError('v') False
propagated
```

### a truthy exit swallows the exception

```python
(python-run "class Swallow:\n    def __enter__(self):\n        return 5\n    def __exit__(self, a, b, c):\n        print(\"swallow\", repr(a))\n        return True\nwith Swallow() as v:\n    print(\"v =\", v)\n    raise KeyError(\"k\")\nprint(\"after\")")
```
---
```output
v = 5
swallow <class 'KeyError'>
after
```

### several managers nest

```python
(python-run "class M:\n    def __init__(self, n):\n        self.n = n\n    def __enter__(self):\n        print(\"enter\", self.n)\n        return self.n\n    def __exit__(self, a, b, c):\n        print(\"exit\", self.n)\nwith M(1) as a, M(2) as b:\n    print(\"body\", a, b)")
```
---
```output
enter 1
enter 2
body 1 2
exit 2
exit 1
```

### a raise inside enter, and inside exit

```python
(python-run "class BadEnter:\n    def __enter__(self):\n        raise RuntimeError(\"in enter\")\n    def __exit__(self, a, b, c):\n        print(\"exit should not run\")\ntry:\n    with BadEnter():\n        print(\"body should not run\")\nexcept RuntimeError as e:\n    print(\"enter raised:\", e)\nclass BadExit:\n    def __enter__(self):\n        return self\n    def __exit__(self, a, b, c):\n        raise RuntimeError(\"in exit\")\ntry:\n    with BadExit():\n        print(\"body ran\")\nexcept RuntimeError as e:\n    print(\"exit raised:\", e)")
```
---
```output
enter raised: in enter
body ran
exit raised: in exit
```

### an object without the protocol

```python
(python-run "try:\n    with 42:\n        print(\"no\")\nexcept TypeError:\n    print(\"TypeError\")")
```
---
```output
TypeError
```

### the exception from the runtime, not from source

```python
(python-run "class C:\n    def __enter__(self):\n        return self\n    def __exit__(self, a, b, c):\n        print(\"exit\", a.__name__)\n        return True\nwith C():\n    d = {}\n    d[\"missing\"]\nprint(\"after\")")
```
---
```output
exit KeyError
after
```

### what exit is told, and what it leaves alone

```python
(python-run "import sys, traceback\nclass C:\n    def __init__(self, exc=None): self.exc = exc\n    def __enter__(self): return self\n    def __exit__(self, typ, e, tb):\n        print('exit', typ, repr(e), tb is None, e is not None and tb is e.__traceback__, repr(sys.exception()))\n        try: {}['quiet']\n        except KeyError: pass\n        if self.exc: raise self.exc\ndef t(name, f):\n    try:\n        print(name, f())\n    except BaseException as e:\n        print(name, type(e).__name__, e, '|', repr(e.__context__))\ndef w(exc=None):\n    with C(exc): raise ValueError('v')\nt('with', w)\nt('with2', lambda: w(OSError('o')))\ndef ok():\n    with C(): return 'fine'\nt('ok', ok)\ndef zero():\n    with C(): 1 / 0\nt('zero', zero)\ndef report_lines():\n    for l in traceback.format_exc().split('\\n'):\n        if l.startswith('  File'): print('  ' + l.split(', ', 1)[1])\n        elif l and l[0] != ' ': print(l)\ndef deep():\n    raise ValueError('deep')\ndef body():\n    with C():\n        deep()\n    print('not here')\ntry: body()\nexcept ValueError: report_lines()\nclass E:\n    def __enter__(self): print('entered')\nclass X:\n    def __exit__(self, *a): pass\ndef use(o):\n    with o: pass\nt('int', lambda: use(3)); t('E', lambda: use(E())); t('X', lambda: use(X()))\ndef ause(o):\n    async def f():\n        async with o: pass\n    return f().send(None)\nt('aint', lambda: ause(3)); t('aE', lambda: ause(E()))\n")
```
---
```output
exit <class 'ValueError'> ValueError('v') False True ValueError('v')
with ValueError v | None
exit <class 'ValueError'> ValueError('v') False True ValueError('v')
with2 OSError o | ValueError('v')
exit None None True False None
ok fine
exit <class 'ZeroDivisionError'> ZeroDivisionError('division by zero') False True ZeroDivisionError('division by zero')
zero ZeroDivisionError division by zero | None
exit <class 'ValueError'> ValueError('deep') False True ValueError('deep')
Traceback (most recent call last):
  line 35, in <module>
  line 33, in body
  line 30, in deep
ValueError: deep
int TypeError 'int' object does not support the context manager protocol (missed __exit__ method) | None
E TypeError 'E' object does not support the context manager protocol (missed __exit__ method) | None
X TypeError 'X' object does not support the context manager protocol (missed __enter__ method) | None
aint TypeError 'int' object does not support the asynchronous context manager protocol (missed __aexit__ method) | None
aE TypeError 'E' object does not support the asynchronous context manager protocol (missed __aexit__ method) | None
```
