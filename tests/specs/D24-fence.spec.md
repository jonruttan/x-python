# A block under the reader's closing fence

A block of a larger source ends at a mark: `(Reader with-fence MARK thunk)`
puts it on the session's reader, and `(Reader fence)` publishes it.  Python
reads through a tokenizer of its own, so its input evaluator asks for the
mark and ends there too, and the reader goes on from just past it.

`df-pipe` writes a text down a pipe and answers the reading end.

## a Python block of a larger source

### the block ends at the mark, and the reader goes on from the line after

The block defines `k` and its last expression is `k + 1`, 5.  The line the
mark is on has nothing after it, and the next line is the prose.

```python
(%seq
  (do (import x/sys/file) (import x/reader/reader) (import x/repl/lang)
      (import python/core python-repl-register!) (python-repl-register!)
      (def df-pipe
        (fn (_ text)
          (let ((p (Sys pipe)))
            (File write (rest p) text (Str8 length text))
            (File close (rest p))
            (first p)))))
  (let ((fd (df-pipe "k = 4\nk + 1\n~~~\nBetween.\n")))
    (let ((r (Reader with-fd fd
               (fn (_)
                 (let ((v (Reader with-fence "~~~" (fn (_) (Lang run-input "python")))))
                   (list v (Reader line) (Reader line)))))))
      (File close fd)
      (write r) (newline))))
```
---
    (5 "" "Between.")

### a mark inside an indented block ends the block and the source

```python
(let ((fd (df-pipe "def df_twice(n):\n    return n * 2\n~~~\nafter\n")))
  (let ((r (Reader with-fd fd
             (fn (_)
               (Reader with-fence "~~~" (fn (_) (Lang run-input "python")))
               (list (py-df_twice 21) (Reader line) (Reader line))))))
    (File close fd)
    (write r) (newline)))
```
---
    (42 "" "after")

### a mark inside a string is the string's text

```python
(let ((fd (df-pipe "s = '~~~'\nlen(s)\n~~~\n")))
  (let ((r (Reader with-fd fd
             (fn (_) (Reader with-fence "~~~" (fn (_) (Lang run-input "python")))))))
    (File close fd)
    (write r) (newline)))
```
---
    3

### a mark that a Python name would begin with ends the block

`END` alone is a name, as long as the mark: the mark ends the block all the
same, and `END` is never looked up.

```python
(let ((fd (df-pipe "k = 4\nk + 2\nEND\nBetween.\n")))
  (let ((r (Reader with-fd fd
             (fn (_)
               (let ((v (Reader with-fence "END" (fn (_) (Lang run-input "python")))))
                 (list v (Reader line) (Reader line)))))))
    (File close fd)
    (write r) (newline)))
```
---
    (6 "" "Between.")

### a mark that a Python string would begin with ends the block

Three quotes open a string that runs to the end of the source: the mark
ends the block, and the text after it is the reader's.

```python
(let ((fd (df-pipe "k = 4\nk + 3\n'''\nBetween.\n")))
  (let ((r (Reader with-fd fd
             (fn (_)
               (let ((v (Reader with-fence "'''" (fn (_) (Lang run-input "python")))))
                 (list v (Reader line) (Reader line)))))))
    (File close fd)
    (write r) (newline)))
```
---
    (7 "" "Between.")

### the rest of the mark's line is the reader's

```python
(let ((fd (df-pipe "k = 4\nk + 4\n~~~ trailing\nBetween.\n")))
  (let ((r (Reader with-fd fd
             (fn (_)
               (let ((v (Reader with-fence "~~~" (fn (_) (Lang run-input "python")))))
                 (list v (Reader line) (Reader line)))))))
    (File close fd)
    (write r) (newline)))
```
---
    (8 " trailing" "Between.")

### with no fence a source is read to its end

`~` is Python's invert: `~5` is -6.

```python
(let ((fd (df-pipe "~5\n")))
  (let ((r (Lang run "python" fd)))
    (File close fd)
    (write r) (newline)))
```
---
    -6

## blocks of two langs in one source

### each block runs in its lang, and a later block uses an earlier one's names

`df-doc` reads lines to an opening fence and runs the block under it.  The
Python block answers `df_k + 1`, 9; the x block calls Python's function,
42; the last block reads `df_k` again, 800.

```python
(%seq
  (do (def df-cell
        (fn (_ lang)
          (let ((v (Reader with-fence "~~~" (fn (_) (Lang run-input lang)))))
            (Reader line)
            (list lang v))))
      (def df-doc
        (fn (self acc)
          (let ((l (Reader line)))
            (if (Reader eof? l) (%reverse acc)
              (if (str=? l "~~~python") (self (pair (df-cell "python") acc))
                (if (str=? l "~~~x") (self (pair (df-cell "x") acc))
                  (self (pair l acc)))))))))
  (let ((fd (df-pipe "Title\n\n~~~python\ndef df_double(n):\n    return n * 2\ndf_k = df_double(4)\ndf_k + 1\n~~~\nBetween.\n~~~x\n(py-df_double 21)\n~~~\n~~~python\ndf_k * 100\n~~~\nEnd.\n")))
    (let ((r (Reader with-fd fd (fn (_) (df-doc ())))))
      (File close fd)
      (write r) (newline))))
```
---
    ("Title" "" ("python" 9) "Between." ("x" 42) ("python" 800) "End.")
