# Async comprehensions and generator expressions

### async for and await inside a comprehension

```python
(python-run "import types\ndef run(co):\n    while True:\n        try: y = co.send(None)\n        except StopIteration as e: return e.value\n        except BaseException as e: return 'raised %s: %s' % (type(e).__name__, e)\n        print('  up', y)\ndef attempt(f, *a):\n    try: print(f(*a))\n    except BaseException as e: print(type(e).__name__, e)\nclass Wait:\n    def __init__(self, v): self.v = v\n    def __await__(self):\n        yield self.v\n        return self.v\nasync def agen(n):\n    for i in range(n):\n        await Wait(i)\n        yield i\nasync def comps():\n    print([x async for x in agen(3)])\n    print({x % 2 async for x in agen(3)})\n    print({x: -x async for x in agen(3) if x})\n    print([await Wait(x) for x in range(2)])\n    print([x + y async for x in agen(2) for y in (10, 20)])\n    print([x + y for y in (10, 20) async for x in agen(2)])\n    print([(a, b) async for a, b in pairs()])\n    print([x for x in [1, 2, 3] if await Wait(x) > 1])\n    print([[y async for y in agen(x)] for x in range(3)])\n    g = (x * 2 async for x in agen(3))\n    print(type(g).__name__, g.__name__)\n    async for v in g: print(v)\n    g = (await Wait(x) for x in (1, 2))\n    print(type(g).__name__)\n    print([v async for v in g])\n    g = (x for x in await Wait((7, 8)))\n    print(type(g).__name__, list(g))\n    print(sum([x async for x in agen(4)]), max([x async for x in agen(4)], default=3))\n    return 'ok'\nasync def pairs():\n    yield 1, 2\n    yield 3, 4\nprint(run(comps()))\ndef plain():\n    return (x async for x in agen(2))\nprint(type(plain()).__name__)\nasync def t(): return [x async for x in plain()]\nprint(run(t()))\n\n")
```
---
```output
  up 0
  up 1
  up 2
[0, 1, 2]
  up 0
  up 1
  up 2
{0, 1}
  up 0
  up 1
  up 2
{1: -1, 2: -2}
  up 0
  up 1
[0, 1]
  up 0
  up 1
[10, 20, 11, 21]
  up 0
  up 1
  up 0
  up 1
[10, 11, 20, 21]
[(1, 2), (3, 4)]
  up 1
  up 2
  up 3
[2, 3]
  up 0
  up 0
  up 1
[[], [0], [0, 1]]
async_generator <genexpr>
  up 0
0
  up 1
2
  up 2
4
async_generator
  up 1
  up 2
[1, 2]
  up (7, 8)
generator [7, 8]
  up 0
  up 1
  up 2
  up 3
  up 0
  up 1
  up 2
  up 3
6 3
ok
async_generator
  up 0
  up 1
[0, 1]
```

### what the grammar refuses

```python
(python-run "print('syntax')\ndef syn(src):\n    try: compile(src, 'f', 'exec'); print('fine')\n    except SyntaxError as e: print(str(e).split(' (')[0])\nsyn('async def f():\\n    yield from x\\n')\nsyn('async def f():\\n    yield 1\\n    return 2\\n')\nsyn('async def f():\\n    return 2\\n    yield 1\\n')\nsyn('async def f():\\n    yield 1\\n    return\\n')\nsyn('async def f():\\n    yield 1\\n    def g():\\n        return 2\\n')\nsyn('def f():\\n    return [x async for x in y]\\n')\nsyn('[x async for x in y]\\n')\nsyn('(x async for x in y)\\n')\nsyn('def f():\\n    return (await x for x in y)\\n')\nsyn('def f():\\n    return (await x async for x in y)\\n')\nsyn('def f():\\n    return ([z async for z in x] async for x in y)\\n')\nsyn('def f():\\n    return ([z async for z in x] for x in y)\\n')\nsyn('async def f():\\n    return lambda: await x\\n')\nsyn('def f():\\n    async for x in y: pass\\n')\nsyn('def f():\\n    async with y: pass\\n')\nsyn('def f():\\n    return {x: 1 async for x in y}\\n')\nsyn('def f():\\n    return {x async for x in y}\\n')\n")
```
---
```output
syntax
'yield from' inside async function
'return' with value in async generator
'return' with value in async generator
fine
fine
asynchronous comprehension outside of an asynchronous function
asynchronous comprehension outside of an asynchronous function
fine
fine
fine
fine
fine
'await' outside async function
'async for' outside async function
'async with' outside async function
asynchronous comprehension outside of an asynchronous function
asynchronous comprehension outside of an asynchronous function
```

