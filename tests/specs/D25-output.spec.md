# Output on the session's streams

`print` writes to the output the session is on, and `sys.stderr` to its
error stream: descriptors 1 and 2, or the ones a caller has pushed on the
output and error stacks (`Stream with-fd`, `Stream with-file`,
`Stream with-error-file`).  What a block prints is captured by pushing a
descriptor for the length of its run, and none of it is held in memory.

`po-run` runs a source from a pipe with a file pushed on the output stack,
and shows the file's text after `shown:`.

## a stream on the output stack

### what a source prints goes where the stream points

```python
(%seq
  (import x/sys/file) (import x/sys/stream)
  (import python/core python-repl-register!)
  (python-repl-register!)
  (def po-run
    (fn (_ text)
      (let ((t (File temp "/tmp/x-spec-py-out-")) (p (Sys pipe)))
        (%seq (File close (first t))
          (%seq (File write (rest p) text (Str8 length text))
            (%seq (File close (rest p))
              (%seq (Stream with-file (rest t) (fn (_) (Lang run "python" (first p))))
                (%seq (File close (first p))
                  (%seq (display "shown:\n")
                    (%seq (display (File read-all (rest t)))
                      (%seq (File unlink (rest t)) ())))))))))))
  (po-run "print(6 * 7)\nprint('two')\n"))
```
---
```output
shown:
42
two
```

### a str that holds a zero byte goes there too

Such a str is written as bytes, not displayed.  The file's text is shown to
its first zero byte.

```python
(%seq (po-run "print('a\\0b')\n") (%seq (newline) ()))
```
---
```output
shown:
a
```

## a stream on the error stack

### what a source writes to sys.stderr goes where the error stream points

`print` is shown as it runs; the write to `sys.stderr` goes to the file
pushed on the error stack, whose text is shown after `errors:`.

```python
(let ((t (File temp "/tmp/x-spec-py-err-")) (p (Sys pipe)) (text "import sys\nprint('out')\nsys.stderr.write('bad\\n')\n"))
  (%seq (File close (first t))
    (%seq (File write (rest p) text (Str8 length text))
      (%seq (File close (rest p))
        (%seq (Stream with-error-file (rest t) (fn (_) (Lang run "python" (first p))))
          (%seq (File close (first p))
            (%seq (display "errors:\n")
              (%seq (display (File read-all (rest t)))
                (%seq (File unlink (rest t)) ())))))))))
```
---
```output
out
errors:
bad
```
