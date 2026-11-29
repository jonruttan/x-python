Concatenation (`python/types.x`, `python/runtime-num.x`): a sum of two strs
is a node over both until something reads it, so building a str a piece at
a time is linear on either end.  Every expectation is a real CPython output.

## string concat

### a `+=` loop of 20,000 steps, which used to copy the whole str each step

```python
(python-run "s = ''\nfor i in range(20000):\n    s += 'ab'[i % 2]\nprint(len(s), s[:6], s[-4:], s.count('ab'), s == 'ab' * 10000)\n")
```
---
```output
20000 ababab abab 10000 True
```

### prepending, growing both ends at once, and doubling

```python
(python-run "t = ''\nfor i in range(10000):\n    t = str(i % 10) + t\nprint(len(t), t[:5], t[-5:])\nu = ''\nfor i in range(3000):\n    u = 'x' + u + 'y'\nprint(len(u), u[:3], u[-3:], u.count('xy'))\nx = 'a'\nfor _ in range(16):\n    x = x + x\nprint(len(x), x.count('a'))\n")
```
---
```output
10000 98765 43210
6000 xxx yyy 1
65536 65536
```

### sums that share a part, an empty side, a key, and a subclass

```python
(python-run "a = 'ab'\nb = a + 'cd'\nc = b + 'ef'\nd = b + 'gh'\nprint(c, d, b, a)\ne = c + d\nprint(e, len(e), e.find('gh'))\nf = ''\nseen = []\nfor i in range(5):\n    f += str(i)\n    seen.append(f)\nprint(*seen)\ng = f + ''\nh = '' + f\nprint(g == f, g, h, repr('' + ''), repr(f + '' + ''))\nprint({c: 1}['abcdef'], hash(c) == hash('abcdef'), c in {'abcdef'}, sorted([d, c, b]))\nclass S(str):\n    pass\nk = S('ab') + 'c'\nprint(k, type(k).__name__, 'z' + S('y'), (c + d)[3:9], list(b + 'x'))\n")
```
---
```output
abcdef abcdgh abcd ab
abcdefabcdgh 12 10
0 01 012 0123 01234
True 01234 01234 '' '01234'
1 True True ['abcd', 'abcdef', 'abcdgh']
abc str zy defabc ['a', 'b', 'c', 'd', 'x']
```
