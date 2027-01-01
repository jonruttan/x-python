# contextlib: ExitStack and the abstract classes

`stdlib/contextlib.py`. Each expected output is a python3.14 run of the same
program.

### exit stacks, and what is a context manager

```python
(python-run "from contextlib import *\ndef show(e):\n    out = []\n    while e is not None:\n        out.append(repr(e)); e = e.__context__\n    return ' <- '.join(out)\ndef t(name, f):\n    try:\n        print(name, repr(f()))\n    except BaseException as e:\n        print(name, type(e).__name__, e)\nclass M:\n    def __init__(self, n, ans=None, exc=None): self.n, self.ans, self.exc = n, ans, exc\n    def __enter__(self): print('enter', self.n); return self.n\n    def __exit__(self, *e):\n        print('exit', self.n, e[0], repr(e[1]))\n        if self.exc: raise self.exc\n        return self.ans\ndef run(ms, exc=None, outer=None):\n    try:\n        try:\n            if outer: raise outer\n        except BaseException:\n            return inner(ms, exc)\n        return inner(ms, exc)\n    except BaseException as e:\n        return show(e)\ndef inner(ms, exc):\n    with ExitStack() as s:\n        for m in ms: s.enter_context(m)\n        if exc: raise exc\n    return 'done'\ndef nested(ms, exc):\n    if not ms:\n        if exc: raise exc\n        return 'done'\n    with ms[0]: return nested(ms[1:], exc)\n    return 'done'\nV, K, I = ValueError, KeyError, IndexError\nt('a', lambda: run([M(1), M(2)]))\nt('b', lambda: run([M(1), M(2)], V('b')))\nt('c', lambda: run([M(1), M(2, True)], V('b')))\nt('d', lambda: run([M(1, exc=K(1)), M(2)], V('b')))\nt('e', lambda: run([M(1, exc=K(1)), M(2, True)], V('b')))\nt('f', lambda: run([M(1, exc=K(1)), M(2, exc=I(2))], V('b')))\nt('g', lambda: run([M(1, True), M(2, exc=I(2))], V('b')))\nt('h', lambda: run([M(1, exc=K(1)), M(2, exc=I(2))]))\nt('i', lambda: run([M(1, exc=K(1)), M(2, exc=I(2))], V('b'), OSError('o')))\nt('j', lambda: run([M(1, exc=K(1)), M(2, True), M(3, exc=I(3))], V('b')))\nt('k', lambda: run([M(1, True), M(2, exc=I(2))]))\nwith ExitStack() as s:\n    print(s.callback(print, 'cb', 1, sep='-') is print)\n    @s.push\n    def note(typ, exc, tb): print('note', typ, exc, tb)\n    print(note.__name__)\n    x = M('pushed')\n    print(s.push(x) is x)\n    t('no cm', lambda: s.enter_context(3))\n    class E:\n        def __enter__(self): pass\n    t('half', lambda: s.enter_context(E()))\ndef moved():\n    with ExitStack() as s:\n        s.callback(print, 'late')\n        keep = s.pop_all()\n        print('leaving')\n    print(type(keep).__name__)\n    keep.close()\n    keep.close()\nmoved()\ndef cb():\n    with ExitStack() as s:\n        s.callback(lambda: True)\n        raise V('not suppressed')\nt('callback', cb)\nA = AbstractContextManager\nclass Dk:\n    def __enter__(self): pass\n    def __exit__(self, *a): pass\nclass Un(Dk):\n    __exit__ = None\nclass Sub(A):\n    def __exit__(self, *a): print('sub out')\nclass Bare(A): pass\nprint(issubclass(Dk, A), isinstance(Dk(), A), issubclass(Un, A), issubclass(E, A), isinstance(3, A), issubclass(Dk, Sub), isinstance(Sub(), A), isinstance(Sub(), Sub), isinstance(closing(3), A), issubclass(suppress, A), issubclass(Dk, AbstractAsyncContextManager), issubclass(nullcontext, AbstractAsyncContextManager))\nwith Sub() as z: print(type(z).__name__)\nt('abstract', A)\nt('abstract2', Bare)\nt('abstract3', AbstractAsyncContextManager)\nt('isabs', lambda: issubclass(3, A))\nwith ExitStack() as s: s.callback(lambda *a, **k: print(a, k), 1, self=2, callback=3)\n")
```
---
```output
enter 1
enter 2
exit 2 None None
exit 1 None None
a 'done'
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 <class 'ValueError'> ValueError('b')
b "ValueError('b')"
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 None None
c 'done'
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 <class 'ValueError'> ValueError('b')
d "KeyError(1) <- ValueError('b')"
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 None None
e 'KeyError(1)'
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 <class 'IndexError'> IndexError(2)
f "KeyError(1) <- IndexError(2) <- ValueError('b')"
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 <class 'IndexError'> IndexError(2)
g 'done'
enter 1
enter 2
exit 2 None None
exit 1 <class 'IndexError'> IndexError(2)
h 'KeyError(1)'
enter 1
enter 2
exit 2 <class 'ValueError'> ValueError('b')
exit 1 <class 'IndexError'> IndexError(2)
i "KeyError(1) <- IndexError(2) <- ValueError('b') <- OSError('o')"
enter 1
enter 2
enter 3
exit 3 <class 'ValueError'> ValueError('b')
exit 2 <class 'IndexError'> IndexError(3)
exit 1 None None
j 'KeyError(1)'
enter 1
enter 2
exit 2 None None
exit 1 <class 'IndexError'> IndexError(2)
k 'done'
True
note
True
no cm TypeError 'builtins.int' object does not support the context manager protocol
half TypeError '__main__.E' object does not support the context manager protocol
exit pushed None None
note None None None
cb-1
leaving
ExitStack
late
callback ValueError not suppressed
True True False False False False True True True True False True
Sub
sub out
abstract TypeError Can't instantiate abstract class AbstractContextManager without an implementation for abstract method '__exit__'
abstract2 TypeError Can't instantiate abstract class Bare without an implementation for abstract method '__exit__'
abstract3 TypeError Can't instantiate abstract class AbstractAsyncContextManager without an implementation for abstract method '__aexit__'
isabs TypeError issubclass() arg 1 must be a class
(1,) {'self': 2, 'callback': 3}
```
