# What an exception was raised from

`__context__`, `__cause__` and `__traceback__`, and what `sys.exception()` is
while a `finally` runs. Each expected output is a python3.14 run of the same
program.

### context, cause and the report of both

```python
(python-run "import sys, traceback\ndef chain(e):\n    out = []\n    while e is not None:\n        out.append(repr(e)); e = e.__context__\n    return ' <- '.join(out)\ndef t(name, f):\n    try:\n        print(name, f())\n    except BaseException as e:\n        print(name, type(e).__name__, e, '|', chain(e))\ne = ValueError('fresh')\nprint(e.__context__, e.__cause__, e.__suppress_context__, e.__traceback__, e.with_traceback(None) is e)\ndef raised():\n    try:\n        raise KeyError('a')\n    except KeyError:\n        raise ValueError('b')\nt('raised', raised)\ndef runtime():\n    try:\n        {}['k']\n    except KeyError:\n        1 / 0\nt('runtime', runtime)\ndef caught_inside():\n    try:\n        raise KeyError('a')\n    except KeyError:\n        try:\n            [][3]\n        except IndexError as e:\n            return chain(e)\nt('inside', caught_inside)\ndef three():\n    try:\n        try:\n            raise KeyError('a')\n        except KeyError:\n            int('x')\n    except ValueError:\n        raise OSError('c')\nt('three', three)\ndef again():\n    try:\n        raise KeyError('a')\n    except KeyError as e:\n        raise\nt('again', again)\ndef same():\n    try:\n        raise KeyError('a')\n    except KeyError as e:\n        raise e\nt('same', same)\ndef cycle():\n    a, b = KeyError('a'), ValueError('b')\n    try:\n        try:\n            raise a\n        except KeyError:\n            raise b\n    except ValueError:\n        raise a\nt('cycle', cycle)\ndef after():\n    try:\n        raise KeyError('a')\n    except KeyError:\n        pass\n    raise ValueError('b')\nt('after', after)\ndef none():\n    try:\n        raise KeyError('a')\n    except KeyError:\n        raise ValueError('b') from None\ntry:\n    none()\nexcept ValueError as e:\n    print(e.__suppress_context__, e.__cause__, repr(e.__context__))\ndef fin():\n    try:\n        raise KeyError('a')\n    finally:\n        print('in finally', repr(sys.exception()))\n        raise ValueError('b')\nt('finally', fin)\ndef fin2():\n    try:\n        raise KeyError('a')\n    finally:\n        try:\n            [][1]\n        except IndexError as e:\n            print(chain(e))\nt('finally2', fin2)\nprint(sys.exception())\ndef gen():\n    try:\n        yield 1\n    except KeyError:\n        raise ValueError('in gen')\ndef throw():\n    g = gen(); next(g)\n    g.throw(KeyError('t'))\nt('throw', throw)\ndef stop():\n    yield 1\n    raise StopIteration('s')\ntry:\n    list(stop())\nexcept RuntimeError as e:\n    print(e, repr(e.__cause__), repr(e.__context__), e.__suppress_context__)\ndef peek():\n    yield next(iter([]))\nt('peek', lambda: list(peek()))\ndef report_lines():\n    for l in traceback.format_exc().split('\\n'):\n        if l.startswith('  File'): print('  ' + l.split(', ', 1)[1])\n        elif l and l[0] != ' ': print(l)\ndef report(f):\n    try:\n        f()\n    except BaseException:\n        report_lines()\nreport(raised); report(none); report(three)\n")
```
---
```output
None None False None True
raised ValueError b | ValueError('b') <- KeyError('a')
runtime ZeroDivisionError division by zero | ZeroDivisionError('division by zero') <- KeyError('k')
inside IndexError('list index out of range') <- KeyError('a')
three OSError c | OSError('c') <- ValueError("invalid literal for int() with base 10: 'x'") <- KeyError('a')
again KeyError 'a' | KeyError('a')
same KeyError 'a' | KeyError('a')
cycle KeyError 'a' | KeyError('a') <- ValueError('b')
after ValueError b | ValueError('b')
True None KeyError('a')
in finally KeyError('a')
finally ValueError b | ValueError('b') <- KeyError('a')
IndexError('list index out of range') <- KeyError('a')
finally2 KeyError 'a' | KeyError('a')
None
throw ValueError in gen | ValueError('in gen') <- KeyError('t')
generator raised StopIteration StopIteration('s') StopIteration('s') True
peek RuntimeError generator raised StopIteration | RuntimeError('generator raised StopIteration') <- StopIteration()
Traceback (most recent call last):
  line 16, in raised
KeyError: 'a'
During handling of the above exception, another exception occurred:
Traceback (most recent call last):
  line 124, in report
  line 18, in raised
ValueError: b
Traceback (most recent call last):
  line 124, in report
  line 77, in none
ValueError: b
Traceback (most recent call last):
  line 38, in three
KeyError: 'a'
During handling of the above exception, another exception occurred:
Traceback (most recent call last):
  line 40, in three
ValueError: invalid literal for int() with base 10: 'x'
During handling of the above exception, another exception occurred:
Traceback (most recent call last):
  line 124, in report
  line 42, in three
OSError: c
```
