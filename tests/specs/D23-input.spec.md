# A source on the reader's input stack

`(Lang run "python" FD)` pushes the descriptor on the reader's input stack and
calls Python's `%repl-eval-input`, which reads the source to its end from the
stack and runs it in the prompt's environment.  No text of the source is
gathered, and the value of the last expression comes back as it is.

## a source run from a descriptor

### the value of the last expression comes back

```python
(%seq
  (import x/sys/file)
  (import python/core python-repl-register!)
  (python-repl-register!)
  (def pi-w (fn (_ v) (%seq (write v) (newline))))
  (def pi-run
    (fn (_ text)
      (let ((p (Sys pipe)))
        (%seq (File write (rest p) text (Str8 length text))
          (%seq (File close (rest p))
            (Lang run "python" (first p)))))))
  (pi-w (pi-run "a = 20\na + 22\n")))
```
---
    42

### a name one source binds is there for the next

```python
(pi-w (pi-run "a * 2\n"))
```
---
    40

### blocks nest, and the last line needs no newline

```python
(pi-w (pi-run "def f(n):\n    if n > 1:\n        return n * f(n - 1)\n    else:\n        return 1\nf(5)"))
```
---
    120

### a source that ends in a statement answers nil

```python
(pi-w (pi-run "b = 1\n"))
```
---
    ()

### a string over lines, a blank line and a comment

```python
(pi-w (pi-run "s = '''one\ntwo'''\n\n# a note\nlen(s)\n"))
```
---
    7

### the value is the object, not a copy

```python
(let ((l (pi-run "shared = [1, 2]\nshared\n")))
  (pi-w (same? l (pi-run "shared\n"))))
```
---
    #t

### x calls a function a source defined

```python
(%seq (pi-run "def twice(n):\n    return n + n\n")
  (pi-w (py-twice 21)))
```
---
    42

### print writes as the source runs

```python
(pi-run "print('hi', a)\n")
```
---
    hi 20

### a source that does not parse raises

```python
(guard (e (pi-w (lit raised)))
  (pi-run "c = (1,\n"))
```
---
    'raised

### the session goes on after it

```python
(pi-w (pi-run "a + 1\n"))
```
---
    21

### a file longer than the reader's buffer

700 lines of 104 bytes each, 72,800 bytes with the first line: past the 65,536
the reader holds at once.

```python
(%seq
  (do (guard (_ ()) (File unlink "/tmp/x-python-input-big.py"))
      (python-run "with open(\"/tmp/x-python-input-big.py\", \"w\") as f:\n    f.write(\"t = 0\\n\")\n    for i in range(700):\n        f.write(\"t = t + 1  # \" + \"x\" * 90 + \"\\n\")\n    f.write(\"t\\n\")\n"))
  (%seq (pi-w (Lang run-file "python" "/tmp/x-python-input-big.py"))
    (File unlink "/tmp/x-python-input-big.py")))
```
---
    700
