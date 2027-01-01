# memoryview

### a view over bytes, a bytearray and an array

```python
(python-run "from array import array\nb = bytearray(b\"1234\")\nm = memoryview(b)\nprint(len(m), m[0], m[-1], list(m), m.itemsize, m.nbytes, m.readonly, m.format)\nm[0] = 65\nprint(b, list(m[1:]), list(m[1:-1]), len(m[2:2]))\nr = memoryview(b\"abc\")\nprint(r.readonly, list(r), r == b\"abc\", r == b\"xyz\", r == 5, b\"abc\" == r)\na = array(\"i\", [1, 2, 3, 4])\nma = memoryview(a)\nprint(list(ma), ma.itemsize, ma.nbytes, ma.format)\nma[1:3] = memoryview(array(\"i\", [7, 8]))\nprint(a)\ndef err(f):\n    try:\n        f()\n    except (TypeError, ValueError, AttributeError, IndexError) as e:\n        print(type(e).__name__, e)\ndef store_read_only():\n    r[0] = 1\ndef store_read_only_slice():\n    r[0:2] = b\"00\"\ndef index_past_end():\n    m[9]\ndef other_format():\n    ma[1:3] = memoryview(bytearray(2))\ndef other_length():\n    ma[0:2] = b\"1234\"\nerr(store_read_only)\nerr(store_read_only_slice)\nerr(index_past_end)\nerr(lambda: memoryview(b\"a\").noexist)\nerr(lambda: memoryview(5))\nerr(other_format)\nerr(other_length)\nmv = memoryview(bytearray(range(6)))\nmv[1:] = mv[:-1]\nprint(list(mv), list(memoryview(mv)[2:4]))")
```
---
```output
4 49 52 [49, 50, 51, 52] 1 4 False B
bytearray(b'A234') [50, 51, 52] [50, 51] 0
True [97, 98, 99] True False False True
[1, 2, 3, 4] 4 16 i
array('i', [1, 7, 8, 4])
TypeError cannot modify read-only memory
TypeError cannot modify read-only memory
IndexError index out of bounds on dimension 1
AttributeError 'memoryview' object has no attribute 'noexist'
TypeError memoryview: a bytes-like object is required, not 'int'
ValueError memoryview assignment: lvalue and rvalue have different structures
ValueError memoryview assignment: lvalue and rvalue have different structures
[0, 0, 1, 2, 3, 4] [1, 2]
```

### tobytes and tolist, over bytes, a bytearray, an array and a slice, and the orders tobytes takes

```python
(python-run "import array\nb = bytearray(b'hello')\nm = memoryview(b)\nt = m.tobytes()\nprint(t, type(t), m.tolist())\nb[0] = 74\nprint(t, m.tobytes(), m[1:3].tobytes(), m[1:3].tolist(), m[5:].tobytes(), m[5:].tolist())\nprint(memoryview(b'ab').tobytes() == b'ab', memoryview(b'').tobytes())\nh = memoryview(array.array('h', [1, -2, 300]))\nprint(h.tolist(), h.tobytes(), len(h.tobytes()))\nprint(h[1:].tolist(), h[1:].tobytes())\nl = m.tolist()\nl.append(1)\nprint(len(l), len(m))\nprint(m.tobytes('C'), m.tobytes('F'), m.tobytes('A'), m.tobytes(None), m.tobytes(order='C'))\nfor a in (('x',), (3,), ('C', 'C')):\n    try:\n        print(m.tobytes(*a))\n    except (TypeError, ValueError) as e:\n        print(type(e).__name__, e)\ntry:\n    m.tolist(1)\nexcept TypeError as e:\n    print(e)\nprint(hasattr(m, 'tobytes'), hasattr(memoryview, 'tolist'), memoryview.tobytes(m))\nf = m.tobytes\nprint(f())")
```
---
```output
b'hello' <class 'bytes'> [104, 101, 108, 108, 111]
b'hello' b'Jello' b'el' [101, 108] b'' []
True b''
[1, -2, 300] b'\x01\x00\xfe\xff,\x01' 6
[-2, 300] b'\xfe\xff,\x01'
6 5
b'Jello' b'Jello' b'Jello' b'Jello' b'Jello'
ValueError order must be 'C', 'F' or 'A'
TypeError tobytes() argument 'order' must be str or None, not int
TypeError tobytes() takes at most 1 argument (2 given)
memoryview.tolist() takes no arguments (1 given)
True True b'Jello'
b'Jello'
```
