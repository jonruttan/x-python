# contextlib: async with

`stdlib/contextlib.py`. Each expected output is a python3.14 run of the same
program.

### aclosing, nullcontext and AsyncExitStack

```python
(python-run "from contextlib import *\ndef drive(c):\n    try:\n        while True: c.send(None)\n    except StopIteration as e:\n        return e.value\n    except BaseException as e:\n        return type(e).__name__, str(e)\nclass A:\n    async def aclose(self): print('aclosed')\nasync def ac():\n    async with aclosing(A()) as a: print(type(a).__name__)\n    async with nullcontext(5) as n: print(n)\ndrive(ac())\nclass AM:\n    def __init__(self, n, ans=None): self.n, self.ans = n, ans\n    async def __aenter__(self): print('enter', self.n); return self.n\n    async def __aexit__(self, *e): print('exit', self.n, repr(e[1])); return self.ans\nclass SM:\n    def __enter__(self): print('sync in')\n    def __exit__(self, *e): print('sync out', repr(e[1]))\nasync def acb(x, k=0): print('acb', x, k)\nasync def st(exc=None, ans=None):\n    async with AsyncExitStack() as s:\n        print(await s.enter_async_context(AM(1, ans)))\n        s.enter_context(SM())\n        s.push_async_callback(acb, 4, k=5)\n        s.callback(print, 'cb')\n        @s.push_async_exit\n        async def last(*e): print('last', repr(e[1]))\n        s.push_async_exit(AM(2))\n        if exc: raise exc\n    return 'done'\nprint(drive(st()))\nprint(drive(st(ValueError('v'))))\nprint(drive(st(ValueError('v'), True)))\nasync def bad():\n    async with AsyncExitStack() as s: await s.enter_async_context(SM())\nprint(drive(bad()))\nasync def mv():\n    async with AsyncExitStack() as s:\n        s.push_async_callback(acb, 1)\n        k = s.pop_all()\n    print('moved', type(k).__name__)\n    await k.aclose()\ndrive(mv())\nprint(issubclass(AM, AbstractAsyncContextManager), issubclass(SM, AbstractAsyncContextManager), isinstance(nullcontext(), AbstractContextManager))\n")
```
---
```output
A
aclosed
5
enter 1
1
sync in
exit 2 None
last None
cb
acb 4 5
sync out None
exit 1 None
done
enter 1
1
sync in
exit 2 ValueError('v')
last ValueError('v')
cb
acb 4 5
sync out ValueError('v')
exit 1 ValueError('v')
('ValueError', 'v')
enter 1
1
sync in
exit 2 ValueError('v')
last ValueError('v')
cb
acb 4 5
sync out ValueError('v')
exit 1 ValueError('v')
done
('TypeError', "'__main__.SM' object does not support the asynchronous context manager protocol")
moved AsyncExitStack
acb 1 0
True False True
```
