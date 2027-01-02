# contextlib: asynccontextmanager

### an async generator function as a context manager

```python
(python-run "from contextlib import asynccontextmanager, AsyncExitStack, aclosing\ndef run(co):\n    while True:\n        try: y = co.send(None)\n        except StopIteration as e: return e.value\n        except BaseException as e: return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\nclass Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        yield self.v\n@asynccontextmanager\nasync def cm(name, swallow=False):\n    print('in', name)\n    await Wait(name)\n    try:\n        yield name.upper()\n    except ValueError as e:\n        print('saw', e)\n        if not swallow: raise\n    finally:\n        print('out', name)\nasync def t():\n    async with cm('a') as a: print(a)\n    async with cm('b', swallow=True): raise ValueError('b')\n    try:\n        async with cm('c'): raise ValueError('c')\n    except ValueError as e: print('left', e)\n    try:\n        async with cm('d'): raise StopAsyncIteration('d')\n    except StopAsyncIteration as e: print('left', repr(e))\n    async with AsyncExitStack() as s:\n        print(await s.enter_async_context(cm('e')), await s.enter_async_context(cm('f')))\n    return 'ok'\nprint(run(t()))\n@asynccontextmanager\nasync def none():\n    if False: yield\n@asynccontextmanager\nasync def two():\n    yield 1\n    yield 2\nasync def t(m):\n    async with m(): print('body')\nprint(run(t(none))); print(run(t(two)))\nasync def t():\n    async with m(): raise KeyError('k')\nm = two\nprint(run(t()))\n@cm('deco')\nasync def f(x): print('f', x); return x\nprint(run(f(3)))\nasync def src():\n    try:\n        for i in range(5): yield i\n    finally: print('src closed')\nasync def t():\n    async with aclosing(src()) as s:\n        async for x in s:\n            print(x)\n            if x == 1: break\n    print('after')\nprint(run(t()))\n")
```
---
```output
in a
  up a
A
out a
in b
  up b
saw b
out b
in c
  up c
saw c
out c
left c
in d
  up d
out d
left StopAsyncIteration('d')
in e
  up e
in f
  up f
E F
out f
out e
ok
raised RuntimeError: generator didn't yield
body
raised RuntimeError: generator didn't stop
raised KeyError: 'k'
in deco
  up deco
f 3
out deco
3
0
1
src closed
after
None
```

