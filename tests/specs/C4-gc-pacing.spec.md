# gc pacing

The runtime counts the heap every so many ticks and collects once it passes
a mark (`lib/python/util.x`).  How many ticks it waits between counts is
paced from what the heap grew per tick.  A count that collects paces too:
before it did, the interval it had kept was put back after the collect, so an
interval set while the heap grew slowly stayed long after it grew fast, and
every count overshot the mark by more.  3,000 steps of `l = l + [i]` found
48.5M objects at a count against a mark of 3.4M, and peaked at 2.9 GB.

## pacing

### a count past the mark collects and shortens the interval

The last count is put 40M objects back, so the interval that just ended grew
the heap far faster than the 3M the collect leaves to the new mark.

```python
(do (import python/core %py-gc-every %py-gc-last %py-gc-next %py-gc-check!)
  (let ((n ((prim-ref (lit heap) (lit count)))))
    (do (%set-first! %py-gc-every 1024)
      (%set-first! %py-gc-last (int- n 40000000))
      (%set-first! %py-gc-next 1)
      (%py-gc-check!)
      (write (list (int< (first %py-gc-every) 1024) (int- (first %py-gc-next) (first %py-gc-last))))
      (newline))))
```
---
```output
(#t 3000000)
```

### a count short of the mark grows the interval at most fourfold

```python
(do (import python/core %py-gc-every %py-gc-last %py-gc-next %py-gc-check!)
  (let ((n ((prim-ref (lit heap) (lit count)))))
    (do (%set-first! %py-gc-every 64)
      (%set-first! %py-gc-last (int- n 1000))
      (%set-first! %py-gc-next (int+ n 100000000))
      (%py-gc-check!)
      (write (first %py-gc-every))
      (newline))))
```
---
```output
256
```

### a loop whose every step costs more keeps the interval short

Each step copies the whole list, so a step costs more than the one before.
The interval set during the parse and the first steps was 927 ticks, and it
held to the end; now it follows the steps down.

```python
(do (import python/core %py-gc-every)
  (python-run "l = []\nfor i in range(2000):\n    l = l + [i]\nprint(len(l), l[-1])")
  (write (int< (first %py-gc-every) 256))
  (newline))
```
---
```output
2000 1999
#t
```
