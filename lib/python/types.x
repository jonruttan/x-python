; # x-python -- Python on x-lang
;
; ## lib/python/types.x -- Python's values are x TYPES, not labelled pairs
;
; @description Registers Python's container types on the running base, so that
;   printing, indexing, length and iteration are dispatched by the engine
;   rather than by a chain of label tests in the runtime.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; ## WHY THIS IS NOT A CHILD BASE
;
; The first attempt built Python a base of its own with `(Base make)` and
; `base-make-type`, and it reached 190 of 232 specs before stopping dead: a
; child base has no numeric tower, so `(* 2 1.5)` answered 105759989792.  The
; tower's float, rational and bigint types are registered on the base that
; loaded them, and a fresh base is not that base.
;
; `make-type` -- the two-argument prim, ns `type`, member `make` -- registers
; onto the base it is CALLED in.  So Python's types go onto the same running
; base that already carries the tower, and nothing has to be rebuilt.  This is
; how x's own library types do it: x/num/rational.x and x/type/vector.x are the
; models this file follows, down to the handler arity.
;
; ## HANDLER ARITY IS (fn (_ self) ...), AND GETTING IT WRONG SEGFAULTS
;
; Every handler's first parameter is the TYPE and the second is the instance.
; Writing `(fn (self) ...)` binds the type to `self`, and `(first <a type>)` is
; a read of a non-pair -- x-engine-c#16, which is a segfault and not an error.
;
; ## THE PAYLOAD IS A CELL, SO THAT MUTATION IS SHARED
;
; `make-instance` gives an object with one data slot.  Putting the elements
; DIRECTLY in that slot would make `x.append(5)` rebuild-and-return, which is
; the bug the old labelled pair was laid out to avoid.  So the slot holds a cell --
; a pair whose rest is the element list -- and append replaces the rest of that
; cell.  Every reference to the list holds the same instance, the instance
; holds the same cell, so every reference sees the store.

; Fetch the type prims from the catalog (ns `type` is de-registered, R5).
(module python/core)
(import x/core/doors type-make type-by-atom type-push-op type-make-instance type? type-of)
(def make-type type-make)
(def %type-push-op type-push-op)
(def %i-make (prim-ref (lit iter) (lit make)))

; EXHAUSTION RIDES THE STATE, NOT THE VALUE.  A step answers
; (value . next-state) and only a nil PAIR ends the walk -- so a nil VALUE is an
; ordinary element.  That is what makes a list containing None iterable, and it
; is the whole reason these are laid out this way: the first version returned bare
; values and ended on nil, which would have stopped at the first None.  Nothing
; consumed the slot, so nothing caught it.
(def %py-list-step
  (fn (_ st) (if (null? st) () (pair (first st) (rest st)))))

; Iterating a dict yields its KEYS, as in Python.  The state stays the entry
; list; only the yielded value differs.
(def %py-dict-step
  (fn (_ st) (if (null? st) () (pair (first (first st)) (rest st)))))
(def make-instance type-make-instance)

; Forward declaration, the way x/num/rational.x forward-declares its reader.
; runtime.x owns Python's repr -- a string prints as 'a' inside a list and as a
; here at the top level -- and this file is loaded first, so the write handler
; reaches it through a hook rather than a load-order assumption.
(def %py-repr ())

(def %py-list ())

; --- The element cell --------------------------------------------------------

; A float index is a TypeError, so the subscript handler needs to recognise a
; machine float; the type handle compare is the same check runtime.x uses.
;
; The handle is bound in python/runtime-num.x, once the tower is loaded.
; This file loads before it, on the dialect bundle.xon declares, where `1.5`
; is not yet read as a float: taken here, the handle was an integer's, and
; `a[1]` on a list was refused as a float index.  The suite's amalgam has
; the tower from the start and did not show it.
(def %py-t-th-float ())
(def %py-t-float? (fn (_ v) (eq? (type-of v) %py-t-th-float)))

; THE CELL IS (META . ELEMS), AND META IS (TAIL . COUNT).
;   TAIL IS WHAT MAKES APPEND O(1).  An append used to rebuild the whole
; element list, and `l += [x]` copied it too, so a loop of N of either was
; quadratic.  TAIL is the last pair of ELEMS while this list is the only
; holder of that spine, and nil once anything else may hold it.  A grow with
; a TAIL hangs fresh pairs on it in place; a grow without one copies the
; spine first, once, and holds the copy alone.
;   A READER THAT KEEPS THE ELEMENTS DROPS TAIL.  A copy, a slice that
; shares a suffix, a tuple, the right side of `a + b`: each reads through
; python-list-elems, which drops it, so the next grow copies and nothing
; that saw the old spine sees it change.  A loop is the exception: it is
; meant to see the change, so it reads the list itself (%py-live-pull!).  A read that keeps nothing
; (a length, a subscript, a repr, a compare) goes through %py-list-peek and
; leaves TAIL, so it does not cost the append after it a copy.
;   COUNT IS WHAT MAKES len O(1).  len and every subscript counted the whole
; list, so a loop that read either on a growing list was quadratic too.
; COUNT is the length of ELEMS, or nil where it is not known; the first read
; that needs it counts once and keeps it, and every grow, store and delete
; keeps it right.  Sharing the spine leaves it: the elements are the same.
;   A NEW SPINE hangs with %py-list-set!, which drops TAIL and forgets
; COUNT, or with %py-list-set-n!, for a caller that knows how long it is.
(def %py-list-share (fn (_ c) (do (%set-first! (first c) ()) (rest c))))
(def python-list-elems (fn (_ v) (%py-list-share (first (python-native-of v)))))
(def %py-list-peek (fn (_ v) (rest (first (python-native-of v)))))
(def %py-list-set-n!
  (fn (_ v new n)
    (let ((c (first (python-native-of v))))
      (do (%set-first! (first c) ()) (%set-rest! (first c) n) (%set-rest! c new) ()))))
(def %py-list-set! (fn (_ v new) (%py-list-set-n! v new ())))
(def python-list-new (fn (_ elems) (make-instance %py-list (pair (pair () ()) elems))))
; the length, counted the first time something asks for it
(def %py-list-count
  (fn (_ v)
    (let ((c (first (python-native-of v))))
      (let ((n (rest (first c))))
        (if (null? n)
          (let ((k (List length (rest c)))) (do (%set-rest! (first c) k) k))
          n)))))
