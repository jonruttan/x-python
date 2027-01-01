# contextlib: contextmanager and the small managers

`stdlib/contextlib.py`. Each expected output is a python3.14 run of the same
program.

### generators as context managers, and as decorators

```python
(python-run "from contextlib import *\ndef t(name, f):\n    try:\n        print(name, repr(f()))\n    except BaseException as e:\n        print(name, type(e).__name__, e)\n@contextmanager\ndef cm(log, catch=(), after=None):\n    \"cm's words\"\n    log.append('in')\n    try:\n        yield 'v'\n    except catch as e:\n        log.append(repr(e))\n        if after:\n            raise after\n    finally:\n        log.append('out')\ndef use(exc=None, **k):\n    log = []\n    r = 'end'\n    try:\n        with cm(log, **k) as v:\n            log.append(v)\n            if exc is not None:\n                raise exc\n    except BaseException as e:\n        r = repr(e), e is exc, repr(e.__cause__)\n    return log, r\nt('plain', use)\nt('raise', lambda: use(ValueError(1)))\nt('catch', lambda: use(ValueError(1), catch=ValueError))\nt('replace', lambda: use(ValueError(1), catch=ValueError, after=KeyError('k')))\nt('stop', lambda: use(StopIteration('s')))\nt('runtime', lambda: use(RuntimeError('r')))\nt('exit', lambda: use(SystemExit(3)))\nt('genexit', lambda: use(GeneratorExit()))\nt('zero', lambda: use(ZeroDivisionError))\ndef zero():\n    with cm([]):\n        1 / 0\nt('zerodiv', zero)\nprint(cm.__name__, cm.__doc__, cm([]).__doc__)\n@contextmanager\ndef never():\n    if 0:\n        yield\n@contextmanager\ndef twice():\n    try:\n        yield 1\n    except ValueError:\n        pass\n    yield 2\ndef w(m, e=None):\n    with m:\n        if e: raise e\nt('never', lambda: w(never()))\nt('twice', lambda: w(twice()))\nt('twice-exc', lambda: w(twice(), ValueError()))\n@contextmanager\ndef stopper():\n    try:\n        yield\n    except StopIteration:\n        raise StopIteration('mine')\nt('stopper', lambda: w(stopper(), StopIteration('x')))\nm = cm([])\nwith m: pass\nt('again', lambda: w(m))\nlog = []\n@cm(log)\ndef f(a, b=2):\n    \"f's words\"\n    log.append((a, b))\n    return a + b\nprint(f(1), f(1, b=5), f.__name__, f.__doc__, log)\nt('exit-class', lambda: [(c.__enter__(), c.__exit__(ValueError, None, None)) for c in [cm([])]])\nclass D(ContextDecorator):\n    def __enter__(self): print('D in'); return self\n    def __exit__(self, *e): print('D out', e[0]); return True\n@D()\ndef g(x):\n    raise ValueError(x)\nprint(g(3))\n")
```
---
```output
plain (['in', 'v', 'out'], 'end')
raise (['in', 'v', 'out'], ('ValueError(1)', True, 'None'))
catch (['in', 'v', 'ValueError(1)', 'out'], 'end')
replace (['in', 'v', 'ValueError(1)', 'out'], ("KeyError('k')", False, 'None'))
stop (['in', 'v', 'out'], ("StopIteration('s')", True, 'None'))
runtime (['in', 'v', 'out'], ("RuntimeError('r')", True, 'None'))
exit (['in', 'v', 'out'], ('SystemExit(3)', True, 'None'))
genexit (['in', 'v', 'out'], ('GeneratorExit()', True, 'None'))
zero (['in', 'v', 'out'], ('ZeroDivisionError()', False, 'None'))
zerodiv ZeroDivisionError division by zero
cm cm's words cm's words
never RuntimeError generator didn't yield
twice RuntimeError generator didn't stop
twice-exc RuntimeError generator didn't stop after throw()
stopper RuntimeError generator raised StopIteration
again AttributeError '_GeneratorContextManager' object has no attribute 'args'
3 6 f f's words ['in', (1, 2), 'out', 'in', (1, 5), 'out']
exit-class [('v', False)]
D in
D out <class 'ValueError'>
None
```

### closing, suppress, redirect_stdout, nullcontext and chdir

```python
(python-run "from contextlib import *\nimport sys, io, os\ndef t(name, f):\n    try:\n        print(name, repr(f()))\n    except BaseException as e:\n        print(name, type(e).__name__, e)\nclass T:\n    def close(self): print('closed')\nwith closing(T()) as x: print(type(x).__name__)\ndef cl():\n    with closing(T()): raise KeyError(1)\nt('closing', cl)\ndef sup(e, *kinds):\n    with suppress(*kinds) as s:\n        print(s)\n        raise e\n    return 'after'\nt('suppress', lambda: sup(ValueError(), ValueError))\nt('suppress2', lambda: sup(KeyError(), ValueError, LookupError))\nt('suppress3', lambda: sup(KeyError('k')))\nt('suppress4', lambda: sup(KeyError('k'), OSError))\ns = suppress(KeyError)\nwith s:\n    with s: {}['a']\n    print('inner done')\n    {}['b']\na, b = io.StringIO(), io.StringIO()\nr = redirect_stdout(a)\nwith r as q:\n    print('one')\n    with redirect_stdout(b): print('two')\n    with r: print('three')\n    print('four')\nprint(q is a, repr(a.getvalue()), repr(b.getvalue()))\nwith redirect_stderr(a): print('err', file=sys.stderr)\nprint(a.getvalue()[-4:], end='')\ndef re():\n    with redirect_stdout(io.StringIO()): raise ValueError('x')\nt('redirect', re)\nwith nullcontext() as n, nullcontext([1]) as n1: print(n, n1)\nhere = os.getcwd()\nc = chdir('/')\nwith c:\n    print(os.getcwd())\n    with c: print(os.getcwd())\nprint(os.getcwd() == here)\ndef cd():\n    with chdir('/no/such/dir'): print('no')\nt('chdir', cd)\nprint(os.getcwd() == here)\n")
```
---
```output
T
closed
closed
closing KeyError 1
None
suppress 'after'
None
suppress2 'after'
None
suppress3 KeyError 'k'
None
suppress4 KeyError 'k'
inner done
True 'one\nthree\nfour\n' 'two\n'
err
redirect ValueError x
None [1]
/
/
True
chdir FileNotFoundError [Errno 2] No such file or directory: '/no/such/dir'
True
```
