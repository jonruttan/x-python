List iteration (`python/runtime-flow.x`, `python/types.x`): a for loop, iter(),
a comprehension, enumerate, zip, map and filter read a plain list as it is at
each step, as CPython does, rather than the elements it had when the loop
began.  Every expectation is a real CPython output.

## list iteration

### a for loop sees a store ahead of it, reaches an append, and finds its next index again after a delete, an insert, a sort, a reverse, a clear, a slice store or a copy made to store

```python
(python-run "l = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        l[2] = 30\nprint()\nl = [1, 2]\nfor x in l:\n    print(x, end=',')\n    if x < 3:\n        l.append(x + 10)\nprint(l)\nl = [1, 2, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 2:\n        l.remove(x)\nprint(l)\nl = [1, 2, 3, 4]\nfor x in l:\n    print(x, end=',')\n    l.pop(0)\nprint(l)\nl = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 1 and len(l) == 3:\n        l.insert(0, 0)\nprint(l)\nl = [1, 2, 3, 4]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        del l[2]\nprint(l)\nl = [1, 2, 3, 4, 5]\nfor x in l:\n    print(x, end=',')\n    if x == 3:\n        del l[0]\nprint(l)\nl = [3, 1, 2]\nfor x in l:\n    print(x, end=',')\n    l.sort()\nprint(l)\nl = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    l.clear()\nprint(l)\nl = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        l.reverse()\nprint(l)\nl = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        l[:] = [7, 8, 9, 10]\nprint(l)\nl = [1, 2, 3]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        t = tuple(l)\n        l[1] = 20\nprint(l, t)\nl = [1, 2]\nfor x in l:\n    print(x, end=',')\n    if x == 1:\n        l += [5]\n        l.extend([6])\nprint(l)")
```
---
```output
1,2,30,
1,2,11,12,[1, 2, 11, 12]
1,2,3,[1, 2, 3]
1,3,[3, 4]
1,1,2,3,[0, 1, 2, 3]
1,2,4,[1, 2, 4]
1,2,3,5,[2, 3, 4, 5]
3,2,3,[1, 2, 3]
1,[]
1,2,1,[1, 2, 3]
1,8,9,10,[7, 8, 9, 10]
1,20,3,[1, 20, 3] (1, 2, 3)
1,2,5,6,[1, 2, 5, 6]
```

### iter() on a list sees a store and an append, and once it ends stays ended though the list grows

```python
(python-run "a = [1, 2, 3]\nit = iter(a)\nprint(next(it), end=',')\na[1] = 99\nprint(next(it), end=',')\na.append(4)\nprint(list(it), list(it))\na.append(5)\nprint(list(it), a)\nb = [1]\nit = iter(b)\nprint(list(it))\nb.append(2)\nprint(list(it), b)")
```
---
```output
1,99,[3, 4] []
[] [1, 99, 3, 4, 5]
[1]
[] [1, 2]
```

### enumerate, a comprehension, nested loops, break and else, in, unpacking, zip, map, None items and a subclass

```python
(python-run "l = [1, 2, 5, 6]\nfor i, x in enumerate(l):\n    if i == 0:\n        l[3] = 60\n    print(i, x, end=',')\nprint()\nm = [1, 2, 3]\nprint([x * 10 for x in m if (x != 1 or m.append(4) is None)])\ns = 0\nfor x in m:\n    for y in m:\n        s += x * y\nprint(s)\nfor x in m:\n    if x == 2:\n        break\nelse:\n    print('no')\nprint(x)\nfor x in []:\n    pass\nelse:\n    print('empty else')\nn = [0] * 5\nfor x in n:\n    n[len(n) - 1] = 7\nprint(n, 4 in n, 7 in n)\np, q, r = [1, 2, 3]\nprint(p, q, r)\nprint(list(zip([1, 2, 3], [4, 5])), list(map(str, [1, 2])))\nz = [None, None]\nfor x in z:\n    print(x, end=',')\nprint()\nclass L(list):\n    pass\nk = L([1, 2])\nfor x in k:\n    print(x, end=',')\nprint()")
```
---
```output
0 1,1 2,2 5,3 60,
[10, 20, 30, 40]
100
2
empty else
[0, 0, 0, 0, 7] False True
1 2 3
[(1, 4), (2, 5)] ['1', '2']
None,None,
1,2,
```

### a delete from a list whose ends hold the same element still appends at the end

```python
(python-run "l = [5, 3, 5]\ndel l[1]\nl.append(7)\nprint(l, len(l))\nm = [4, 4]\ndel m[1]\nm.append(8)\nprint(m)\nn = [1, 2, 1, 2, 1]\ndel n[2]\nn.append(9)\nfor x in n:\n    if x == 2:\n        n.append(0) if len(n) < 7 else None\nprint(n)")
```
---
```output
[5, 5, 7] 3
[4, 8]
[1, 2, 2, 1, 9, 0, 0]
```
