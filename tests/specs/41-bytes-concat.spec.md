Concatenation of bytes (`python/types.x`, `python/runtime-num.x`): a sum of
two bytes, and a bytearray grown by `append`, `extend` or `+=`, holds a node
over both parts until something reads it, as a str's sum does, so growing
one a piece at a time is linear.  Every expectation is a real CPython output.

## bytes concat

### loops of 10,000 appends, `+=`s, extends and bytes `+=`s, which used to copy the whole payload each step

```python
(python-run "import gc\nba = bytearray()\nfor i in range(10000):\n    ba.append(97 + i % 2)\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(ba), ba[:6], ba[-4:], ba.count(b'ab'), ba == b'ab' * 5000)\nbb = bytearray()\nfor i in range(10000):\n    bb += b'ab'[i % 2:i % 2 + 1]\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(bb), bb[:6], bb == ba)\nbe = bytearray(b'>')\nfor i in range(5000):\n    be.extend([48 + i % 10, 32])\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(be), be[:9], be[-4:])\nb = b''\nfor i in range(10000):\n    b += bytes([48 + i % 10])\n    if i % 2500 == 0:\n        gc.collect()\nprint(len(b), b[:5], b[-5:], type(b).__name__)\n")
```
---
```output
10000 bytearray(b'ababab') bytearray(b'abab') 5000 True
10000 bytearray(b'ababab') True
10001 bytearray(b'>0 1 2 3 ') bytearray(b'8 9 ')
10000 b'01234' b'56789' bytes
```

### `+=` grows a bytearray in place, so a second name sees it, and a refusal changes nothing

```python
(python-run "import array\na = bytearray(b'x')\nc = a\na += b'y'\nprint(c, a is c)\na += bytearray(b'z')\na += bytes(a)\nprint(a, c is a)\na += array.array('B', [65, 66])\nprint(c)\nd = a.copy()\na.append(33)\nprint(d, a, len(d), len(a))\ne = bytes(a)\na.extend([34])\nprint(e, a)\na[0] = 88\ndel a[1]\nprint(c, c[0], c[-1])\ntry:\n    a += 'no'\nexcept TypeError:\n    print('TypeError', a)\ntry:\n    a += [1, 2]\nexcept TypeError:\n    print('TypeError', len(a))\nr = a.append(1)\ns = a.extend(b'')\nprint(r, s, a[-2:])\nm = memoryview(a)\nprint(m[-1], bytes(m[:3]), bytes(m)[-3:])\nf = bytearray()\nf += b''\nf.extend(())\nprint(repr(f), len(f), f == b'')\n")
```
---
```output
bytearray(b'xy') True
bytearray(b'xyzxyz') True
bytearray(b'xyzxyzAB')
bytearray(b'xyzxyzAB') bytearray(b'xyzxyzAB!') 8 9
b'xyzxyzAB!' bytearray(b'xyzxyzAB!"')
bytearray(b'XzxyzAB!"') 88 34
TypeError bytearray(b'XzxyzAB!"')
TypeError 9
None None bytearray(b'"\x01')
1 b'Xzx' b'!"\x01'
bytearray(b'') 0 True
```

### sums that share a part, an empty side, a key, an array, and a bytearray summed and then grown

```python
(python-run "import array\nx = b'ab'\ny = x + b'cd'\nz = y + b'ef'\nw = y + b'gh'\nprint(z, w, y, x)\nprint(z + w, (z + w).find(b'gh'), len(z + w))\nprint({z: 1}[b'abcdef'], hash(z) == hash(b'abcdef'), z in {b'abcdef'}, sorted([w, z, y]))\nprint(b'' + b'', x + b'', b'' + x, z.decode(), list(y + b'!'))\nprint(bytearray(b'a') + b'b', b'a' + bytearray(b'b'), type(b'a' + bytearray(b'b')).__name__)\nprint(b'ab' + array.array('B', [67]), (z + w).split(b'c'), (y + y).hex(), (x + y).upper())\ng = bytearray(b'12')\nh = g + b'3'\ng.append(52)\nprint(g, h, h + g, bytes(h + g))\n")
```
---
```output
b'abcdef' b'abcdgh' b'abcd' b'ab'
b'abcdefabcdgh' 10 12
1 True True [b'abcd', b'abcdef', b'abcdgh']
b'' b'ab' b'ab' abcdef [97, 98, 99, 100, 33]
bytearray(b'ab') b'ab' bytes
b'abC' [b'ab', b'defab', b'dgh'] 6162636461626364 b'ABABCD'
bytearray(b'124') bytearray(b'123') bytearray(b'123124') b'123124'
```
