What `__iter__` answers (`python/runtime-flow.x`): a subclass of list is read as
it is at each step, iter() on a subclass of a builtin is an iterator, and an
`__iter__` that is a generator gives one value a step.  Every expectation is a
real CPython output.

## what __iter__ answers

### a for loop over a list subclass sees a store, an append, a delete, an insert, a clear, += and a slice store, with list's __iter__, one that calls super(), and a generator

```python
(python-run "class L(list):\n    pass\nclass N(list):\n    def __iter__(self):\n        return super().__iter__()\nclass G(list):\n    def __iter__(self):\n        for x in list.__iter__(self):\n            yield x * 10\ndef run(c, start, f):\n    l = c(start)\n    seen = []\n    for x in l:\n        seen.append(x)\n        if len(seen) > 12:\n            break\n        f(l, x)\n    print(seen, list(l))\ndef store(l, x):\n    if x == 1:\n        l[2] = 30\ndef grow(l, x):\n    if x < 3:\n        l.append(x + 10)\ndef drop(l, x):\n    if x == 1:\n        l.remove(1)\ndef tail(l, x):\n    if x == 1:\n        l.pop()\ndef front(l, x):\n    if x == 1 and len(l) == 3:\n        l.insert(0, 0)\ndef clear(l, x):\n    l.clear()\ndef plus(l, x):\n    if x == 1:\n        l += [8, 9]\ndef cut(l, x):\n    if x == 1:\n        l[1:] = [7, 6]\nfor c in (L, N):\n    for f in (store, grow, drop, tail, front, clear, plus, cut):\n        run(c, [1, 2, 3], f)\ng = G([1, 2])\ns = []\nfor x in g:\n    s.append(x)\n    if x == 10:\n        g.append(3)\nprint(s)")
```
---
```output
[1, 2, 30] [1, 2, 30]
[1, 2, 3, 11, 12] [1, 2, 3, 11, 12]
[1, 3] [2, 3]
[1, 2] [1, 2]
[1, 1, 2, 3] [0, 1, 2, 3]
[1] []
[1, 2, 3, 8, 9] [1, 2, 3, 8, 9]
[1, 7, 6] [1, 7, 6]
[1, 2, 30] [1, 2, 30]
[1, 2, 3, 11, 12] [1, 2, 3, 11, 12]
[1, 3] [2, 3]
[1, 2] [1, 2]
[1, 1, 2, 3] [0, 1, 2, 3]
[1] []
[1, 2, 3, 8, 9] [1, 2, 3, 8, 9]
[1, 7, 6] [1, 7, 6]
[10, 20, 30]
```

### iter(), a comprehension, enumerate, zip and map over a list subclass, and __init__ run again during the loop

```python
(python-run "class L(list):\n    pass\nl = L([1, 2, 3])\nit = iter(l)\nprint(next(it))\nl[1] = 99\nprint(next(it), next(it), next(it, 'end'))\nl.append(4)\nprint(next(it, 'still'), l)\nit = iter(l)\nprint(iter(it) is it, it is l, list(it))\nl = L([1, 2])\nprint([l.append(x + 5) or x for x in l if len(l) < 5], l)\nl = L([1, 2, 3])\nr = []\nfor i, x in enumerate(l):\n    if i == 0:\n        l[2] = 60\n    r.append((i, x))\nprint(r)\nl = L([1, 2, 3])\nr = []\nfor a, b in zip(l, l):\n    if a == 1:\n        l[1] = 7\n    r.append((a, b))\nprint(r)\nl = L([1, 2, 3])\nm = map(str, l)\nnext(m)\nl[1] = 'z'\nprint(list(m))\nclass I(list):\n    def __init__(self, n):\n        super().__init__(range(n))\ni = I(3)\nr = []\nfor x in i:\n    if x == 0:\n        i.__init__(5)\n    r.append(x)\nprint(r)")
```
---
```output
1
99 3 end
still [1, 99, 3, 4]
True False [1, 99, 3, 4]
[1, 2, 6] [1, 2, 6, 7, 11]
[(0, 1), (1, 2), (2, 60)]
[(1, 1), (7, 7), (3, 3)]
['z', '3']
[0, 1, 2, 3, 4]
```

### a generator __iter__ runs in step with the loop and stops at a break, on a class and on a metaclass

```python
(python-run "class C:\n    def __iter__(self):\n        for i in range(4):\n            print('give', i)\n            yield i\nfor x in C():\n    print('body', x)\n    if x == 1:\n        break\nprint([x for x in C() if x > 2])\nit = iter(C())\nprint(next(it))\nclass E:\n    def __iter__(self):\n        i = 0\n        while i < 50:\n            yield i\n            i += 1\n        raise ValueError('read too far')\nfor x in E():\n    if x == 3:\n        break\nprint(x)\nprint([a for a, b in zip(E(), 'ab')])\nclass M(type):\n    def __iter__(cls):\n        for n in 'pqr':\n            print('make', n)\n            yield n\nclass K(metaclass=M):\n    pass\nfor n in K:\n    print('see', n)\n    if n == 'q':\n        break\nit = iter(K)\nprint(next(it), next(it), iter(it) is it)")
```
---
```output
give 0
body 0
give 1
body 1
give 0
give 1
give 2
give 3
[3]
give 0
0
3
[0, 1]
make p
see p
make q
see q
make p
make q
p q True
```

### iter() on a subclass of dict, tuple, str and frozenset is an iterator

```python
(python-run "class D(dict):\n    pass\nclass T(tuple):\n    pass\nclass S(str):\n    pass\nclass F(frozenset):\n    pass\nfor v in (D(a=1), T((1, 2)), S('xy'), F([5])):\n    it = iter(v)\n    print(next(it), list(it), iter(it) is it)")
```
---
```output
a [] True
1 [2] True
x ['y'] True
5 [] True
```