; fresh pairs for the elements L, as (FIRST . LAST), nil for none
(def %py-spine-hang (fn (_ at x) (let ((p (list x))) (do (%set-rest! at p) p))))
(def %py-spine-link
  (fn (self at l) (if (null? l) at (self (%py-spine-hang at (first l)) (rest l)))))
(def %py-spine-copy
  (fn (_ l)
    (if (null? l) () (let ((h (list (first l)))) (pair h (%py-spine-link h (rest l)))))))
; the cell's last pair, held by the cell alone: copied first when shared
(def %py-list-tail!
  (fn (_ c)
    (match
      ((not (null? (first (first c)))) (first (first c)))
      ((null? (rest c)) ())
      (#t
        (let ((cp (%py-spine-copy (rest c))))
          (do (%set-rest! c (first cp)) (%set-first! (first c) (rest cp)) (rest cp)))))))
; hang the K fresh pairs CP, (FIRST . LAST), on the end of v's elements
(def %py-list-hang!
  (fn (_ v cp k)
    (if (null? cp)
      ()
      (let ((c (first (python-native-of v))))
        (let ((tl (%py-list-tail! c)) (n (rest (first c))))
          (do
            (if (null? tl) (%set-rest! c (first cp)) (%set-rest! tl (first cp)))
            (%set-first! (first c) (rest cp))
            (if (null? n) () (%set-rest! (first c) (+ n k)))
            ()))))))
(def %py-list-push! (fn (_ v x) (let ((p (list x))) (%py-list-hang! v (pair p p) 1))))
(def %py-list-grow!
  (fn (_ v xs) (%py-list-hang! v (%py-spine-copy xs) (List length xs))))
