# The async types, aiter, anext and await

### the types and their refusals

```python
(python-run "import types\ndef run(co):\n    while True:\n        try: y = co.send(None)\n        except StopIteration as e: return e.value\n        except BaseException as e: return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\ndef attempt(f, *a):\n    try: print(f(*a))\n    except BaseException as e: print(type(e).__name__, e)\nclass Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        yield self.v\n        return self.v\nasync def agen(n):\n    for i in range(n):\n        await Wait(i)\n        yield i\nasync def comps(): pass\na = agen(1)\nprint(type(a), a.__name__, a.__aiter__() is a, a.ag_running)\nprint(type(a.asend(None)).__name__, type(a.athrow(ValueError)).__name__, type(a.aclose()).__name__, type(anext(a, 1)).__name__, type(anext(a)).__name__)\nprint(repr(a)[:28])\nc = comps(); print(type(c), c.__name__, repr(c)[:23]); c.close()\nprint(types.AsyncGeneratorType is type(a), types.CoroutineType is type(c))\nprint(hasattr(a, '__anext__'), hasattr(a, '__next__'), hasattr(c, '__next__'), hasattr(c, '__await__'))\nattempt(iter, a); attempt(next, a); attempt(list, a)\nc = comps(); attempt(iter, c); attempt(next, c); attempt(list, c)\nattempt(aiter, 5); attempt(anext, 5); attempt(aiter); attempt(anext); attempt(anext, a, 1, 2)\nattempt(lambda: a.nope); attempt(lambda: c.nope)\n")
```
---
```output
<class 'async_generator'> agen True False
async_generator_asend async_generator_athrow async_generator_athrow anext_awaitable async_generator_asend
<async_generator object agen
<class 'coroutine'> comps <coroutine object comps
True True
True False False True
TypeError 'async_generator' object is not iterable
TypeError 'async_generator' object is not an iterator
TypeError 'async_generator' object is not iterable
TypeError 'coroutine' object is not iterable
TypeError 'coroutine' object is not an iterator
TypeError 'coroutine' object is not iterable
TypeError 'int' object is not an async iterable
TypeError 'int' object is not an async iterator
TypeError aiter() takes exactly one argument (0 given)
TypeError anext expected at least 1 argument, got 0
TypeError anext expected at most 2 arguments, got 3
AttributeError 'async_generator' object has no attribute 'nope'
AttributeError 'coroutine' object has no attribute 'nope'
```

### the async protocols

```python
(python-run "import types\ndef run(co):\n    while True:\n        try: y = co.send(None)\n        except StopIteration as e: return e.value\n        except BaseException as e: return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\ndef attempt(f, *a):\n    try: print(f(*a))\n    except BaseException as e: print(type(e).__name__, e)\nclass Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        yield self.v\n        return self.v\nasync def agen(n):\n    for i in range(n):\n        await Wait(i)\n        yield i\nclass NoNext:\n    def __aiter__(self): return 5\nclass BadNext:\n    def __aiter__(self): return self\n    def __anext__(self): return 5\nclass Has:\n    def __aiter__(self): return agen(2)\nattempt(aiter, NoNext())\nprint(type(aiter(Has())).__name__)\nasync def over(x):\n    async for v in x: print(v)\nfor x in 5, NoNext(), BadNext(), Has(), [1]: print(run(over(x)))\nasync def aw(x): return await x\nclass Aw:\n    def __await__(self): return 5\nclass Aw2:\n    def __await__(self): return iter([1, 2])\nclass Aw3:\n    def __await__(self): return aw(1)\nfor x in 5, 'a', [1], Aw(), Aw2(), Aw3(), aw(7), agen(1): print(run(aw(x)))\nasync def dflt():\n    print(await anext(agen(1), 'd'))\n    print(await anext(agen(0), 'd'))\n    print(await anext(aiter(Has())))\nrun(dflt())\n@types.coroutine\ndef old(): \n    r = yield 'old'\n    return 'done'\nprint(run(aw(old())))\ndef eager():\n    print('called'); return [1]\ng = (x for x in eager())\nprint('made'); print(list(g))\ntry: g = (x async for x in 5); print('lazy')\nexcept TypeError as e: print(e)\ntry: g = (x for x in 5); print('lazy')\nexcept TypeError as e: print(e)\nasync def with_():\n    async with CM() as c: yield c\nclass CM:\n    async def __aenter__(self): print('enter'); return 'cm'\n    async def __aexit__(self, *a): print('exit', a[0]); await Wait('bye')\nasync def brk():\n    g = with_()\n    async for x in g: break\n    await g.aclose()\nprint(run(brk()))\n")
```
---
```output
TypeError aiter() returned not an async iterator of type 'int'
async_generator
raised TypeError: 'async for' requires an object with __aiter__ method, got int
raised TypeError: 'async for' received an object from __aiter__ that does not implement __anext__: int
raised TypeError: 'async for' received an invalid object from __anext__: int
  up 0
0
  up 1
1
None
raised TypeError: 'async for' requires an object with __aiter__ method, got list
raised TypeError: 'int' object can't be awaited
raised TypeError: 'str' object can't be awaited
raised TypeError: 'list' object can't be awaited
raised TypeError: __await__() returned non-iterator of type 'int'
  up 1
  up 2
None
raised TypeError: __await__() returned a coroutine
raised TypeError: 'int' object can't be awaited
raised TypeError: 'async_generator' object can't be awaited
  up 0
0
d
  up 0
0
  up old
done
called
made
[1]
'async for' requires an object with __aiter__ method, got int
'int' object is not iterable
enter
exit <class 'GeneratorExit'>
  up bye
None
```

### an ended generator, and what takes no coroutine

```python
(python-run "def run(co):\n    while True:\n        try: y = co.send(None)\n        except StopIteration as e: return e.value\n        except BaseException as e: return 'raised %s: %s' % (type(e).__name__, e)\nasync def a():\n    yield 1\nasync def t():\n    for how in 'done', 'aclose', 'fresh':\n        g = a()\n        if how == 'done':\n            async for x in g: pass\n        elif how == 'aclose': await g.aclose()\n        for f in (lambda: g.athrow(KeyError('k'))), (lambda: g.aclose()), (lambda: g.asend(None)),(lambda: g.athrow(KeyError('k'))):\n            try: print(how, await f())\n            except BaseException as e: print(how, type(e).__name__, e)\nprint(run(t()))\nc = t()\nfor f in (lambda: [x for x in c]), (lambda: 1 in c), (lambda: dict(c)), (lambda: [x for x in a()]), (lambda: 1 in a()),(lambda:len(c)):\n    try: f()\n    except TypeError as e: print(e)\nasync def t():\n    c = t2()\n    await c\n    await c\nasync def t2(): pass\nprint(run(t()))\nasync def t():\n    async with 5: pass\nprint(run(t()))\n")
```
---
```output
done None
done None
done StopAsyncIteration 
done None
aclose None
aclose None
aclose StopAsyncIteration 
aclose None
fresh KeyError 'k'
fresh None
fresh StopAsyncIteration 
fresh None
None
'coroutine' object is not iterable
argument of type 'coroutine' is not a container or iterable
'coroutine' object is not iterable
'async_generator' object is not iterable
argument of type 'async_generator' is not a container or iterable
object of type 'coroutine' has no len()
raised RuntimeError: cannot reuse already awaited coroutine
raised TypeError: 'int' object does not support the asynchronous context manager protocol (missed __aexit__ method)
```

