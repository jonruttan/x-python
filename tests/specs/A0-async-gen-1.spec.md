# Async generators

### the items go to async for, and the awaits to the driver

```python
(python-run "class Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        got = yield self.v\n        return got\n\ndef run(co):\n    send = None\n    while True:\n        try:\n            y = co.send(send)\n        except StopIteration as e:\n            return e.value\n        except BaseException as e:\n            return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\n        send = 'down-%s' % y\n\nasync def count(n):\n    for i in range(n):\n        got = await Wait(i)\n        print('  got', got)\n        sent = yield i * 10\n        if sent is not None:\n            print('  sent', sent)\n\nasync def loop():\n    async for x in count(3):\n        print('item', x)\n    else:\n        print('else')\n    return 'end'\nprint(run(loop()))\n\nasync def sends():\n    a = count(3)\n    print(await a.asend(None))\n    print(await a.asend('hello'))\n    print(await a.__anext__())\n    try:\n        await a.__anext__()\n    except StopAsyncIteration as e:\n        print('stop', e.args)\n    try:\n        await anext(a)\n    except StopAsyncIteration:\n        print('stop again')\n    print(await anext(a, 'dflt'))\nprint(run(sends()))\n\nasync def guarded():\n    try:\n        yield 1\n        yield 2\n    except ValueError as e:\n        print('caught', e)\n        yield 'after'\n    finally:\n        await Wait('fin')\n        print('finally')\n\nasync def throws():\n    a = guarded()\n    print(await anext(a))\n    print(await a.athrow(ValueError('v')))\n    print(await a.aclose())\n    print(await a.aclose())\n    try:\n        await anext(a)\n    except StopAsyncIteration:\n        print('closed')\n    b = guarded()\n    print(await anext(b))\n    try:\n        await b.athrow(KeyError, KeyError('k'))\n    except KeyError as e:\n        print('key', e)\n    try:\n        await b.athrow(KeyError('z'))\n    except BaseException as e:\n        print('finished athrow', type(e).__name__, e)\n    c = guarded()\n    print(await c.aclose())\n    try:\n        await c.asend(None)\n    except StopAsyncIteration:\n        print('never started')\n    d = guarded()\n    try:\n        await d.athrow(KeyError('fresh'))\n    except KeyError as e:\n        print('fresh', e)\n    try:\n        await guarded().asend(5)\n    except TypeError as e:\n        print(e)\nprint(run(throws()))\n\n")
```
---
```output
  up 0
  got down-0
item 0
  up 1
  got down-1
item 10
  up 2
  got down-2
item 20
else
end
  up 0
  got down-0
0
  sent hello
  up 1
  got down-1
10
  up 2
  got down-2
20
stop ()
stop again
dflt
None
1
caught v
after
  up fin
finally
None
None
closed
1
  up fin
finally
key 'k'
None
never started
fresh 'fresh'
can't send non-None value to a just-started async generator
None
```

### closing, reuse, and a stop raised in the body

```python
(python-run "class Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        got = yield self.v\n        return got\n\ndef run(co):\n    send = None\n    while True:\n        try:\n            y = co.send(send)\n        except StopIteration as e:\n            return e.value\n        except BaseException as e:\n            return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\n        send = 'down-%s' % y\n\nasync def count(n):\n    for i in range(n):\n        got = await Wait(i)\n        print('  got', got)\n        sent = yield i * 10\n        if sent is not None:\n            print('  sent', sent)\n\nasync def stubborn():\n    try:\n        yield 1\n    except GeneratorExit:\n        yield 2\nasync def t():\n    a = stubborn()\n    await anext(a)\n    try:\n        await a.aclose()\n    except RuntimeError as e:\n        print(e)\nprint(run(t()))\n\nasync def bad(exc):\n    yield 1\n    raise exc\nasync def t():\n    for exc in (StopIteration('s'), StopAsyncIteration('a'), OSError('o')):\n        try:\n            async for x in bad(exc):\n                print(x)\n        except Exception as e:\n            print(type(e).__name__, e, repr(e.__cause__))\nprint(run(t()))\nasync def t():\n    raise StopIteration(4)\nprint(run(t()))\n\nasync def t():\n    a = count(2)\n    c1, c2 = anext(a), anext(a)\n    print(c1.send(None))\n    for c, v in (c2, None), (a.athrow(ValueError('x')), None), (a.aclose(), None):\n        try:\n            c.send(v)\n        except RuntimeError as e:\n            print(e)\n    try:\n        c1.send('w')\n    except StopIteration as e:\n        print('value', e.value)\n    try:\n        c1.send(None)\n    except RuntimeError as e:\n        print(e)\n    c = a.aclose()\n    try: c.send(None)\n    except StopIteration as e: print('closed', e.value)\n    try: c.send(None)\n    except RuntimeError as e: print(e)\n    c = a.asend(None)\n    c.close()\n    try: c.send(None)\n    except RuntimeError as e: print(e)\nprint(run(t()))\nasync def co(): return 1\nc = co()\nprint(run(c))\ntry: c.send(None)\nexcept RuntimeError as e: print(e)\nc = co()\ntry: c.send(3)\nexcept TypeError as e: print(e)\nc.close()\ntry: c.throw(ValueError('q'))\nexcept Exception as e: print(type(e).__name__, e)\n")
```
---
```output
async generator ignored GeneratorExit
None
1
RuntimeError async generator raised StopIteration StopIteration('s')
1
RuntimeError async generator raised StopAsyncIteration StopAsyncIteration('a')
1
OSError o None
None
raised RuntimeError: coroutine raised StopIteration
0
anext(): asynchronous generator is already running
athrow(): asynchronous generator is already running
aclose(): asynchronous generator is already running
  got w
value 0
cannot reuse already awaited __anext__()/asend()
closed None
cannot reuse already awaited aclose()/athrow()
cannot reuse already awaited __anext__()/asend()
None
1
cannot reuse already awaited coroutine
can't send non-None value to a just-started coroutine
RuntimeError cannot reuse already awaited coroutine
```

