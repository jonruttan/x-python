Strings, the rest of the surface (`python/tokens.x`, `python/runtime.x`):
searching and testing: endswith/startswith with ranges and tuples,
find and its siblings, count, the is-predicates.
Every expectation is a real CPython output.  Split across files because a
string-heavy batch accumulates past the object ceiling in one process.

## string search

### endswith and startswith with ranges

```python
(python-run "print(\"foobar\".endswith(\"bar\"), \"foobar\".endswith(\"baR\"), \"foobar\".endswith(\"bar1\"), \"foobar\".endswith(\"foobar\"), \"foobar\".endswith(\"\"), \"foobar\".endswith(\"foobarbaz\"))\nprint(\"foobar\".endswith(\"bar\", 3), \"foobar\".endswith(\"bar\", 4), \"foobar\".endswith(\"foo\", 0, 3), \"foobar\".endswith(\"foo\", 0, 4), \"foobar\".endswith(\"bar\", 3, 6))\nprint(\"foobar\".startswith(\"foo\"), \"foobar\".startswith(\"foo\", 1), \"foobar\".startswith(\"oob\", 1), \"foobar\".startswith(\"bar\", 3), \"foobar\".startswith(\"bar\", -3), \"foobar\".startswith((\"x\", \"foo\")))")
```
---
```output
True False False True True False
True False True False True
True False True True True True
```

### find and its siblings with ranges, a start past the end

```python
(python-run "print(\"hello\".find(\"l\"), \"hello\".find(\"l\", 3), \"hello\".find(\"z\"), \"hello\".rfind(\"l\"), \"hello\".index(\"e\"), \"hello\".rindex(\"l\"), \"hello\".find(\"l\", 0, 2), \"hello\".find(\"\", 5), \"hello\".find(\"\", 6))\ntry:\n    \"hello\".index(\"z\")\nexcept ValueError:\n    print(\"ValueError\")")
```
---
```output
2 3 -1 3 1 3 -1 5 -1
ValueError
```

### count, including the empty needle

```python
(python-run "print(\"\".count(\"\"), \"\".count(\"a\"), \"a\".count(\"\"), \"aaa\".count(\"aa\"), \"aaa\".count(\"aaaa\"), \"aaaa\".count(\"aa\"), \"abcabc\".count(\"b\", 2))")
```
---
    1 0 2 1 0 2 1

### is predicates and case

```python
(python-run "print(\"\".isspace(), \" \\t\\n\\r\\v\\f\".isspace(), \"a\".isspace(), \"\".isalpha(), \"abcXYZ\".isalpha(), \"ab1\".isalpha(), \"\".isdigit(), \"0123\".isdigit(), \"12a\".isdigit(), \"abc\".isupper(), \"ABC\".isupper(), \"aBc\".islower(), \"abc\".islower(), \"a1\".isalnum(), \"a!\".isalnum())\nprint(\"aBc\".upper(), \"aBc\".lower(), \"hello world\".title(), \"Hello\".swapcase(), \"abc\".capitalize())")
```
---
```output
False True False False True False False True False False True False True True False
ABC abc Hello World hELLO Abc
```

### an empty needle where the bounds name no window, and at the very end

```python
(python-run "s = 'abc'; b = b'abc'; ba = bytearray(b'abc')\nprint(s.count('', 2, 1), s.count('', 5), s.count('', 3), s.count('', -10), s.count('', 1, -5))\nprint(b.count(b'', 2, 1), b.count(b'', 5), ba.count(b'', 4), b.count(b'', 3))\nprint(s.find('', 2, 1), s.rfind('', 2, 1), b.find(b'', 2, 1), b.find(b'', 5), b.rfind(b'', 5), s.find('', 5))\nprint(s.find('', 3), s.rfind('', -1), s.rfind('', 1, 2), s.find('c', -1), b.rfind(b'b', 0, 2))\nprint('ab'.count('ab', 0, 10**30), b'aaaa'.count(b'aa'), 'aaaa'.rfind('aa'), 'xaxa'.index('a', 2))\nprint('abc'.rfind(''), b'abc'.rfind(b''), 'abc'.rindex('', 1, 2), ''.rfind(''), bytearray(b'ab').rfind(b'', 0, 1))\nprint('abcabc'.count('bc', 2), 'abcabc'.count('bc', 1, 5), 'abcabc'.find('c', 3, 5), ba.find(99, 1))\ntry:\n    'abc'.index('', 2, 1)\nexcept ValueError as e:\n    print('ValueError', e)\ntry:\n    'abc'.find(5, 10)\nexcept TypeError:\n    print('TypeError')\n")
```
---
```output
0 0 1 4 0
0 0 0 1
-1 -1 -1 -1 -1 -1
3 3 2 2 1
1 2 2 3
3 3 2 0 1
1 1 -1 2
ValueError substring not found
TypeError
```

### count and find over a long string, which walk it once and copy nothing

```python
(python-run "s = 'ab' * 10000\nprint(len(s), s.count('ab'), s.count('a', 1), s.count('ab', 0, 19999))\nprint(s.find('x'), s.rfind('ab'), s.find('ba', 1000), 'x' in s, s.index('b', 19998))\nb = b'ab' * 10000\nprint(b.count(b'ab'), b.find(b'x'), b.rfind(b'a'), b.count(b'b', 10000))\n")
```
---
```output
20000 10000 9999 9999
-1 19998 1001 False 19999
10000 -1 19998 5000
```
