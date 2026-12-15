List length (`python/types.x`, `python/runtime-seq.x`): a list keeps its
length, so `len` and a subscript no longer count it, and an item store, a
delete and a pop change the list in place once it holds its elements alone.
Every expectation is a real CPython output.

## list count

### 10,000 appends that read len, subscripts across the list, a stack of appends and pops, and a queue of pop(0)s

```python
(python-run "import gc\nl = []\nt = 0\nfor i in range(10000):\n    l.append(i)\n    t += len(l)\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(l), t, l[0], l[-1], l[5000])\ns = 0\nfor i in range(0, 10000, 50):\n    s += l[i] - l[-1 - i]\n    if i % 2500 == 0:\n        gc.collect()\nprint(s)\nst = list(range(500))\nfor i in range(2000):\n    st.append(i)\n    if st.pop() != i:\n        print('bad')\n    if i % 250 == 0:\n        gc.collect()\nprint(len(st), st[-1])\nq = list(range(5000))\ngot = 0\nwhile q:\n    got += q.pop(0)\n    if len(q) % 2500 == 0:\n        gc.collect()\nprint(got, len(q))\n")
```
---
```output
10000 50005000 0 9999 5000
-9800
500 499
12497500 0
```

### stores and deletes in place, and a loop of 500 deletes from the end between appends

```python
(python-run "import gc\na = list(range(10))\nfor i in range(10):\n    a[i] = a[i] * 2\ndel a[-1]\ndel a[0]\na.append(99)\nprint(a, len(a))\nw = list(range(1000))\nfor i in range(500):\n    del w[-1]\n    w.append(-i)\n    del w[len(w) - 1]\n    if i % 100 == 0:\n        gc.collect()\nprint(len(w), w[-1], w[0])\n")
```
---
```output
[2, 4, 6, 8, 10, 12, 14, 16, 99] 9
500 499 0
```

### a store, a pop and a delete after the list was copied, sliced, made a tuple or summed; the methods that rebuild it; IndexError; a subclass; aliases

```python
(python-run "l = [1, 2, 3, 4]\nl[0] = 9\nprint(l)\nc = l.copy()\nc.pop()\nl.pop(1)\nprint(c, l, len(c), len(l))\ns = l[1:]\ndel l[1]\nprint(s, l)\nt = tuple(l)\nl[0] = 7\nprint(t, l)\nb = l + [5]\nl.pop()\nprint(b, l, len(b), len(l))\nm = [3, 1, 2]\nm.sort()\nm.reverse()\nm.insert(1, 8)\nprint(m, len(m))\nm.remove(8)\nprint(m, len(m))\nm.clear()\nprint(m, len(m))\nm.append(1)\nm.pop()\nm.append(2)\nprint(m, len(m))\nn = [5, 6]\nn.pop(0)\nn.append(7)\nn.pop(0)\nn.append(8)\nprint(n, len(n), n[-1])\nfor bad in (lambda: [].pop(), lambda: [1].pop(5), lambda: n.__setitem__(9, 0), lambda: n.__delitem__(-9)):\n    try:\n        bad()\n    except IndexError as e:\n        print('IndexError', e)\ntry:\n    del n[4]\nexcept IndexError as e:\n    print('IndexError', e)\ntry:\n    n[-4] = 1\nexcept IndexError as e:\n    print('IndexError', e)\nclass L(list):\n    pass\nk = L([1, 2, 3])\nk.pop(0)\nk[0] = 5\ndel k[-1]\nk.append(6)\nprint(k, len(k), type(k).__name__)\nx = [0] * 3\ny = x\ny[1] = 4\ndel y[0]\nprint(x, y is x, len(x))\nz = list(range(5))\nz[1:3] = [9]\nprint(z, len(z), z[-1])\nz.extend([1, 2])\nz += [3]\ndel z[2:4]\nprint(z, len(z), bool(z), 4 in z)\n")
```
---
```output
[9, 2, 3, 4]
[9, 2, 3] [9, 3, 4] 3 3
[3, 4] [9, 4]
(9, 4) [7, 4]
[7, 4, 5] [7] 3 1
[3, 8, 2, 1] 4
[3, 2, 1] 3
[] 0
[2] 1
[7, 8] 2 8
IndexError pop from empty list
IndexError pop index out of range
IndexError list assignment index out of range
IndexError list assignment index out of range
IndexError list assignment index out of range
IndexError list assignment index out of range
[5, 6] 2 L
[4, 0] True 2
[0, 9, 3, 4] 4 4
[0, 9, 1, 2, 3] 5 True False
```
