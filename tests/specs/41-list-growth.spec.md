Growing a list (`python/types.x`, `python/runtime-seq.x`, `python/runtime-num.x`):
`append`, `extend` and `+=` hang fresh pairs on the list's last pair in place,
while the list is the only holder of its elements, so a loop of N of them is
linear; anything that keeps the elements (an iterator, a copy, a slice, the
right side of a sum) makes the next grow copy first, so it never sees the
list change.  Every expectation is a real CPython output.

## list growth

### loops of 10,000 appends, `+=`s and extends, and appends between reads, which used to copy the whole list each step

```python
(python-run "import gc\na = []\nfor i in range(10000):\n    a.append(i % 7)\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(a), a[:5], a[-3:], sum(a), a.count(6))\nb = []\nfor i in range(10000):\n    b += [i % 7]\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(b), b == a, b[9999])\nc = ['>']\nfor i in range(5000):\n    c.extend((i % 10, '.'))\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(c), c[:5], c[-2:])\nd = []\nfor i in range(5000):\n    d.append(i)\n    if i % 1000 == 999:\n        print(len(d), d[-1], d[0], 4999 in d, bool(d))\n    if i % 2500 == 0:\n        gc.collect()")
```
---
```output
10000 [0, 1, 2, 3, 4] [1, 2, 3] 29994 1428
10000 True 3
10001 ['>', 0, '.', 1, '.'] [9, '.']
1000 999 0 False True
2000 1999 0 False True
3000 2999 0 False True
4000 3999 0 False True
5000 4999 0 True True
```

### a second name sees a grow, and a copy, slice, tuple, iterator or sum made before it does not

```python
(python-run "a = [1]\nb = a\na.append(2)\nb += [3]\nprint(a, b, a is b)\nc = a.copy()\ns = a[1:]\nt = tuple(a)\nu = list(a)\nd = a + [9]\ne = [0] + a\na.append(4)\na.extend([5])\na += [6]\nprint(c, s, t, u, d, e, a)\nit = list(iter(a))\na.append(7)\nprint(it, a[-1], len(a))\nf = [1, 2]\nf += f\nf.extend(f)\nprint(f)\ng = [[]] * 3\ng[0].append(1)\ng[1] += [2]\nprint(g)\nh = [3, 1, 2]\nh.append(0)\nh.sort()\nh.append(9)\nh.reverse()\nh.append(-1)\nh.insert(0, 'i')\nh.append('j')\ndel h[1]\nh.append('k')\nh[2] = 'x'\nh.append('m')\nh[1:3] = ['p', 'q', 'r']\nh.append('n')\nprint(h, h.pop(), h.pop(0), h)\nh.remove('q')\nh.append('z')\nh.clear()\nh.append('only')\nprint(h, len(h))")
```
---
```output
[1, 2, 3] [1, 2, 3] True
[1, 2, 3] [2, 3] (1, 2, 3) [1, 2, 3] [1, 2, 3, 9] [0, 1, 2, 3] [1, 2, 3, 4, 5, 6]
[1, 2, 3, 4, 5, 6] 7 7
[1, 2, 1, 2, 1, 2, 1, 2]
[[1, 2], [1, 2], [1, 2]]
['p', 'q', 'r', 1, 0, -1, 'j', 'k', 'm'] n i ['p', 'q', 'r', 1, 0, -1, 'j', 'k', 'm']
['only'] 1
```

### a subclass, a default, a dict value, `+=` from any iterable, unpacking, a sum rebinding one name, and the arity errors

```python
(python-run "class L(list):\n    pass\nm = L()\nm.append(1)\nm += [2]\nm.extend('ab')\nprint(m, len(m), type(m).__name__, m[-1])\ndef f(x, acc=[]):\n    acc.append(x)\n    return acc\nf(1)\nprint(f(2), f(3) is f(4))\nimport gc\nd = {'k': []}\nfor i in range(3):\n    d['k'].append(i)\n    d.setdefault('j', []).append(-i)\n    gc.collect()\nprint(d)\nl = []\nl += (1, 2)\nl += range(3)\nl += 'ab'\nl += {'x': 0}\nl += map(abs, (-1, -4))\nl += []\nprint(l)\nfirst, *rest = l\nl.append('end')\nprint(first, rest[-1], l[-1])\nw = []\nw.append('a')\nw.append('b')\nprint('-'.join(w), w.index('b'), sorted(w, reverse=True), w)\nv = w\nw = w + ['c']\nv.append('d')\nprint(v, w)\ntry:\n    w.append()\nexcept TypeError as ex:\n    print('TypeError', ex)\ntry:\n    w.append(1, 2)\nexcept TypeError as ex:\n    print('TypeError', ex)\nr = w.append(0)\nq = w.extend([])\nprint(r, q, w)")
```
---
```output
[1, 2, 'a', 'b'] 4 L b
[1, 2, 3, 4] True
{'k': [0, 1, 2], 'j': [0, -1, -2]}
[1, 2, 0, 1, 2, 'a', 'b', 'x', 1, 4]
1 4 end
a-b 1 ['b', 'a'] ['a', 'b']
['a', 'b', 'd'] ['a', 'b', 'c']
TypeError list.append() takes exactly one argument (0 given)
TypeError list.append() takes exactly one argument (2 given)
None None ['a', 'b', 'c', 0]
```

### a bound method kept across a grow counts the list when it is called

```python
(python-run "l = [1]\napp = l.append\npop = l.pop\nix = l.index\nins = l.insert\napp(2)\napp(3)\nprint(pop(), ix(2), len(l), l)\nins(5, 'end')\nl += [0]\nprint(l, l.count(0), pop(0), l, pop(-2), l)")
```
---
```output
3 1 2 [1, 2]
[2, 0] 1 1 [2, 0] end [2, 0]
```
