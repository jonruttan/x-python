Repetition and joining at a size (`python/bytes.x`, `python/runtime-seq.x`):
str, bytes, bytearray, list and tuple times a count, str.join and bytes.join,
and the padding methods, which repeat their fill -- zfill among them.  Each
copy used to go on the END of what was built, copying it again, so
`'a' * 8000` took 32 million pairs and passed the guard.  Every expectation is a real CPython output.

## string repeat

### a long repeat, a long join and a wide pad, each built in one pass

```python
(python-run "s = 'ab' * 10000\nprint(len(s), s[:5], s[-3:])\nt = 'x' * 0 + 'y' * -3 + 3 * 'z'\nprint(repr(t), 'q' * 1)\nb = b'\\x00\\xff' * 8000\nprint(len(b), b[:4], b[-1])\nl = [1, [2]] * 6000\nprint(len(l), l[:3], l[-1] is l[1])\nprint(len((0, 1, 2) * 6000), len(bytearray(b'ab') * 4000))\nj = ','.join(['ab'] * 4000)\nprint(len(j), j[:8], j[-4:])\nprint(len(b'-'.join([b'xyz'] * 4000)), '-'.join(['a', 'b', 'c']), ''.join([]), '/'.join(['only']))\nprint(len(' '.center(12000)), len('x'.ljust(12000, '.')), 'x'.rjust(5, '*'))\n")
```
---
```output
20000 ababa bab
'zzz' q
16000 b'\x00\xff\x00\xff' 255
12000 [1, [2], 1] True
18000 8000
11999 ab,ab,ab b,ab
15999 a-b-c  only
12000 12000 ****x
```

### zfill pads with zeros after a sign, for str, bytes and bytearray

```python
(python-run "print('42'.zfill(5), '-42'.zfill(5), '+7'.zfill(4), '-'.zfill(3), repr(''.zfill(2)), 'abc'.zfill(2), '--1'.zfill(5))\nprint(repr('x'.zfill(True)), repr('x'.zfill(-3)), repr('x'.zfill(False)), len('9'.zfill(5000)))\nclass I(int):\n    pass\nprint('5'.zfill(I(3)), str.zfill('7', 3), ascii('\\xe9'.zfill(3)))\nprint(b'-9'.zfill(4), bytearray(b'+a').zfill(4), b'12'.zfill(1), type(bytearray(b'1').zfill(1)).__name__)\nb = bytearray(b'7')\nprint(b.zfill(3), b)\nfor f in (lambda: 'x'.zfill(2.0), lambda: 'x'.zfill(), lambda: 'x'.zfill('3'), lambda: 'x'.zfill(1, 2), lambda: b'x'.zfill(), lambda: bytearray(b'x').zfill(1, 2), lambda: b'5'.zfill(3.5)):\n    try:\n        f()\n    except TypeError as e:\n        print('TypeError', e)\n")
```
---
```output
00042 -0042 +007 -00 '00' abc -00-1
'x' 'x' 'x' 5000
005 007 '00\xe9'
b'-009' bytearray(b'+00a') b'12' bytearray
bytearray(b'007') bytearray(b'7')
TypeError 'float' object cannot be interpreted as an integer
TypeError str.zfill() takes exactly one argument (0 given)
TypeError 'str' object cannot be interpreted as an integer
TypeError str.zfill() takes exactly one argument (2 given)
TypeError bytes.zfill() takes exactly one argument (0 given)
TypeError bytearray.zfill() takes exactly one argument (2 given)
TypeError 'float' object cannot be interpreted as an integer
```