; STORES AND DELETES CHANGE THE SPINE IN PLACE, once this list holds it alone,
; where they used to rebuild it and drop TAIL, so the append after a pop
; copied the whole list.  Dropping the first element only moves ELEMS on,
; which touches no pair, so it needs no copy even when the spine is shared.
; K is in range; the callers check.
; The walk is spelled in match, eq? and int- because the generic `if`, `=`
; and `-` cost ten times the objects a step: about 114 against 11, so a
; pop from the end of a 2,000-element list made a quarter of a million.
(def %py-pair-at
  (fn (self l k) (match ((eq? k 0) l) (#t (self (rest l) (int- k 1))))))
(def %py-list-store!
  (fn (_ v k x)
    (let ((c (first (python-native-of v))))
      (do (%py-list-tail! c) (%set-first! (%py-pair-at (rest c) k) x) ()))))
; A DELETE GIVES ELEMS A NEW FIRST PAIR, so a loop part way through the list
; sees that its place may have moved (%py-live-pull!).  Every other change
; that moves elements already hangs a new ELEMS; a delete past the first
; unlinks in place and would not, so it copies the first pair, which costs
; one pair.  TAIL follows it when the list is one element long.
(def %py-list-new-head!
  (fn (_ c)
    (let ((h (rest c)))
      (if (null? h)
        ()
        (let ((h2 (pair (first h) (rest h))))
          (do
            (%set-rest! c h2)
            (if (same? (first (first c)) h) (%set-first! (first c) h2) ())
            ()))))))
(def %py-list-drop!
  (fn (_ v k)
    (let ((c (first (python-native-of v))))
      (let ((n (%py-list-count v)))
        (if (= k 0)
          (do
            (%set-rest! c (rest (rest c)))
            (if (= n 1) (%set-first! (first c) ()) ())
            (%set-rest! (first c) (- n 1))
            ())
          (do
            (%py-list-tail! c)
            (let ((p (%py-pair-at (rest c) (- k 1))))
              (do
                (%set-rest! p (rest (rest p)))
                (if (= k (- n 1)) (%set-first! (first c) p) ())
                (%set-rest! (first c) (- n 1))
                (%py-list-new-head! c)
                ()))))))))
(def %py-list-is (fn (_ v) (type? v %py-list)))

; --- PY-LIST -----------------------------------------------------------------

(set! %py-list
  (make-type
    "PY-LIST"
    (list
      ; repr, and str() of a list is its repr in Python -- so `display` is not
      ; registered separately and the engine falls back to this for both.
      (pair
        (lit write)
        (fn (_ self)
          (display "[")
          (def go
            (fn (recur l sep)
              (if (not (null? l))
                (do
                  (if sep (display ", "))
                  (%py-repr (first l))
                  (recur (rest l) #t)))))
          (go (rest (first self)) #f)
          (display "]")))
      ; len() reaches this through the runtime's %py-len, which still dispatches
      ; across str and dict; registering it here is what makes the type honest
      ; to anything else that asks.
      (pair (lit length) (fn (_ self) (%py-list-count self)))
      ; SUBSCRIPTING IS A CALL.  x dispatches `(v i)` through a type's `call`
      ; handler, so `lst[0]` needs no runtime function at all -- and negative
      ; indices and IndexError, which are Python and not x, are stated here
      ; once instead of at every subscript site.
      (pair
        (lit call)
        (fn (_ self . args)
          (def l (rest (first self)))
          (def n (%py-list-count self))
          (def i (first args))
          ; `x[1.0]` is a TypeError in Python, not an index -- and without
          ; this check the float silently truncates to a working index, the
          ; wrong-number failure mode again (conformance float/list).
          (if (%py-t-float? i)
            (Err raise (lit type)
              "list indices must be integers or slices, not float" ())
            (do
              (def k (if (< i 0) (+ n i) i))
              (if (if (< k 0) #t (>= k n))
                (Err raise (lit index) "list index out of range" ())
                (List ref k l))))))
      (pair
        (lit iter)
        (fn (_ self) (%i-make %py-list-step (%py-list-share (first self))))))))

; --- PY-DICT -----------------------------------------------------------------
;
; ENTRIES IN INSERTION ORDER, not a hash table.  x/type/dict.x is a
; content-hashed mutable table and would be faster, but Python 3.7+ preserves
; insertion order and the conformance suite compares PRINTED output -- so the
; order is part of the answer, not an implementation detail.  An association
; list keeps it for free; lookup is O(n), which is the right trade at this size.
;
; Each entry is a (key . value) pair, and updating a value mutates THAT pair --
; so the entry list itself only changes when a key is added, and the cell is
; what makes that visible to every reference.

; --- PY-SET ------------------------------------------------------------------
;
; A set is a LIST OF DISTINCT ELEMENTS in insertion order, laid out exactly
; like PY-DICT: a (flag . elements) pair behind the instance, so the cell is what
; makes a mutation visible to every reference.  The flag is the frozen bit --
; a frozenset is the same type with mutation refused and hashing allowed.
;
; INSERTION ORDER IS NOT AN IMPLEMENTATION DETAIL HERE.  CPython's iteration
; order is its hash table's, which for the small non-negative ints the corpus
; uses IS ascending -- and `set(range(N))` then pops 0, 1, 2 ... in order.
; Insertion order reproduces that, and every other case in the corpus sorts
; before printing.  Membership uses Python's equality (python-eq in runtime.x),
; which is why construction lives there: `{False, 0}` is one element.
(def %py-set ())
(def %py-set-frozen? (fn (_ v) (first (first v))))
(def python-set-elems (fn (_ v) (rest (first v))))
(def %py-set-set! (fn (_ v new) (%seq (%set-rest! (first v) new) ())))
(def %py-set-new (fn (_ frozen elems) (make-instance %py-set (pair frozen elems))))
(def python-set-is (fn (_ v) (type? v %py-set)))
(def %py-set-step (fn (_ st) (if (null? st) () (pair (first st) (rest st)))))

(set! %py-set
  (make-type
    "PY-SET"
    (list
      ; an empty one has no braces to print: set() and frozenset()
      (pair
        (lit write)
        (fn (_ self)
          (def frozen (first (first self)))
          (def es (rest (first self)))
          (if (null? es)
            (display (if frozen "frozenset()" "set()"))
            (do
              (display (if frozen "frozenset({" "{"))
              (def go
                (fn (recur l sep)
                  (if (not (null? l))
                    (do
                      (if sep (display ", "))
                      (%py-repr (first l))
                      (recur (rest l) #t)))))
              (go es #f)
              (display (if frozen "})" "}"))))))
      (pair (lit length) (fn (_ self) (python-length (rest (first self)))))
      (pair (lit iter) (fn (_ self) (%i-make %py-set-step (rest (first self))))))))

; --- PY-VIEW -----------------------------------------------------------------
; What d.keys(), d.values() and d.items() answer: a named sequence that
; prints as dict_keys([...]), has a length and a truth, and iterates.  A
; SNAPSHOT rather than CPython's live window -- the corpus prints them and
; lists them, and a live view would need the dict to publish changes.
(def %py-view ())
(def %py-view-py-type (fn (_ v) (first (first v))))
(def %py-view-elems (fn (_ v) (rest (first v))))
(def %py-view-new (fn (_ py-type elems) (make-instance %py-view (pair py-type elems))))
(def %py-view-is (fn (_ v) (type? v %py-view)))
(def %py-view-step (fn (_ st) (if (null? st) () (pair (first st) (rest st)))))
(set! %py-view
  (make-type
    "PY-VIEW"
    (list
      (pair (lit write)
        (fn (_ self)
          (display (first (first self)) "([")
          (def go
            (fn (recur l sep)
              (if (not (null? l))
                (do
                  (if sep (display ", "))
                  (%py-repr (first l))
                  (recur (rest l) #t)))))
          (go (rest (first self)) #f)
          (display "])")))
      (pair (lit length) (fn (_ self) (python-length (rest (first self)))))
      (pair (lit iter) (fn (_ self) (%i-make %py-view-step (rest (first self))))))))

(def %py-dict ())

; Subscripting a dict needs Python's equality -- `1 == 1.0` is true there and
; two different x values here -- and that lives in runtime.x with the rest of
; the operators.  So the `call` handler reaches it through a hook, the same way
; the write handlers reach repr.
(def %py-dict-get ())

; A MODULE'S NAMESPACE IS A DICT TOO, and the head of a dict's record says
; which: () for every dict a program makes, the module's environment for the
; one globals() and __dict__ answer, whose entries are the environment's names,
; read there and written there (python/runtime-flow.x, %py-ns-entries).
(def python-dict-entries
  (fn (_ v)
    (let ((ns (first (first v))))
      (if (null? ns) (rest (first v)) (%py-ns-entries ns)))))
(def %py-dict-set!
  (fn (_ v new)
    (let ((ns (first (first v))))
      (if (null? ns) (%seq (%set-rest! (first v) new) ()) (%py-ns-assign! ns new)))))
(def python-dict-new (fn (_ entries) (make-instance %py-dict (pair () entries))))
(def %py-dict-is (fn (_ v) (type? v %py-dict)))

(set! %py-dict
  (make-type
    "PY-DICT"
    (list
      (pair
        (lit write)
        (fn (_ self)
          (display "{")
          (def go
            (fn (recur es sep)
              (if (not (null? es))
                (do
                  (if sep (display ", "))
                  (%py-repr (first (first es)))
                  (display ": ")
                  (%py-repr (rest (first es)))
                  (recur (rest es) #t)))))
          (go (python-dict-entries self) #f)
          (display "}")))
      (pair (lit length) (fn (_ self) (python-length (python-dict-entries self))))
      (pair
        (lit call)
        (fn (_ self . args) (%py-dict-get self (first args))))
      (pair
        (lit iter)
        (fn (_ self) (%i-make %py-dict-step (python-dict-entries self)))))))

; --- Operators ---------------------------------------------------------------
;
; PUSHED ONTO PYTHON'S OWN TYPES, NEVER ONTO x's.  A type's ops are consulted
; when EITHER operand carries that type, so pushing `*` onto x's str type to
; make `'ab' * 2` work would change what `*` means for every string in the
; process -- the platform's own included.  Python's string operators therefore
; stay in runtime.x behind a `str?` test.  Only PY-LIST and PY-DICT get ops,
; because they are types this bundle invented and nothing else can hold one.
;
; WHAT WAS THERE BEFORE was not "unimplemented", it was WRONG: `[1] + [2]`
; printed 64690751520 and `[1] * 3` printed 96291346800 -- the instance pointer
; read as an integer -- while `[1, 2] == [1, 2]` was False because the compare
; was identity.  A silent wrong number is the failure mode this bundle keeps
; finding, and it is the reason each of these has a spec.

; Set to python-eq by runtime.x: Python's equality is Python's rule, and the
; elementwise compares below have to use it so that nested containers, and
; `1 == 1.0`, come out right.
(def %py-equal ())

(def %py-list-type (type-by-atom %py-list))
(def %py-dict-type (type-by-atom %py-dict))

(def %py-concat
  (fn (self a b) (if (null? a) b (pair (first a) (self (rest a) b)))))

; n <= 0 gives the empty list, as in Python.
(def %py-repeat
  (fn (self l n) (if (<= n 0) () (%py-concat l (self l (- n 1))))))

(def %py-seq-eq
  (fn (self a b)
    (match
      ((null? a) (null? b))
      ((null? b) #f)
      ((%py-equal (first a) (first b)) (self (rest a) (rest b)))
      (#t #f))))

; Lexicographic, as Python compares sequences: the first differing element
; decides, and a proper prefix is the smaller.
(def %py-seq-lt
  (fn (self a b)
    (match
      ((null? a) (not (null? b)))
      ((null? b) #f)
      ((%py-equal (first a) (first b)) (self (rest a) (rest b)))
      (#t (< (first a) (first b))))))

; Multiplying a sequence by a non-number is a TypeError in Python, and the
; guard has to name the cases rather than test for "number": the tower's ints,
; bigints and floats are all different types.
(def %py-not-a-count
  (fn (_ n)
    (if (str? n) #t (if (%py-list-is n) #t (%py-dict-is n)))))

(%type-push-op %py-list-type (lit +)
  (fn (_ a b)
    (if (if (%py-list-is a) (%py-list-is b) #f)
      (python-list-new (%py-concat (rest (first a)) (%py-list-share (first b))))
      (Err raise (lit type) "can only concatenate list to list" ()))))

(%type-push-op %py-list-type (lit *)
  (fn (_ a b)
    (let ((l (if (%py-list-is a) a b))
          (n (if (%py-list-is a) b a)))
      (if (%py-not-a-count n)
        (Err raise (lit type) "can't multiply sequence by non-int" ())
        (python-list-new (%py-repeat (rest (first l)) n))))))

; A list is equal only to a list -- never an error, because Python answers False
; for `[1] == 1` rather than raising.
(%type-push-op %py-list-type (lit =)
  (fn (_ a b)
    (if (if (%py-list-is a) (%py-list-is b) #f)
      (%py-seq-eq (rest (first a)) (rest (first b)))
      #f)))

(%type-push-op %py-list-type (lit <)
  (fn (_ a b)
    (if (if (%py-list-is a) (%py-list-is b) #f)
      (%py-seq-lt (rest (first a)) (rest (first b)))
      (Err raise (lit type) "unorderable types" ()))))

(%type-push-op %py-list-type (lit >)
  (fn (_ a b)
    (if (if (%py-list-is a) (%py-list-is b) #f)
      (%py-seq-lt (rest (first b)) (rest (first a)))
      (Err raise (lit type) "unorderable types" ()))))

; DICT EQUALITY IGNORES ORDER, even though the printed form does not.  Two
; dicts with the same keys and values are equal in Python whatever order they
; were built in, so this walks a's entries and looks each key up in b rather
; than comparing the entry lists pairwise.
(def %py-dfind-in
  (fn (self k es)
    (if (null? es)
      ()
      (if (%py-equal k (first (first es))) (first es) (self k (rest es))))))

(def %py-entries-eq
  (fn (self as bs)
    (if (null? as)
      #t
      (let ((e (%py-dfind-in (first (first as)) bs)))
        (if (null? e)
          #f
          (if (%py-equal (rest (first as)) (rest e)) (self (rest as) bs) #f))))))

(%type-push-op %py-dict-type (lit =)
  (fn (_ a b)
    (if (if (%py-dict-is a) (%py-dict-is b) #f)
      (let ((as (rest (first a))) (bs (rest (first b))))
        (if (= (python-length as) (python-length bs)) (%py-entries-eq as bs) #f))
      #f)))

; --- PY-CLASS and PY-OBJ -----------------------------------------------------
;
; A CLASS IS CALLABLE, AND THAT IS THE WHOLE TRICK.  Python spells construction
; `Foo()`, which is a call, and x dispatches a call on a value through its
; type's `call` handler.  So a class needs no special form in the parser and no
; check at every call site: `Foo()` is the ordinary call path, arriving at the
; handler below.
;
; The class itself is NOT an x class (x/type/class.x).  That layer is for types
; written in x, resolved when the file loads; Python's classes are values built
; at run time from a parsed body, and their method lookup has to follow Python's
; rules rather than x's.  This is the same reasoning that put Python's lists on
; the type system rather than the class system -- one level lower is the level
; that fits.

(def %py-class ())
(def %py-obj ())

; Set by runtime.x: constructing an instance means running __init__, and what
; that means -- bind the object, pass the arguments, ignore the result -- is
; Python's rule, so it lives with the other Python rules.
(def python-instantiate ())

; Set by runtime.x: how an instance renders depends on whether it is an
; exception, which is a Python rule and not a property of the type.
(def %py-obj-write ())
; And __call__: an object called like a function.  runtime.x owns the
; dunder protocol, so the type's call handler reaches it through a hook.
(def %py-obj-call ())
; And a class's text: <class 'Foo'>, unless its metaclass writes a __repr__.
(def %py-class-text
  (fn (_ c) (Str8 append "<class '" (Str8 append (python-class-qualname c) "'>"))))

; A class is (name base methods qualname) and never mutates, so it needs no
; cell.  The QUALNAME is the display form and nothing else: a user class prints
; <class '__main__.Foo'> and a builtin prints <class 'int'>, and that prefix is
; a fact about where the class came from -- the constructor's caller knows it,
; the class itself cannot compute it, so it travels as a slot.
(def python-class-new
  ; THE BASES ARE A LIST, because `class Sub(A, B)` is ordinary Python and the
  ; corpus tests it.  The argument is NORMALIZED rather than changed at every
  ; call site: a single class becomes a one-element list, () stays empty, and a
  ; list passes through -- so the builtin type objects still name their base
  ; the way they always did.
  ;
  ; THE METHOD ALIST IS A CELL, for the reason the list type's is: `C.x = 2`
  ; stores on the CLASS, and every instance and every reference to the class
  ; must see it.  The slot holds the cell, the cell's rest holds the rows, and
  ; a store replaces that rest -- so nothing has to find every holder.
  (fn (_ name base methods qualname)
    (make-instance %py-class
      (list name
        (if (null? base) () (if (%py-class-is base) (list base) base))
        (pair () methods) qualname))))
(def %py-class-is (fn (_ v) (type? v %py-class)))
(def python-class-name (fn (_ c) (first (first c))))
(def %py-class-bases (fn (_ c) (first (rest (first c)))))
; The FIRST base, for the places that walk one chain -- super() reaches the
; next class along, which for single inheritance is the same answer Python's
; MRO gives.
(def %py-class-base
  (fn (_ c) (let ((bs (first (rest (first c))))) (if (null? bs) () (first bs)))))
(def %py-class-methods (fn (_ c) (rest (first (rest (rest (first c)))))))
(def python-class-methods-set!
  (fn (_ c rows) (%seq (%set-rest! (first (rest (rest (first c)))) rows) ())))
(def python-class-qualname (fn (_ c) (List ref 3 (first c))))

; An instance is a cell: first is its class, rest is its attribute alist.  The
; attributes change -- `self.x = 1` is how Python objects get their fields at
; all -- so the alist hangs off a cell that every reference shares.
(def python-obj-new (fn (_ cls) (make-instance %py-obj (pair cls ()))))
(def python-obj-is (fn (_ v) (type? v %py-obj)))
(def python-obj-class (fn (_ o) (first (first o))))
(def python-obj-attrs (fn (_ o) (rest (first o))))
(def python-obj-set-attrs! (fn (_ o a) (%seq (%set-rest! (first o) a) ())))

; SUBCLASSING A BUILTIN: the instance keeps the native value it is a subclass
; OF -- a PY-LIST for `class mylist(list)` -- and every list operation reads it
; through the accessors below.  It is stored as an attribute row under a key no
; Python identifier can spell (a name comes from tok-name, and % is not a name
; character), so the instance record itself does not change and the attributes
; a program writes sit beside it undisturbed.
(def python-obj-native
  ; its own row walk rather than runtime.x's python-alist-find: this module is
  ; loaded first and must not reach forward into the one that imports it.
  (fn (_ o)
    ((fn (go rows)
       (if (null? rows)
         ()
         (if (Str8 =? (first (first rows)) "%native")
           (rest (first rows))
           (go (rest rows)))))
     (rest (first o)))))
(def python-obj-native!
  (fn (_ o v) (python-obj-set-attrs! o (pair (pair "%native" v) (rest (first o))))))
; The value an operation should work on: an ordinary value is itself, and a
; subclass instance is what it wraps.
(def python-native-of
  (fn (_ v) (if (type? v %py-obj) (python-obj-native v) v)))

(set! %py-class
  (make-type
    "PY-CLASS"
    (list
      (pair (lit write)
        (fn (_ self) (display (%py-class-text self))))
      (pair (lit call)
        (fn (_ self . args) (python-instantiate self args))))))

(set! %py-obj
  (make-type
    "PY-OBJ"
    (list
      ; DIVERGENCE, STATED: Python prints `<__main__.Foo object at 0x7f...>`.
      ; The address is the object's identity and is different on every run, so
      ; reproducing it would make every spec that prints an object unassertable.
      ; The name is kept and the address is dropped.
      ; runtime.x replaces this once it can tell an exception from an ordinary
      ; object -- that distinction is Python's, and it lives with Python's rules.
      (pair (lit write)
        (fn (_ self)
          (if (null? %py-obj-write)
            (display "<" (python-class-qualname (first (first self))) " object>")
            (%py-obj-write self))))
      (pair (lit call)
        (fn (_ self . args)
          (if (null? %py-obj-call)
            (Err raise (lit type) "object is not callable" ())
            (%py-obj-call self args)))))))

; --- PY-TUPLE ----------------------------------------------------------------
;
; IMMUTABLE, SO NO CELL.  A list needed a cell because `append` has to be
; visible through every reference to it; a tuple has no operation that changes
; it, so the elements sit directly in the payload and the instance IS the value.
;
; An empty tuple is an instance whose payload is nil -- which is exactly why it
; is a type rather than a bare x list.  `()` and None are different values in
; Python and would be the same nil here.

(def %py-tuple ())

; --- PY-BYTES ----------------------------------------------------------------
; MINIMAL, DELIBERATELY: enough that b'1.2' is a value float() can read and
; print() can show.  The payload is the decoded string; indexing, slicing and
; the bytes methods wait until a conformance case asks for them.
; THE PAYLOAD IS A BYTE LIST, not a string, and python/bytes.x is the whole
; argument for that: a string here ends at its first NUL and a bytes must not.
; python-bytes-new takes the list; %py-bytes-of-str is for the callers that
; start from source text (a literal, a decoded name) and cannot contain one.
; --- PY-STR ------------------------------------------------------------------
; A Python str is a sequence of CODE POINTS, and this carries one: a list of
; ints.  python/str.x is the argument -- the short of it is that a platform
; string ends at its first NUL and counts BYTES, and a Python str does
; neither.
;
; The payload is the list.  There is no cell: a str is immutable, so unlike
; bytearray nothing here has to be visible through a second name.
; THE TYPE IS %py-text, NOT python-str, and the name is load-bearing: python-str is
; already the str() builtin in python/runtime.x, which loads after this file
; and would quietly re-def the type out from under every instance -- which it
; did, until the predicate started answering #f for a value made two lines
; earlier.
(def %py-text ())
(def python-str-new (fn (_ cps) (make-instance %py-text cps)))
(def python-str-is (fn (_ v) (type? v %py-text)))

; A CONCATENATION IS KEPT AS A NODE until something reads it.  `s += c` used to
; copy all of s into the new str, so a loop of N of them made some 16 N^2
; objects, measured at 32 a code point a step: 4,000 steps held 42M objects
; (413K of them live) and passed 4.6 GB, and 8,000 met the 6 GB guard.  Now
; the payload of a sum is a node, (%py-rope-tag . (left . right)) with each
; side the payload of an operand, so a + costs two pairs whatever the lengths,
; and the str is made flat the first time python-str-cps reads it.
;   READING FLATTENS IN PLACE: the node's own pair becomes the head of the
; flat list, so every str and node that shares it now shares the flat list,
; and nothing is flattened twice.  Only a node is ever written -- a code point
; list is shared between strs as tails all over the runtime, and is never
; touched -- and a node is made only by %py-rope-join, below, for a str or a
; bytes.
;   NEITHER SIDE IS FORCED at the +, so building on either end is linear: s +=
; c makes a node over s, and s = c + s a node under it.  The walk keeps the
; nodes it has yet to place on a list, the right one on top, so a node a
; million deep is a list a million long, not a million frames.  Each leaf is
; copied on to the front of what is placed, but the last one is the tail as
; it stands.  Neither side is ever empty: a sum with an empty side is the
; other side's payload, shared.
(def %py-rope-tag (lit py-rope))
(def %py-rope-walk
  (fn (self todo acc)
    (match
      ((eq? todo ()) acc)
      ((eq? (first (first todo)) %py-rope-tag)
        (self (pair (rest (rest (first todo))) (pair (first (rest (first todo))) (rest todo))) acc))
      ((eq? acc ()) (self (rest todo) (first todo)))
      (#t (self (rest todo) (python-rev-onto (python-reverse (first todo)) acc))))))
(def %py-text-flat!
  (fn (_ p)
    (let ((flat (%py-rope-walk (list p) ())))
      (%set-first! p (first flat))
      (%set-rest! p (rest flat))
      p)))
(def %py-text-payload
  (fn (_ p)
    (match
      ((eq? p ()) p)
      ((eq? (first p) %py-rope-tag) (%py-text-flat! p))
      (#t p))))
(def python-str-cps (fn (_ v) (%py-text-payload (first v))))
; the payload of a sum of two payloads, flat or not, sharing either side when
; the other is empty; bytes and bytearray build theirs with it too
(def %py-rope-join
  (fn (_ a b)
    (match
      ((eq? a ()) b)
      ((eq? b ()) a)
      (#t (pair %py-rope-tag (pair a b))))))
(def %py-text-cat (fn (_ a b) (python-str-new (%py-rope-join (first a) (first b)))))
(def python-str-of-x (fn (_ s) (make-instance %py-text (%ps-of-x s))))
(set! %py-text
  (make-type
    "PY-STR"
    (list
      (pair (lit write)
        (fn (_ self) (python-str-display (python-str-cps self))))
      (pair (lit length) (fn (_ self) (python-length (python-str-cps self)))))))

; --- PY-BOUND ----------------------------------------------------------------
; A bound method as a program sees it: the function and the receiver, called
; as one.  The payload is (fn . self).  A direct call reaches the handler
; below, and since x-lang#782 so does `apply`; the runtime's own calls still
; go through %py-apply-any, which reads the pair without the door's type
; lookup and refuses a non-callable in CPython's words.
;
; The runtime's own binding of a dunder stays a closure (%py-bind-method):
; that path is taken on every operator and its result is never a value the
; program holds.
(def %py-bound ())
(def %py-bound-new (fn (_ m obj) (make-instance %py-bound (pair m obj))))
(def %py-bound-is (fn (_ v) (type? v %py-bound)))
(def %py-bound-fn (fn (_ v) (first (first v))))
(def %py-bound-self (fn (_ v) (rest (first v))))
(set! %py-bound
  (make-type
    "PY-BOUND"
    (list
      (pair (lit call)
        (fn (_ self . args) (apply (first (first self)) (pair (rest (first self)) args))))
      (pair (lit write)
        (fn (_ self) (display (%py-bound-repr self)))))))

(def %py-bytes ())
(def python-bytes-new (fn (_ l) (make-instance %py-bytes l)))
(def %py-bytes-of-str (fn (_ s) (make-instance %py-bytes (pb-of-str s))))

; --- PY-BYTEARRAY ------------------------------------------------------------
; bytes' MUTABLE twin, over the SAME payload -- a byte string -- so every
; bytes method is the str method underneath and nothing forks.  (The note
; above %py-bytes-wrap in python/runtime.x is that argument in full: forking
; the payload forks 32 string algorithms permanently.)
;
; What differs is the CELL.  A bytearray is the one value here whose identity
; outlives its contents, so `ba.append(b)` has to be visible through every
; name bound to it; bytes has no such need and pays nothing for this.
(def %py-barr ())
(def %py-barr-new (fn (_ l) (make-instance %py-barr (list l))))
(def %py-barr-of-str (fn (_ s) (make-instance %py-barr (list (pb-of-str s)))))
(def python-barr-is (fn (_ v) (type? v %py-barr)))
(def python-barr-set! (fn (_ v s) (%set-first! (first v) s)))
; GROWING IS A NODE IN THE CELL.  append, extend and += used to copy the whole
; payload on to the front of what they added, so a loop of N of them was
; quadratic: 4,000 one-byte appends took 33 s and made 5.4M objects.  Now the
; cell takes a node over what it held and what is added, which costs two pairs
; whatever the length, and the next read flattens it in place, as a str's sum
; is (above).  The cell is the only thing written; the payload it held is a
; value, and other bytes and bytearrays may be sharing it.
(def python-barr-grow!
  (fn (_ v more) (%set-first! (first v) (%py-rope-join (first (first v)) more))))
(set! %py-barr
  (make-type
    "PY-BYTEARRAY"
    (list
      (pair (lit write)
        (fn (_ self) (display (%py-barr-repr (python-bytes-list self)))))
      (pair (lit length) (fn (_ self) (List length (python-bytes-list self)))))))

; --- PY-DEQUE ----------------------------------------------------------------
; collections.deque: its bound, and its elements behind a cell so every name
; bound to one sees a change.  Declared here with the other values the
; dispatchers test for, so no door asks for one before the test exists;
; python/deque.x holds the operations.
(def %py-dq ())
(def python-dq-new (fn (_ maxlen elems) (make-instance %py-dq (list maxlen elems))))
(def python-dq-is (fn (_ v) (type? v %py-dq)))
(def python-dq-max (fn (_ v) (first (first v))))
(def python-dq-el (fn (_ v) (first (rest (first v)))))
(def python-dq-set! (fn (_ v l) (%seq (%set-first! (rest (first v)) l) ())))
(def python-dq-set-max! (fn (_ v m) (%seq (%set-first! (first v) m) ())))
(set! %py-dq
  (make-type
    "PY-DEQUE"
    (list
      (pair (lit write) (fn (_ self) (display (python-dq-repr self))))
      (pair (lit length) (fn (_ self) (python-length (python-dq-el self)))))))

; python-bytes-is IS THE BYTES-LIKE TEST, and answers for a bytearray too.  That
; is not a shortcut: at every seam it guards -- concatenation, comparison,
; `in`, len, indexing, slicing, iteration, and the argument of a bytes method
; -- Python's rule is about the BUFFER and not about which of the two types
; is holding it.  `b"123" == bytearray(b"123")` is True for exactly this
; reason.  The few places that must tell them apart ask python-bytes-only?: the
; bytes() constructor, which has to answer bytes whatever it was given, and
; the arms that decide a RESULT's type.
(def python-bytes-is
  (fn (_ v) (if (type? v %py-bytes) #t (type? v %py-barr))))
(def python-bytes-only? (fn (_ v) (type? v %py-bytes)))
; THE PAYLOAD AS IT IS HELD, which may be a node (python-barr-grow!, and
; python-add's sum of two bytes): for the arms that only build on it.
(def %py-bytes-payload
  (fn (_ v) (if (type? v %py-barr) (first (first v)) (first v))))
; THE PAYLOAD.  Every byte operation goes through this one, and it is always
; a flat byte list.
(def python-bytes-list (fn (_ v) (%py-text-payload (%py-bytes-payload v))))
; AND THE STRING, for the callers that genuinely need one -- decode, a float
; to read.  It RAISES on a NUL rather than truncating, which is where the
; limit now lives: in the str layer, said at the seam, instead of in every
; constructor that could name a zero byte.
(def python-bytes-str (fn (_ v) (pb->str (python-bytes-list v))))
(set! %py-bytes
  (make-type
    "PY-BYTES"
    (list
      ; runtime.x owns the escape rules (b'\n', \xhh for anything outside
      ; printable ASCII, the quote choice), the same way str's repr does
      (pair (lit write)
        (fn (_ self) (display (%py-bytes-repr (python-bytes-list self)))))
      (pair (lit length) (fn (_ self) (List length (python-bytes-list self)))))))

; --- PY-GEN ------------------------------------------------------------------
; A generator is its body (a closure taking the generator itself, whose
; `yield`s call %py-yield on it), its name, the two continuations that pass
; control back and forth (runtime.x owns the protocol), a status, and the
; cleanup a suspended body still owes -- its own wind stack, which rides here
; across a suspension rather than on the stack of whoever is driving it.
; The state is a mutable list: (body name k-gen k-caller status winds kind).
;
; A KIND is what the same machinery is to the program: a generator, a
; coroutine, the body of an async generator, or one of the awaitables an async
; generator's methods answer.  It is (KIND CLASS-NAME WORDS): the name of its
; class, and what its errors call it.
(def %py-kind-gen (list (lit generator) "generator" "generator"))
(def %py-kind-coro (list (lit coroutine) "coroutine" "coroutine"))
(def %py-kind-agen (list (lit agen) "async_generator" "async generator"))
(def %py-kind-asend (list (lit asend) "async_generator_asend" "__anext__()/asend()"))
(def %py-kind-athrow (list (lit athrow) "async_generator_athrow" "aclose()/athrow()"))
(def %py-kind-anext (list (lit anext) "anext_awaitable" "anext()"))
(def %py-gen ())
(def %py-gen-make
  (fn (_ body name kind)
    (make-instance %py-gen (list body name () () (lit created) () kind))))
(def %py-gen-new (fn (_ body name) (%py-gen-make body name %py-kind-gen)))
(def %py-coro-new (fn (_ body name) (%py-gen-make body name %py-kind-coro)))
(def %py-gen-is (fn (_ v) (type? v %py-gen)))
(def %py-gen-state (fn (_ g) (first g)))
(set! %py-gen
  (make-type
    "PY-GEN"
    (list
      (pair (lit write)
        (fn (_ self)
          (display "<" (first (rest (List ref 6 (first self)))) " object "
            (List ref 1 (first self)) ">"))))))

; --- PY-AGEN -----------------------------------------------------------------
; An async generator is the generator its body runs in and whether one of its
; awaitables is driving it now.  Two things come out of that body: what an
; `await` in it hands the event loop, which passes through as it is, and what
; a `yield` in it hands the program, which is wrapped (%py-ayield) so the
; driver can tell the two apart.
(def %py-agen ())
(def %py-agen-new
  (fn (_ body name)
    (make-instance %py-agen (list (%py-gen-make body name %py-kind-agen) #f))))
(def %py-agen-is (fn (_ v) (type? v %py-agen)))
(def %py-agen-gen (fn (_ a) (first (first a))))
(def %py-agen-busy? (fn (_ a) (first (rest (first a)))))
(def %py-agen-busy! (fn (_ a on) (%set-first! (rest (first a)) on)))
(set! %py-agen
  (make-type
    "PY-AGEN"
    (list
      (pair (lit write)
        (fn (_ self)
          (display "<async_generator object " (List ref 1 (first (%py-agen-gen self))) ">"))))))

; --- PY-ITER -----------------------------------------------------------------
; A builtin iterator -- zip, map, enumerate, filter -- as its step and its
; class.  The step answers the next item, %py-gen-done at a plain end, or
; raises the StopIteration a source ended with (%py-iter-next); reading one
; is a call, where a generator's step switches continuations.
(def %py-it ())
(def %py-it-new (fn (_ step cls) (make-instance %py-it (list step cls))))
(def %py-it-is (fn (_ v) (type? v %py-it)))
(def %py-it-step (fn (_ v) (first (first v))))
(def %py-it-class (fn (_ v) (first (rest (first v)))))
(set! %py-it
  (make-type
    "PY-ITER"
    (list
      (pair (lit write)
        (fn (_ self) (display "<" (python-class-name (%py-it-class self)) " object>"))))))

; --- PY-RANGE ----------------------------------------------------------------
; range(start, stop, step) as its three ints: the length, the items and
; membership are arithmetic on them, and it is read a step at a time.
(def %py-rng ())
(def %py-range-new
  (fn (_ start stop step) (make-instance %py-rng (list start stop step))))
(def %py-range-is (fn (_ v) (type? v %py-rng)))
(def %py-range-start (fn (_ v) (first (first v))))
(def %py-range-stop (fn (_ v) (first (rest (first v)))))
(def %py-range-step (fn (_ v) (first (rest (rest (first v))))))
(set! %py-rng
  (make-type
    "PY-RANGE"
    (list
      (pair (lit write)
        (fn (_ self)
          (display "range(" (%py-range-start self) ", " (%py-range-stop self))
          (if (= (%py-range-step self) 1) () (display ", " (%py-range-step self)))
          (display ")"))))))

(def python-tuple-new (fn (_ elems) (make-instance %py-tuple elems)))
(def python-tuple-is (fn (_ v) (type? v %py-tuple)))
(def python-tuple-elems (fn (_ v) (first v)))

(def %py-tuple-step
  (fn (_ st) (if (null? st) () (pair (first st) (rest st)))))

(set! %py-tuple
  (make-type
    "PY-TUPLE"
    (list
      ; A ONE-ELEMENT TUPLE PRINTS ITS TRAILING COMMA.  `(1,)` is not
      ; decoration: `(1)` is the number 1 in Python, so the comma is the only
      ; thing that makes the value a tuple, and a repr without it would print
      ; something that reads back as a different value.
      (pair
        (lit write)
        (fn (_ self)
          (display "(")
          (def go
            (fn (recur l sep)
              (if (not (null? l))
                (do
                  (if sep (display ", "))
                  (%py-repr (first l))
                  (recur (rest l) #t)))))
          (go (first self) #f)
          ; The trailing comma goes on a ONE-element tuple only.  `rest` is
          ; reached only when the payload is non-nil: (rest ()) on an empty
          ; tuple is a read of a non-pair, which segfaults rather than raising
          ; (x-engine-c#16), and `()` is the commonest tuple there is.
          (if (null? (first self))
            ()
            (if (null? (rest (first self))) (display ",") ()))
          (display ")")))
      (pair (lit length) (fn (_ self) (python-length (first self))))
      (pair
        (lit call)
        (fn (_ self . args)
          (def l (first self))
          (def n (python-length l))
          (def i (first args))
          (def k (if (< i 0) (+ n i) i))
          (if (if (< k 0) #t (>= k n))
            (Err raise (lit index) "tuple index out of range" ())
            (List ref k l))))
      (pair (lit iter) (fn (_ self) (%i-make %py-tuple-step (first self)))))))

(def %py-tuple-type (type-by-atom %py-tuple))

(%type-push-op %py-tuple-type (lit +)
  (fn (_ a b)
    (if (if (python-tuple-is a) (python-tuple-is b) #f)
      (python-tuple-new (%py-concat (first a) (first b)))
      (Err raise (lit type) "can only concatenate tuple to tuple" ()))))

(%type-push-op %py-tuple-type (lit *)
  (fn (_ a b)
    (let ((t (if (python-tuple-is a) a b))
          (n (if (python-tuple-is a) b a)))
      (if (%py-not-a-count n)
        (Err raise (lit type) "can't multiply sequence by non-int" ())
        (python-tuple-new (%py-repeat (first t) n))))))

; A tuple is equal only to a tuple.  `(1, 2) == [1, 2]` is False in Python --
; the sequences are the same and the types are not.
(%type-push-op %py-tuple-type (lit =)
  (fn (_ a b)
    (if (if (python-tuple-is a) (python-tuple-is b) #f)
      (%py-seq-eq (first a) (first b))
      #f)))

(%type-push-op %py-tuple-type (lit <)
  (fn (_ a b)
    (if (if (python-tuple-is a) (python-tuple-is b) #f)
      (%py-seq-lt (first a) (first b))
      (Err raise (lit type) "unorderable types" ()))))

(%type-push-op %py-tuple-type (lit >)
  (fn (_ a b)
    (if (if (python-tuple-is a) (python-tuple-is b) #f)
      (%py-seq-lt (first b) (first a))
      (Err raise (lit type) "unorderable types" ()))))

; --- PY-SUPER ----------------------------------------------------------------
;
; `super()` is a PROXY, not a class and not an instance: it holds the class to
; start looking FROM and the object to bind to.  Attribute lookup on it skips
; the class the method was written in and begins at that class's base, which is
; the whole point -- starting from the INSTANCE's class would find the override
; again and recurse until the machine died.
;
; Immutable, so no cell.

; A DECORATED METHOD IS A DESCRIPTOR, which is Python's own answer:
; staticmethod, classmethod and property are objects that decide what an
; attribute access ANSWERS, and this runtime looks methods up in an alist
; where a raw closure means "bind self".  A dedicated type says which of the
; three a method is without stealing a layout a class attribute might want --
; a labelled pair would collide with a list attribute, since an instance is a
; cell too.
; The payload is (PY-TYPE FN FSET FDEL DOC): FN is the function, a property's
; getter; the last three are a property's setter, deleter and doc, nil
; where it has none.
(def %py-desc ())
(def python-desc-new (fn (_ py-type f) (make-instance %py-desc (list py-type f () () ()))))
(def %py-prop-new
  (fn (_ fget fset fdel doc) (make-instance %py-desc (list (lit property) fget fset fdel doc))))
(def %py-desc-is (fn (_ v) (type? v %py-desc)))
(def %py-desc-py-type (fn (_ d) (first (first d))))
(def %py-desc-fn (fn (_ d) (first (rest (first d)))))
(def %py-desc-fset (fn (_ d) (first (rest (rest (first d))))))
(def %py-desc-fdel (fn (_ d) (first (rest (rest (rest (first d)))))))
(def %py-desc-doc (fn (_ d) (first (rest (rest (rest (rest (first d))))))))
(set! %py-desc
  (make-type
    "PY-DESC"
    (list
      (pair (lit write)
        (fn (_ self) (display "<" (%py-desc-py-type self) " object>"))))))

(def %py-super-t ())

(def %py-super-new
  (fn (_ from obj) (make-instance %py-super-t (pair from obj))))
(def %py-super-is (fn (_ v) (type? v %py-super-t)))
(def %py-super-from (fn (_ v) (first (first v))))
(def %py-super-self (fn (_ v) (rest (first v))))

(set! %py-super-t
  (make-type
    "PY-SUPER"
    (list
      ; Python prints the class the walk starts BELOW and the object it is
      ; bound to: <super: <class 'A'>, <A object>>.  The corpus slices the
      ; first eighteen characters of it, so the layout has to be right and
      ; not merely informative.
      (pair (lit write)
        (fn (_ self)
          (display "<super: <class '" (python-class-name (%py-super-from self)) "'>, <"
            (python-class-name (python-obj-class (%py-super-self self))) " object>>"))))))
