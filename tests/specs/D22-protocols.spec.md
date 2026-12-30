Containers shared with every other lang, through x-lang's `Sequence` and
`Mapping` protocols (`x/protocol/sequence`, `x/protocol/mapping`).

Python's list and dict answer the protocols, so any lang holding one reads
and changes it in place. Python reaches a container that is none of its own
through the same protocols: `len()`, a subscript, an item store, `del`, a
loop and `in` ask the registry before they refuse. Nothing is copied.

`%py-repl-eval` defines a function at the prompt, and x calls it by its
prefixed name with an x value.

## a Python list, from x

### a list answers the Sequence protocol

```python
(%seq
  (do (import x/protocol/sequence) (import x/protocol/mapping)
      (import x/type/vector) (import x/type/array) (import x/type/dict)
      (def px-w (fn (_ v) (%seq (write v) (newline))))
      (%py-repl-eval "def show(r):\n    print(r)")
      (%py-repl-eval "def mk():\n    return [10, 20, 30]"))
  (let ((l (py-mk)))
    (let ((s (Sequence of l)))
      (px-w (list (s length l) (s ref 1 l) (s ->list l))))))
```
---
    (3 20 (10 20 30))

### a store, an insert and a removal from x are seen by Python

```python
(%seq
  (%py-repl-eval "shared = [10, 20, 30]\ndef get():\n    return shared")
  (let ((l (py-get)))
    (let ((s (Sequence of l)))
      (%seq (s set! 0 11 l)
        (%seq (s insert! 1 15 l)
          (%seq (s push! 40 l)
            (%seq (px-w (s remove! 2 l))
              (%py-repl-eval "print(shared, len(shared))"))))))))
```
---
```output
20
[11, 15, 30, 40] 4
```

### an index outside the list raises

```python
(let ((l (py-get)))
  (px-w (list (guard (e (Err label e)) ((Sequence of l) ref 9 l))
               (guard (e (Err label e)) ((Sequence of l) insert! 9 0 l)))))
```
---
    ('index 'index)

## a Python dict, from x

### a dict answers the Mapping protocol

```python
(%seq
  (%py-repl-eval "table = {1: 'one', 2: 'two'}\ndef tab():\n    return table")
  (let ((d (py-tab)))
    (let ((m (Mapping of d)))
      (px-w (list (m keys d) (m length d) (m has? 2 d) (m has? 3 d)
                   (Mapping missing? (m get 3 d)))))))
```
---
    ((1 2) 2 #t #f #t)

### a store and a removal from x are seen by Python

```python
(let ((d (py-tab)))
  (let ((m (Mapping of d)))
    (%seq (m set! 3 30 d)
      (%seq (m del! 1 d)
        (%py-repl-eval "print(3 in table, 1 in table, table[3], len(table))")))))
```
---
    True False 30 2

### a key is found as Python compares keys

`1 == 1.0` in Python, so the float finds the entry the int made.

```python
(%seq
  (%py-repl-eval "nums = {1: 'int'}\ndef numtab():\n    return nums\ndef half():\n    return 2 / 2")
  (let ((d (py-numtab)))
    (py-show ((Mapping of d) get (py-half) d))))
```
---
    int

## an x container, from Python

### len, a subscript and a negative index read an x vector

```python
(%seq
  (%py-repl-eval "def look(v):\n    return [len(v), v[0], v[-1]]")
  (let ((r (py-look (Vector of 7 8 9))))
    (px-w ((Sequence of r) ->list r))))
```
---
    (3 7 9)

### an item store from Python is seen by x

```python
(%seq
  (%py-repl-eval "def poke(v):\n    v[1] = 80\n    v[-1] = 90")
  (let ((v (Vector of 7 8 9)))
    (%seq (py-poke v) (px-w (Vector ->list v)))))
```
---
    (7 80 90)

### a loop, a constructor and `in` walk an x vector

```python
(%seq
  (%py-repl-eval "def walk(v):\n    t = 0\n    for e in v:\n        t = t + e\n    return [t, list(v), 8 in v, 5 in v, sum(v)]")
  (let ((r (py-walk (Vector of 7 8 9))))
    (py-show r)))
```
---
    [24, [7, 8, 9], True, False, 24]

### an index outside the vector is an IndexError

```python
(%seq
  (%py-repl-eval "def past(v):\n    try:\n        return v[3]\n    except IndexError:\n        return 'IndexError'")
  (py-show (py-past (Vector of 7 8 9))))
```
---
    IndexError

### an x Array grows and shrinks under del

```python
(%seq
  (%py-repl-eval "def drop(v):\n    del v[0]\n    return len(v)")
  (let ((a (Array of 1 2 3)))
    (px-w (list (py-drop a) (a ->list)))))
```
---
    (2 (2 3))

### an x list is a sequence too

```python
(%seq
  (%py-repl-eval "def third(v):\n    v[0] = 5\n    return v[2] + len(v)")
  (let ((l (list 1 2 3)))
    (px-w (list (py-third l) l))))
```
---
    (6 (5 2 3))

### a vector's length is fixed, and del says so

```python
(%seq
  (%py-repl-eval "def cut(v):\n    try:\n        del v[0]\n    except TypeError:\n        return 'TypeError'")
  (py-show (py-cut (Vector of 7 8 9))))
```
---
    TypeError

### an x Dict is read, stored into and deleted from by key

```python
(%seq
  (%py-repl-eval "def use(d):\n    d[3] = 30\n    del d[1]\n    return [len(d), d[2], d[3], 2 in d, 1 in d]")
  (let ((d (Dict from-plist (list 1 10 2 20))))
    (%seq (py-show (py-use d))
      (px-w (list (d has? 1) (d get 3))))))
```
---
```output
[2, 20, 30, True, False]
(#f 30)
```

### a missing key is a KeyError

```python
(%seq
  (%py-repl-eval "def miss(d):\n    try:\n        return d[9]\n    except KeyError:\n        return 'KeyError'")
  (py-show (py-miss (Dict from-plist (list 1 10)))))
```
---
    KeyError

## a value nobody answers for

### is refused as before

```python
(%seq
  (%py-repl-eval "def refuse(v):\n    out = []\n    for f in (len, list):\n        try:\n            f(v)\n        except TypeError as e:\n            out.append(str(e))\n    return out")
  (py-show (py-refuse 5)))
```
---
    ["object of type 'int' has no len()", "'int' object is not iterable"]
