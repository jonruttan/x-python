# os

The operating system as Python names it, each function one of the platform's
`Sys` doors.  What a host answers differs, so the checks are of shape and
agreement: uname() is a five-field named tuple of strs printed as
`posix.uname_result(...)`, the working directory is absolute, the process id
an int.  The expectations are CPython 3.14's.

## the module

### the path spellings, uname, getcwd, getpid, cpu_count and getenv

```python
(python-run "import os\nprint(os.name, os.sep, os.curdir, os.pardir, os.extsep, os.pathsep, repr(os.linesep), os.devnull, os.altsep)\nu = os.uname()\nprint(type(u).__name__, len(u))\nprint(str(u).startswith(\"posix.uname_result(sysname=\"), u.sysname == u[0], u.machine == u[4])\nprint(all(isinstance(v, str) for v in u))\nprint(os.getcwd() == os.getcwd(), os.getcwd().startswith(\"/\"))\nprint(type(os.getpid()).__name__, os.getpid() > 0, os.cpu_count() >= 1)\nprint(os.getenv(\"X_PYTHON_NO_SUCH_VARIABLE\"), os.getenv(\"X_PYTHON_NO_SUCH_VARIABLE\", \"dflt\"))\nprint(type(os.getenv(\"PATH\")).__name__)")
```
---
```output
posix / . .. . : '\n' /dev/null None
uname_result 5
True True True
True
True True
int True True
None dflt
str
```

### chdir

```python
(python-run "def t(name, f):\n    try:\n        print(name, f())\n    except BaseException as e:\n        print(name, type(e).__name__, e)\nimport os\nhere = os.getcwd()\nprint(os.chdir('/'), os.getcwd())\nimport heapq\nprint(os.chdir(here), os.getcwd() == here)\nt('missing', lambda: os.chdir('/no/such/dir'))\nt('file', lambda: os.chdir('/etc/hosts'))\nt('float', lambda: os.chdir(3.5))\nprint(NotADirectoryError.__bases__)\n")
```
---
```output
None /
None True
missing FileNotFoundError [Errno 2] No such file or directory: '/no/such/dir'
file NotADirectoryError [Errno 20] Not a directory: '/etc/hosts'
float TypeError chdir: path should be string, bytes, os.PathLike or integer, not float
(<class 'OSError'>,)
```
