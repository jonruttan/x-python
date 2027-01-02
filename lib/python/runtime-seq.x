; # x-python -- Python on x-lang
;
; ## lib/python/runtime-seq.x -- comparison, lists, dicts and iteration
;
; @description Ordering and equality, the list and dict surfaces, slice assignment
;   and del, the unwinding an escape does on the way out, and the
;   iteration protocol the for loop pulls on.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; A FRAGMENT OF python/runtime.x, NOT A MODULE.  It carries no provide
; and is include-once'd by runtime.x in load order; the %py-* names are
; shared across the whole rather than exported.  runtime.x was one
; 6,062-line file, which the platform's linter could not analyse -- it
; ran 91 seconds and the engine died with no diagnostic at all.

; --- Comparison --------------------------------------------------------------
; Class equality is IDENTITY: the builtin type objects are singletons, so
; `type(1) == type(2)` is eq? on the same object, and two distinct classes are
; never equal whatever their names.  And a string never equals a non-string --
; `1 == 'a'` is False in Python, where handing the pair to x's `=` was an error.
; Bools are ints in every comparison: 0.0 == False and True == 1.0 are both
; True in Python, so bool operands normalize before the numeric compare --
; INLINE, with no helper call and no frame: these run once per dict entry
; on every subscript's linear walk, and a per-call allocation here is a
; batch-memory multiplier the CI host measured the hard way.
; COMPARISON DUNDERS ANSWER RAW VALUES, as Python's do -- an __eq__ that
; returns 123 prints 123.  __eq__ reflects onto __eq__ and falls back to
; identity; the default __ne__ is __eq__ inverted unless that answered
; NotImplemented; < > <= >= reflect onto their mirrors and then refuse.
(module python/core)
(def %py-cmp2
  (fn (_ a b name rname)
    (let ((r1 (%py-side a b name)))
      (if (not (eq? r1 %py-NotImplemented))
        r1
        (%py-side b a rname)))))

(def %py-ne-side
  (fn (_ x y)
    (if (python-obj-is x)
      (let ((m (python-dunder x "__ne__")))
        (if (not (null? m))
          (m y)
          (let ((e (python-dunder x "__eq__")))
            (if (null? e)
              %py-NotImplemented
              (let ((r (e y)))
                (if (eq? r %py-NotImplemented) r (not (%py-truthy r))))))))
      %py-NotImplemented)))

(def python-eq
  (fn (_ a b)
    (match
      ((if (python-obj-is a) #t (python-obj-is b))
        (let ((r (%py-cmp2 a b "__eq__" "__eq__")))
          (if (eq? r %py-NotImplemented) (eq? a b) r)))
      ((if (python-arr-is a) #t (python-arr-is b))
        (if (if (python-arr-is a) (python-arr-is b) #f)
          (python-eq (python-list-new (python-arr-el a)) (python-list-new (python-arr-el b)))
          #f))
      ; a memoryview compares by its elements against any buffer, and equals
      ; nothing else
      ((if (python-mv-is a) #t (python-mv-is b))
        (if (if (python-buffer? a) (python-buffer? b) #f)
          (python-eq (python-list-new (python-mv-in a)) (python-list-new (python-mv-in b)))
          #f))
      ; two slices are equal when their three parts are, and equal nothing else
      ((%py-sl-is a) (%py-sl-eq a b))
      ((%py-sl-is b) #f)
      ((%py-range-is a) (%py-range-eq a b))
      ((%py-range-is b) #f)
      ((if (python-dq-is a) #t (python-dq-is b)) (python-dq-eq a b))
      ((python-str-is a) (if (python-str-is b) (%pb-eq? (python-str-cps a) (python-str-cps b)) #f))
      ((python-str-is b) #f)
      ((python-bytes-is a)
        (if (python-bytes-is b) (%pb-eq? (python-bytes-list a) (python-bytes-list b)) #f))
      ((python-bytes-is b) #f)
      ((if (%py-fn-is a) #t (%py-fn-is b)) (same? a b))
      ; a module equals itself and nothing else
      ((if (%py-mod-is a) #t (%py-mod-is b)) (same? a b))
      ; two bound methods are equal when they bind the same function to equal
      ; receivers, which is Python's rule
      ((%py-bound-is a)
        (if (%py-bound-is b)
          (if (same? (%py-bound-fn a) (%py-bound-fn b))
            (%py-truthy (python-eq (%py-bound-self a) (%py-bound-self b)))
            #f)
          #f))
      ((%py-bound-is b) #f)
      ((python-dict? a)
        (if (python-dict? b) (%py-dict-eq? (python-dict-entries a) (python-dict-entries b)) #f))
      ((python-dict? b) #f)
      ((python-set-is a)
        (if (python-set-is b) (%py-set-eq? (python-set-elems a) (python-set-elems b)) #f))
      ((python-set-is b) #f)
      ((%py-class-is a) (eq? a b))
      ((%py-class-is b) #f)
      ; A NUMBER EQUALS NO OTHER KIND OF VALUE, and the tower's `=` isn't
      ; asked: given a float and None it crashed the engine (2.5 == None).
      ((if (python-num? a) (not (python-num? b)) (python-num? b)) #f)
      ; a BOOL, always: the tower's `=` answers nil for an unequal complex,
      ; and a nil in a printed comparison reads as None
      ((= (if (eq? a #t) 1 (if (eq? a #f) 0 a))
             (if (eq? b #t) 1 (if (eq? b #f) 0 b)))
        #t)
      (#t #f))))
(def %py-ne
  (fn (_ a b)
    (if (if (python-obj-is a) #t (python-obj-is b))
      (let ((r1 (%py-ne-side a b)))
        (if (not (eq? r1 %py-NotImplemented))
          r1
          (let ((r2 (%py-ne-side b a)))
            (if (not (eq? r2 %py-NotImplemented)) r2 (not (eq? a b))))))
      (not (python-eq a b)))))

(def %py-ord-refuse
  (fn (_ op a b)
    (Err raise (lit type)
      (Str8 append (Str8 append "'" op)
        (Str8 append "' not supported between instances of " (%py-type-pair a b)))
      ())))

; Strings order lexicographically by code point; the engine's numeric `<`
; has no answer for them.  Self-recursive at top level -- no closure built
; per comparison.
(def %py-strcmp
  (fn (self a b i)
    (if (>= i (Str8 length a))
      (if (>= i (Str8 length b)) 0 (- 0 1))
      (if (>= i (Str8 length b))
        1
        (let ((ca (python-char-code (%str-ref a i)))
              (cb (python-char-code (%str-ref b i))))
          (if (< ca cb) (- 0 1) (if (> ca cb) 1 (self a b (+ i 1)))))))))

; Complex has no ordering, and the tower's `<` answers #f for it without a
; word -- so the refusal is stated here, on the handle compare that costs
; nothing per call.
(def %py-cmp-refuse
  (fn (_ a b op)
    (if (if (eq? (%py-typeof-prim a) %py-th-complex) #t
          (eq? (%py-typeof-prim b) %py-th-complex))
      (Err raise (lit type)
        (Str8 append (Str8 append "'" op) "' not supported between complex instances") ())
      ())))

; Lists and tuples order LEXICOGRAPHICALLY, element by element, and a prefix
; is less than what extends it -- Python's rule, and the reason sorting a
; list of tuples works at all.
; An array orders like the other sequences, element by element, which is
; what makes <, <=, > and >= answer for one without four arms of their own.
(def %py-seq-of
  (fn (_ v)
    (match
      ((python-list? v) (python-list-elems v))
      ((python-tuple-is v) (python-tuple-elems v))
      ((python-arr-is v) (python-arr-el v))
      ((python-dq-is v) (python-dq-el v))
      (#t ()))))
; only two of the same Python type: a list beside a tuple does not order, as in Python
(def %py-same-seq?
  (fn (_ a b)
    (match
      ((python-list? a) (python-list? b))
      ((python-tuple-is a) (python-tuple-is b))
      ((python-arr-is a) (python-arr-is b))
      ((python-dq-is a) (python-dq-is b))
      (#t #f))))
(def %py-seq-cmp
  (fn (self a b)
    (match
      ((null? a) (if (null? b) 0 (- 0 1)))
      ((null? b) 1)
      ((%py-truthy (python-eq (first a) (first b))) (self (rest a) (rest b)))
      ((%py-truthy (python-lt (first a) (first b))) (- 0 1))
      (#t 1))))

(def python-lt
  (fn (_ a b)
    (match
      ((%py-plain-nums? a b) (< a b))
      ((%py-same-seq? a b)
        (< (%py-seq-cmp (%py-seq-of a) (%py-seq-of b)) 0))
      ; BYTES-LIKE ORDER IS BYTE ORDER, whichever of the two types is
      ; holding the buffer.  Without this arm the pair fell past every test
      ; here to the numeric one and was answered by whatever comparing two
      ; instances does -- which agreed with Python while both sides were
      ; PY-BYTES, and stopped agreeing the moment one was a bytearray.
      ((if (python-bytes-is a) (python-bytes-is b) #f)
        (< (%pb-cmp (python-bytes-list a) (python-bytes-list b)) 0))
      ((if (python-obj-is a) #t (python-obj-is b))
        (let ((r (%py-cmp2 a b "__lt__" "__gt__")))
          (if (eq? r %py-NotImplemented) (%py-ord-refuse "<" a b) r)))
      ; after the instance arm, so a set subclass instance beside a set is
      ; asked through its class
      ((if (python-set-is a) #t (python-set-is b)) (%py-set-cmp a b "<"))
      (#t (%py-lt-num a b)))))
(def %py-lt-num
  (fn (_ a b)
    (%py-cmp-refuse a b "<")
    (match
      ((if (python-str-is a) (python-str-is b) #f)
        (< (%pb-cmp (python-str-cps a) (python-str-cps b)) 0))
      ((%py-nums? a b)
        (< (if (eq? a #t) 1 (if (eq? a #f) 0 a))
           (if (eq? b #t) 1 (if (eq? b #f) 0 b))))
      (#t (%py-ord-refuse "<" a b)))))
(def python-gt
  (fn (_ a b)
    (match
      ((%py-plain-nums? a b) (> a b))
      ((%py-same-seq? a b)
        (> (%py-seq-cmp (%py-seq-of a) (%py-seq-of b)) 0))
      ; BYTES-LIKE ORDER IS BYTE ORDER, whichever of the two types is
      ; holding the buffer.  Without this arm the pair fell past every test
      ; here to the numeric one and was answered by whatever comparing two
      ; instances does -- which agreed with Python while both sides were
      ; PY-BYTES, and stopped agreeing the moment one was a bytearray.
      ((if (python-bytes-is a) (python-bytes-is b) #f)
        (> (%pb-cmp (python-bytes-list a) (python-bytes-list b)) 0))
      ((if (python-obj-is a) #t (python-obj-is b))
        (let ((r (%py-cmp2 a b "__gt__" "__lt__")))
          (if (eq? r %py-NotImplemented) (%py-ord-refuse ">" a b) r)))
      ; after the instance arm, as in python-lt
      ((if (python-set-is a) #t (python-set-is b)) (%py-set-cmp a b ">"))
      (#t (%py-gt-num a b)))))
(def %py-gt-num
  (fn (_ a b)
    (%py-cmp-refuse a b ">")
    (match
      ((if (python-str-is a) (python-str-is b) #f)
        (> (%pb-cmp (python-str-cps a) (python-str-cps b)) 0))
      ((%py-nums? a b)
        (> (if (eq? a #t) 1 (if (eq? a #f) 0 a))
           (if (eq? b #t) 1 (if (eq? b #f) 0 b))))
      (#t (%py-ord-refuse ">" a b)))))
(def python-le
  (fn (_ a b)
    (match
      ((%py-plain-nums? a b) (<= a b))
      ; BYTES-LIKE ORDER IS BYTE ORDER, whichever of the two types is
      ; holding the buffer.  Without this arm the pair fell past every test
      ; here to the numeric one and was answered by whatever comparing two
      ; instances does -- which agreed with Python while both sides were
      ; PY-BYTES, and stopped agreeing the moment one was a bytearray.
      ((if (python-bytes-is a) (python-bytes-is b) #f)
        (<= (%pb-cmp (python-bytes-list a) (python-bytes-list b)) 0))
      ((if (python-obj-is a) #t (python-obj-is b))
        (let ((r (%py-cmp2 a b "__le__" "__ge__")))
          (if (eq? r %py-NotImplemented) (%py-ord-refuse "<=" a b) r)))
      ; after the instance arm, as in python-lt
      ((if (python-set-is a) #t (python-set-is b)) (%py-set-cmp a b "<="))
      ((if (python-str-is a) (python-str-is b) #f) (<= (%pb-cmp (python-str-cps a) (python-str-cps b)) 0))
      (#t (%py-le-rest a b)))))
(def python-ge
  (fn (_ a b)
    (match
      ((%py-plain-nums? a b) (>= a b))
      ; BYTES-LIKE ORDER IS BYTE ORDER, whichever of the two types is
      ; holding the buffer.  Without this arm the pair fell past every test
      ; here to the numeric one and was answered by whatever comparing two
      ; instances does -- which agreed with Python while both sides were
      ; PY-BYTES, and stopped agreeing the moment one was a bytearray.
      ((if (python-bytes-is a) (python-bytes-is b) #f)
        (>= (%pb-cmp (python-bytes-list a) (python-bytes-list b)) 0))
      ((if (python-obj-is a) #t (python-obj-is b))
        (let ((r (%py-cmp2 a b "__ge__" "__le__")))
          (if (eq? r %py-NotImplemented) (%py-ord-refuse ">=" a b) r)))
      ; after the instance arm, as in python-lt
      ((if (python-set-is a) #t (python-set-is b)) (%py-set-cmp a b ">="))
      ((if (python-str-is a) (python-str-is b) #f) (>= (%pb-cmp (python-str-cps a) (python-str-cps b)) 0))
      (#t (%py-ge-rest a b)))))
; the rest of <= and >=: sequences element by element, numbers by value,
; and anything else refused under the operator that was written
(def %py-or-eq-rest
  (fn (_ a b op cmp)
    (%py-cmp-refuse a b op)
    (match
      ((%py-same-seq? a b) (cmp (%py-seq-cmp (%py-seq-of a) (%py-seq-of b)) 0))
      ((%py-nums? a b)
        (cmp (if (eq? a #t) 1 (if (eq? a #f) 0 a))
             (if (eq? b #t) 1 (if (eq? b #f) 0 b))))
      (#t (%py-ord-refuse op a b)))))
(def %py-le-rest (fn (_ a b) (%py-or-eq-rest a b "<=" (fn (_ x y) (<= x y)))))
(def %py-ge-rest (fn (_ a b) (%py-or-eq-rest a b ">=" (fn (_ x y) (>= x y)))))

(python-sweep!)
; --- Lists ------------------------------------------------------------------
;
; LABELLED, not a bare x list.  An empty Python list and None are different
; values, and a bare x list would make both of them nil -- so `print([])` would
; print None.  A list is (py-list . elements): the label distinguishes it
; from every other value this runtime produces, and from nil.
(def %py-mklist (fn (_ . elems) (python-list-new elems)))

; A SUBCLASS OF list IS A list wherever the runtime asks.  The question every
; list operation asks is this one, so teaching it about the wrapper is what
; makes `class mylist(list)` index, slice, grow, compare and print -- the
; accessors in types.x read through to the value the instance carries.
(def python-list?
  (fn (_ v)
    (if (%py-list-is v)
      #t
      (if (python-obj-is v) (%py-list-is (python-obj-native v)) #f))))

; object of type 'zip' has no len()
(def %py-no-len
  (fn (_ v)
    (Err raise (lit type)
      (Str8 append "object of type '"
        (Str8 append (python-class-name (python-type-of v)) "' has no len()"))
      ())))
(def %py-len
  (fn (_ v)
    (match
      ((python-obj-is v)
        (let ((m (python-dunder v "__len__")))
          (if (null? m) (%py-no-len v) (m))))
      ; a class whose metaclass gives it a length, as Enum's does
      ((if (%py-class-is v) (%py-meta-has? v "__len__") #f) ((%py-meta-dunder v "__len__")))
      ((python-arr-is v) (python-length (python-arr-el v)))
      ((python-mv-is v) (python-mv-len v))
      ((python-dq-is v) (python-length (python-dq-el v)))
      ((%py-range-is v) (%py-range-len v))
      ((python-dict? v) (python-length (python-dict-entries v)))
      ((python-tuple-is v) (python-length (python-tuple-elems v)))
      ((python-list? v) (%py-list-count v))
      ((python-set-is v) (python-length (python-set-elems v)))
      ((%py-view-is v) (python-length (%py-view-elems v)))
      ((python-str-is v) (pb-len (python-str-cps v)))
      ((python-bytes-is v) (pb-len (python-bytes-list v)))
      ; none of Python's own: another lang's container, by its protocol
      (#t (%py-foreign-len v)))))

; NEGATIVE INDICES COUNT FROM THE END, which is Python and not x.  -1 is the
; last element, and an index past either end raises IndexError rather than
; returning nil -- a silent nil would propagate into arithmetic and surface far
; from the subscript that produced it.
; A SEQUENCE'S INDEX IS AN INTEGER, and a bool is one: True indexes 1, as in
; Python.  Anything else is refused in the sequence's own words -- CPython says
; "string indices" for a str and "byte indices" for bytes, and names the rest.
; What an object's __index__ answers, or the value itself: an int subclass's
; instance, or any class with __index__, stands wherever an int index does.
(def %py-index-of
  (fn (_ v)
    (if (python-obj-is v)
      (let ((m (python-dunder v "__index__")))
        (if (null? m) v (python-boolnorm (m))))
      v)))
(def %py-seq-index
  (fn (_ i what)
    (let ((k (python-boolnorm (%py-index-of i))))
      (if (eq? (python-num-py-type k) (lit int))
        k
        (Err raise (lit type)
          (%py-seq-index-refusal what (python-class-name (python-type-of i))) ())))))
(def %py-seq-index-refusal
  (fn (_ what t)
    (match
      ((Str8 =? what "str")
        (Str8 append "string indices must be integers, not '" (Str8 append t "'")))
      ((Str8 =? what "bytes")
        (Str8 append "byte indices must be integers or slices, not " t))
      (#t (Str8 append what (Str8 append " indices must be integers or slices, not " t))))))

(def %py-index
  (fn (_ v i)
    (match
      ((python-obj-is v)
        (let ((m (python-dunder v "__getitem__")))
          (if (null? m) (Err raise (lit type) "object is not subscriptable" ()) (m i))))
      ; C[k] on a class whose metaclass defines __getitem__, as Enum's does
      ((if (%py-class-is v) (%py-meta-has? v "__getitem__") #f) ((%py-meta-dunder v "__getitem__") i))
      ; a slice object indexes as the subscript it stands for, s[slice(1, 2)]
      ; as s[1:2]
      ((%py-sl-is i) (%py-slice v (%py-sl-start i) (%py-sl-stop i) (%py-sl-step i)))
      ((%py-range-is v) (%py-range-at v i))
      ((python-arr-is v) (python-arr-at v i))
      ((python-mv-is v) (python-mv-at v i))
      ((python-dq-is v) (python-dq-at v i))
      ((python-str-is v)
        (let ((l (python-str-cps v)) (j (%py-seq-index i "str")))
          (let ((n (pb-len l)))
            (let ((k (if (< j 0) (+ n j) j)))
              (if (if (< k 0) #t (>= k n))
                (Err raise (lit index) "string index out of range" ())
                (python-str-new (list (%pb-ref l k))))))))
      ; a bytes index is the byte's value, an int
      ((python-bytes-is v)
        (let ((l (python-bytes-list v))
              (j (%py-seq-index i (if (python-barr-is v) "bytearray" "bytes"))))
          (let ((n (pb-len l)))
            (let ((k (if (< j 0) (+ n j) j)))
              (if (if (< k 0) #t (>= k n))
                (Err raise (lit index) "index out of range" ())
                (%pb-ref l k))))))
      ; Subscripting a tuple and a dict are calls too -- see the list branch.
      ((python-tuple-is v) (v (%py-seq-index i "tuple")))
      ((python-dict? v) (v i))
      ; none of Python's own: another lang's container, by its protocol
      ((not (python-list? v)) (%py-foreign-index v i))
      ; SUBSCRIPTING A LIST IS A CALL.  x dispatches `(v i)` through the type's
      ; `call` handler, so negative indices and IndexError are stated once in
      ; python/types.x rather than copied here.
      (#t (v (%py-seq-index i "list"))))))

; Store into a list at an index.  Rebuilds the element list and hangs it back on
; the SAME label pair, so every reference sees the store -- the identity argument
; that made append work.
(def python-set-nth
  (fn (self lst k v)
    (if (= k 0)
      (pair v (rest lst))
      (pair (first lst) (self (rest lst) (- k 1) v)))))

; --- bytearray stores --------------------------------------------------------
;
; A bytearray changes in place by subscript -- an item, a slice, a deletion --
; and all three are one splice: the bytes from lo up to hi are replaced, and the
; new list hangs on the same cell, so every name bound to the bytearray sees it.
; A value is converted before the store, so a refused one leaves the bytearray
; as it was.
(def %py-barr-splice!
  (fn (_ b lo hi with)
    (let ((l (python-bytes-list b)))
      (%seq (python-barr-set! b (%pb-cat (%pb-take lo l ()) (%pb-cat with (%pb-drop hi l))))
            ()))))

; the position an index names, counted from the end when negative
(def %py-barr-slot
  (fn (_ b i)
    (let ((n (pb-len (python-bytes-list b))) (k (python-boolnorm i)))
      (let ((j (if (< k 0) (+ n k) k)))
        (if (if (< j 0) #t (>= j n))
          (Err raise (lit index) "bytearray index out of range" ())
          j)))))

(def %py-barr-put!
  (fn (_ b i v)
    (let ((c (python-bytes-of-codes (list v) ())))
      (let ((j (%py-barr-slot b i)))
        (%py-barr-splice! b j (+ j 1) c)))))

(def %py-barr-del!
  (fn (_ b i)
    (let ((j (%py-barr-slot b i)))
      (%py-barr-splice! b j (+ j 1) ()))))

; What `b[lo:hi] = v` takes: bytes, a bytearray, or an iterable of ints in
; range.  A str or a number is refused rather than iterated.
(def %py-barr-bytes-in
  (fn (_ v)
    (match
      ((null? v)
        (Err raise (lit type) "cannot convert 'NoneType' object to bytearray" ()))
      ((if (python-str-is v) #t (not (null? (python-num-py-type (python-boolnorm v)))))
        (Err raise (lit type)
          "can assign only bytes, buffers, or iterables of ints in range(0, 256)" ()))
      ; a memoryview is a buffer, and its elements are what it assigns
      ((python-mv-is v) (python-bytes-of-codes (python-mv-elems v) ()))
      (#t (%py-barr-bytes-of v)))))

(python-sweep!)
; --- del and slice assignment ------------------------------------------------
(def %py-delindex
  (fn (_ v i)
    ; __delitem__ was the one of the three item methods nothing dispatched:
    ; __getitem__ and __setitem__ were already here, so `del c[k]` on a class
    ; that defines it raised as though the class had said nothing.
    (match
      ((python-obj-is v)
        (let ((m (python-dunder v "__delitem__")))
          (if (null? m)
            (Err raise (lit type) "object does not support item deletion" ())
            (m i))))
      ((python-barr-is v) (%py-barr-del! v (%py-seq-index i "bytearray")))
      ((python-dict? v) (%py-ddel v i))
      ((python-list? v) ((%py-list-attr v "__delitem__") (%py-seq-index i "list")))
      ((python-dq-is v) (python-dq-del! v i))
      (#t (%py-foreign-delindex v i)))))
; the indices a slice selects, as (lo . hi) on a step of 1; a stop before the
; start selects nothing, at the start
(def python-slice-span
  (fn (_ n start stop step)
    (if (if (null? step) #f (not (= (python-boolnorm step) 1)))
      (Err raise (lit value) "only a step of 1 is supported here" ())
      (let ((lo (python-list-clamp n start 0)))
        (let ((hi (python-list-clamp n stop n)))
          (pair lo (if (< hi lo) lo hi)))))))
(def %py-setslice
  (fn (_ v start stop step new)
    (match
      ; a class takes the slice itself, as it does on the way in
      ((if (python-obj-is v)
         (%py-user-fn? (%py-method-find (python-obj-class v) "__setitem__"))
         #f)
        ((python-dunder v "__setitem__") (%py-sl-new start stop step) new))
      ; a builtin's subclass stores into the value it carries, as it reads from
      ; it, unless its class writes a __setitem__ of its own
      ((if (python-obj-is v) (not (null? (python-obj-native v))) #f)
        (%py-setslice (python-obj-native v) start stop step new))
      ((python-mv-is v) (python-mv-setslice! v start stop step new))
      ; a dict's subscript is a key, and a slice is one
      ((python-dict? v) (%py-dset v (%py-sl-new start stop step) new))
      ((python-barr-is v)
        (let ((sp (python-slice-span (pb-len (python-bytes-list v)) start stop step)))
          (%py-barr-splice! v (first sp) (rest sp) (%py-barr-bytes-in new))))
      ((not (python-list? v))
        (Err raise (lit type) "object does not support slice assignment" ()))
      (#t
        (let ((els (python-list-elems v)))
          (let ((sp (python-slice-span (python-length els) start stop step)))
            (%py-list-set! v
              (python-list-cat (python-take (first sp) els)
                (python-list-cat (python-iter-elems new) (python-drop els (rest sp)))))))))))
; `del a[1:2]` is __delitem__ on a class and an empty splice on a sequence.
(def %py-delslice
  (fn (_ v start stop step)
    (if (if (python-obj-is v)
          (%py-user-fn? (%py-method-find (python-obj-class v) "__delitem__"))
          #f)
      ((python-dunder v "__delitem__") (%py-sl-new start stop step))
      (%py-setslice v start stop step (python-list-new ())))))

(def %py-setindex
  (fn (_ obj i v)
    (match
      ((python-obj-is obj)
        (let ((m (python-dunder obj "__setitem__")))
          (if (null? m)
            (Err raise (lit type) "object does not support item assignment" ())
            (m i v))))
      ((python-barr-is obj) (%py-barr-put! obj (%py-seq-index i "bytearray") v))
      ((python-arr-is obj) (python-arr-put! obj i v))
      ((python-mv-is obj) (python-mv-put! obj i v))
      ((python-dq-is obj) (python-dq-put! obj i v))
      ((python-dict? obj) (%py-dset obj i v))
      ((not (python-list? obj)) (%py-foreign-setindex obj i v))
      (#t
        (let ((n (%py-list-count obj)) (j (%py-seq-index i "list")))
          (let ((k (if (< j 0) (+ n j) j)))
            (if (if (< k 0) #t (>= k n))
              (Err raise (lit index) "list assignment index out of range" ())
              (%py-list-store! obj k v))))))))

; The escape continuation a `return` invokes.  Fetched rather than assumed
; global, the way every other prim in this bundle is reached.
(def %py-callcc (prim-ref (lit ctrl) (lit call/cc)))

; --- Unwinding on the way out ------------------------------------------------
;
; `return`, `break` and `continue` escape through that continuation, and the
; engine's call/cc restores the C stack straight past any `guard` standing
; between the jump and its binder.  So a `finally` -- and a `with`'s __exit__ --
; between the two never ran: the cleanup was owed and the escape walked out
; without paying it.
;
; A WIND STACK settles the debt.  A block that owes cleanup pushes a thunk for
; the duration of its body and drops it again on the way out; an escape runs
; everything the jump is about to skip, innermost first, before it jumps.
;
; This follows x-r5rs's dynamic-wind (r5rs/scm/control.scm) over this same
; stack-copying call/cc, with the two differences Python asks for:
;
;   * ESCAPES ONLY TRAVEL OUTWARD.  `return`, `break` and `continue` are
;     one-shot and never re-entered, so the stack an escape was captured with
;     is always a tail of the one it is invoked with -- there is an exit walk
;     and no matching enter walk.
;
;   * A `yield` IS A SUSPENSION, NOT AN EXIT.  Python does not run a finally
;     when a generator yields through one; it runs it when the body is resumed
;     and leaves the block for good.  So generators keep the RAW call/cc and
;     swap the whole stack at the boundary (%py-gen-resume), which leaves a
;     suspended body's cleanup owed rather than paying it early.
;
; The stack is a cell holding a list of thunks, innermost first.  It is O(the
; nesting depth of blocks owing cleanup), never O(iterations): a loop pushes
; and drops the same one entry each time round.
(def %py-winds (pair () ()))

; The pushed node IS the token to drop it by -- dropping restores exactly what
; was underneath, so an unbalanced push in between cannot strand the stack.
(def %py-wind-push!
  (fn (_ after)
    (%seq (%set-first! %py-winds (pair after (first %py-winds)))
      (first %py-winds))))

(def %py-wind-drop! (fn (_ node) (%seq (%set-first! %py-winds (rest node)) ())))

; Run what the jump would skip, back down to the stack the escape was captured
; with.  Each entry is dropped BEFORE its thunk runs, so a cleanup that escapes
; again -- a `return` inside a `finally` -- cannot meet itself coming back.
(def %py-wind-unwind!
  (fn (self target)
    (let ((cur (first %py-winds)))
      (match
        ((same? cur target) ())
        ; the target is not below us: nothing sane left to run, so restore the
        ; stack rather than paying debts that are not ours
        ((null? cur) (%seq (%set-first! %py-winds target) ()))
        (#t
          (%seq (%set-first! %py-winds (rest cur))
            (%seq ((first cur)) (self target))))))))

; call/cc for an escape: the continuation it hands the body settles the wind
; stack back to what it was here before it jumps.
(def %py-escape
  (fn (_ body)
    (let ((saved (first %py-winds)))
      (%py-callcc
        (fn (_ k)
          (body (fn (_ v) (%seq (%py-wind-unwind! saved) (k v)))))))))

(python-sweep!)
; --- Iteration ---------------------------------------------------------------
;
; The elements a `for` walks.  A list gives its own; a string gives its
; characters, because Python iterates a string by character and several
; conformance programs depend on it.
(def %py-str-chars
  (fn (self v i n)
    (if (>= i n) () (pair (Str8 sub i 1 v) (self v (+ i 1) n)))))

; WHAT __iter__ ANSWERED, as a list of items.  An instance that is not an
; iterator is the error Python names; anything else is iterated as it stands.
; Both iteration doors read the ANSWER through this, because asking the object
; for __iter__ a second time runs it a second time -- which for a stream is a
; second read, and for any object is a side effect the program wrote once.
(def %py-iter-answer
  (fn (_ it)
    (if (python-obj-is it)
      (Err raise (lit type) "iter() returned non-iterator" ())
      (python-iter-elems it))))

; THE OLD SEQUENCE PROTOCOL: an object with __getitem__ and no __iter__ is read
; at 0, 1, 2, ... and ends where __getitem__ raises IndexError or StopIteration.
; Read lazily, as CPython reads it: a thunk answering the next item or
; %py-gen-done, which is what a cursor source holds (%py-iter-open).
(def %py-getitem-steps
  (fn (_ gi)
    (def at (pair 0 ()))
    (fn (_)
      (guard (e (if (if (%py-exc-match e %py-exc-IndexError) #t
                      (%py-exc-match e %py-exc-StopIteration))
                  %py-gen-done
                  (error e)))
        (%py-step-at! at (gi (first at)))))))
(def %py-step-at! (fn (_ at v) (%seq (%set-first! at (+ (first at) 1)) v)))
(def %py-steps-drain
  (fn (self nx acc)
    (let ((v (nx)))
      (if (same? v %py-gen-done) (python-reverse acc) (self nx (pair v acc))))))
; 'int' object is not iterable
(def %py-not-iterable
  (fn (_ v)
    (Str8 append "'"
      (Str8 append (python-class-name (python-type-of v)) "' object is not iterable"))))

; AN OBJECT ITERATES BY ITS PROTOCOL: __iter__ hands back an iterator whose
; __next__ is called until it raises StopIteration -- materialized here into
; the element list every consumer already walks.  Without __iter__, the old
; sequence protocol (%py-getitem-steps).
; `who` is python-iter-elems' door, carried one hop further: an object with
; neither dunder refuses in the caller's words too.
(def %py-obj-elems
  (fn (_ v . who)
    (let ((it-m (python-dunder v "__iter__")))
      (if (not (null? it-m))
        (let ((it (it-m)))
          (let ((nx (if (python-obj-is it) (python-dunder it "__next__") ())))
            (if (null? nx)
              (%py-iter-answer it)
              (do
                (def go
                  (fn (self acc)
                    (let ((r (guard (e (if (%py-exc-match e %py-exc-StopIteration)
                                            %py-NotImplemented
                                            (error e)))
                                (nx))))
                      (if (eq? r %py-NotImplemented)
                        (python-reverse acc)
                        (self (pair r acc))))))
                (go ())))))
        (let ((gi (python-dunder v "__getitem__")))
          (if (null? gi)
            (Err raise (lit type) (if (null? who) (%py-not-iterable v) (first who)) ())
            (%py-steps-drain (%py-getitem-steps gi) ())))))))

(def python-iter-elems
  (fn (_ v . who)
    (match
      ((python-obj-is v)
        (if (null? who) (%py-obj-elems v) (%py-obj-elems v (first who))))
      ; a class whose metaclass makes it iterable, as Enum's does
      ((if (%py-class-is v) (%py-meta-has? v "__iter__") #f) (%py-iter-answer ((%py-meta-dunder v "__iter__"))))
      ((python-io-is v) (python-io-drain! v))
      ((python-arr-is v) (python-arr-el v))
      ((python-mv-is v) (python-mv-elems v))
      ((python-dq-is v) (python-dq-el v))
      ((%py-range-is v) (%py-range-elems v))
      ; Iterating a dict yields its KEYS, as in Python.
      ((python-dict? v) (%py-dkeys (python-dict-entries v)))
      ((python-tuple-is v) (python-tuple-elems v))
      ((python-list? v) (python-list-elems v))
      ((python-set-is v) (python-set-elems v))
      ((%py-view-is v) (%py-view-elems v))
      ((python-str-is v) (%py-str-chars-of (python-str-cps v) ()))
      ; iterating bytes yields ints
      ((python-bytes-is v)
        (python-bytes-list v))
      ; a generator runs to its end; every consumer here wants the whole list
      ((%py-gen-is v) (%py-gen-drain (%py-gen-iterable! v) ()))
      ((%py-it-is v) (%py-steps-drain (fn (_) (%py-iter-pull! v)) ()))
      ; A CALLER MAY NAME ITSELF IN THE REFUSAL.  "'int' object is not
      ; iterable" says nothing about what was being attempted; `','.join(5)`
      ; wants to talk about join.  Taken as a trailing argument so that the
      ; thirty-odd existing call sites stay exactly as they are -- one
      ; implementation with a door, not a copy per caller.
      ; Last, a container of another lang, by its protocol; the refusal is
      ; for a value nobody answers for.
      (#t (%py-foreign-elems v who)))))

; range(stop) / range(start, stop) / range(start, stop, step) is a PY-RANGE
; (types.x): its three ints.  The length, an item and membership are
; arithmetic on them, so range(1 << 32) costs what range(3) does, and a loop
; reads it a step at a time (%py-range-iter).  A zero step is refused.

; the items from i up to stop, as a list, for a caller that takes them all
(def %py-range-build
  (fn (self i stop step acc)
    (if (if (> step 0) (>= i stop) (<= i stop))
      (python-reverse acc)
      (self (+ i step) stop step (pair i acc)))))

; A range argument is an int -- a bool as the int it is, a subclass of int as
; the int it carries -- and anything else is refused in CPython's words.
(def %py-range-int
  (fn (_ v)
    (let ((n (python-boolnorm v)))
      (let ((k (if (python-obj-is n) (python-obj-native n) n)))
        (if (if (null? k) #f (eq? (python-num-py-type k) (lit int)))
          k
          (Err raise (lit type)
            (Str8 append (Str8 append "'" (python-class-name (python-type-of v)))
              "' object cannot be interpreted as an integer")
            ()))))))
(def %py-range-ints
  (fn (self l) (if (null? l) () (pair (%py-range-int (first l)) (self (rest l))))))
(def %py-range
  (fn (_ . args0)
    (def args (%py-range-ints args0))
    (def n (python-length args))
    (match
      ((= n 0) (Err raise (lit type) "range expected at least 1 argument, got 0" ()))
      ((> n 3)
        (Err raise (lit type)
          (Str8 append "range expected at most 3 arguments, got " (%number->str n))
          ()))
      (#t ()))
    (if (null? args)
      ()
      (let ((start (if (null? (rest args)) 0 (first args)))
            (stop  (if (null? (rest args)) (first args) (first (rest args))))
            (step  (if (null? (rest args)) 1
                     (if (null? (rest (rest args))) 1
                       (first (rest (rest args)))))))
        (if (= step 0)
          (Err raise (lit value) "range() arg 3 must not be zero" ())
          (%py-range-new start stop step))))))

; How many items: the distance over the step, rounded up, or none when the
; step walks away from stop.
(def %py-range-length
  (fn (_ r)
    (def start (%py-range-start r))
    (def stop (%py-range-stop r))
    (def step (%py-range-step r))
    (match
      ((= step 1) (if (< start stop) (- stop start) 0))
      ((> step 0) (if (< start stop) (Num quotient (+ (- stop start) (- step 1)) step) 0))
      ((> start stop) (Num quotient (- (- start stop) (+ step 1)) (- 0 step)))
      (#t 0))))

; len(r): the length, which may pass the machine word, and len() refuses one
; that does, as CPython does
(def %py-range-len
  (fn (_ r)
    (def n (%py-range-length r))
    (if (if (eq? (%py-typeof-prim n) %py-th-big) (> n %py-index-max) #f)
      (Err raise (lit overflow) "Python int too large to convert to C ssize_t" ())
      n)))

; r[i], counted from the end when negative and refused past either end
(def %py-range-at
  (fn (_ r i)
    (def n (%py-range-length r))
    (def j (%py-seq-index i "range"))
    (def k (if (< j 0) (+ n j) j))
    (if (if (< k 0) #t (>= k n))
      (Err raise (lit index) "range object index out of range" ())
      (+ (%py-range-start r) (* k (%py-range-step r))))))

; r[a:b:c] is a range: the slice resolved against the length, as
; slice.indices resolves it, then carried through start and step
(def %py-range-slice
  (fn (_ r start stop st)
    (def b (%py-sl-bounds (%py-range-length r) start stop st))
    (def r0 (%py-range-start r))
    (def rs (%py-range-step r))
    (%py-range-new (+ r0 (* (first b) rs)) (+ r0 (* (rest b) rs)) (* rs st))))

; Is the int k one of r's items: inside the bounds, on a step
(def %py-range-holds?
  (fn (_ r k)
    (def start (%py-range-start r))
    (def step (%py-range-step r))
    (match
      ((> step 0)
        (if (if (<= start k) (< k (%py-range-stop r)) #f)
          (if (= step 1) #t (= (Num modulo (- k start) step) 0))
          #f))
      ((if (>= start k) (> k (%py-range-stop r)) #f)
        (= (Num modulo (- start k) (- 0 step)) 0))
      (#t #f))))

; x in r: an int (or a bool) is placed by arithmetic, as CPython places it;
; anything else is compared with each item in turn
(def %py-range-has?
  (fn (_ r x)
    (def k (python-boolnorm x))
    (if (eq? (python-num-py-type k) (lit int))
      (%py-range-holds? r k)
      (%py-in-pull x (%py-range-iter r)))))

; r.count(x) and r.index(x), placed the same way
(def %py-range-count
  (fn (_ r x)
    (def k (python-boolnorm x))
    (if (eq? (python-num-py-type k) (lit int))
      (if (%py-range-holds? r k) 1 0)
      (%py-range-tally x (%py-range-iter r) 0))))
(def %py-range-tally
  (fn (self x src n)
    (def v (%py-iter-pull! src))
    (match
      ((same? v %py-gen-done) n)
      ((%py-truthy (python-eq x v)) (self x src (+ n 1)))
      (#t (self x src n)))))
(def %py-range-index
  (fn (_ r x)
    (def k (python-boolnorm x))
    (match
      ((not (eq? (python-num-py-type k) (lit int))) (%py-range-find x (%py-range-iter r) 0))
      ((%py-range-holds? r k)
        (Num quotient (- k (%py-range-start r)) (%py-range-step r)))
      (#t (Err raise (lit value) "range.index(x): x not in range" ())))))
(def %py-range-find
  (fn (self x src i)
    (def v (%py-iter-pull! src))
    (match
      ((same? v %py-gen-done)
        (Err raise (lit value) "sequence.index(x): x not in sequence" ()))
      ((%py-truthy (python-eq x v)) i)
      (#t (self x src (+ i 1))))))

(python-sweep!)
; Two ranges are equal when they hold the same items: the same length, then
; the same start past an empty one, then the same step past a single item.
(def %py-range-eq
  (fn (_ a b)
    (if (%py-range-is b)
      (let ((n (%py-range-length a)))
        (match
          ((not (= n (%py-range-length b))) #f)
          ((= n 0) #t)
          ((not (= (%py-range-start a) (%py-range-start b))) #f)
          ((= n 1) #t)
          (#t (= (%py-range-step a) (%py-range-step b)))))
      #f)))

; hash(r), alike for equal ranges: the length, and the start and step only
; as far as they decide the items, as CPython hashes one
(def %py-range-hash
  (fn (_ r)
    (def n (%py-range-length r))
    (%py-hash
      (python-tuple-new
        (match
          ((= n 0) (list 0 () ()))
          ((= n 1) (list 1 (%py-range-start r) ()))
          (#t (list n (%py-range-start r) (%py-range-step r))))))))

; iter(r): a range_iterator, a step reading the next value from a cell
(def %py-range-iter
  (fn (_ r)
    (def at (list (%py-range-start r)))
    (def stop (%py-range-stop r))
    (def step (%py-range-step r))
    (%py-it-new
      (if (> step 0)
        (fn (_)
          (def v (first at))
          (if (< v stop) (%seq (%set-first! at (+ v step)) v) %py-gen-done))
        (fn (_)
          (def v (first at))
          (if (> v stop) (%seq (%set-first! at (+ v step)) v) %py-gen-done)))
      %py-cls-range-iterator)))

; reversed(r): the same items from the last back
(def %py-range-reversed
  (fn (_ r)
    (def n (%py-range-length r))
    (def step (%py-range-step r))
    (def last (+ (%py-range-start r) (* (- n 1) step)))
    (%py-range-iter (%py-range-new last (- last (* n step)) (- 0 step)))))

; r's items as a list, for a caller that takes them all
(def %py-range-elems
  (fn (_ r)
    (%py-range-build (%py-range-start r) (%py-range-stop r) (%py-range-step r) ())))

(def %py-range-attr
  (fn (_ r name)
    (match
      ((Str8 =? name "start") (%py-range-start r))
      ((Str8 =? name "stop") (%py-range-stop r))
      ((Str8 =? name "step") (%py-range-step r))
      (#t (python-class-row-attr %py-cls-range r name "range")))))

; --- Dicts -------------------------------------------------------------------
;
; ENTRIES IN INSERTION ORDER, not a hash table. x/type/dict.x is a content-hashed
; mutable table and would be faster, but Python 3.7+ preserves insertion order
; and the conformance suite compares PRINTED output -- so the order is part of
; the answer, not an implementation detail. An association list keeps it for
; free; lookup is O(n), which is the right trade at this size.
;
; The representation is python/types.x's PY-DICT; what is here is what the
; parser calls and what Python's rules say.
(def python-dict? (fn (_ v) (%py-dict-is v)))

(def %py-mkdict
  (fn (_ . entries)
    (def check
      (fn (self es)
        (if (null? es)
          ()
          (%seq (%py-check-hashable! (first (first es)) "a dict key") (self (rest es))))))
    (check entries)
    (python-dict-new (%py-entries-merge entries ()))))

; A KEY GIVEN TWICE IS ONE ENTRY, in the first one's place and with the first
; one's key but the last one's value: {'a': 1, 'a': 2} is {'a': 2}, and
; {1: 'x', True: 'y'} is {1: 'y'}, since True == 1.  acc is the entries so
; far, last first.  A repeat makes a new row rather than storing into the
; old one, which may be shared with whatever made the rows.
(def %py-entries-merge
  (fn (self rows acc)
    (if (null? rows)
      (python-reverse acc)
      (let ((e (%py-dfind (first (first rows)) acc)))
        (self (rest rows)
          (if (null? e)
            (pair (first rows) acc)
            (%py-row-swap acc e (rest (first rows)))))))))
(def %py-row-swap
  (fn (self rows e v)
    (if (same? (first rows) e)
      (pair (pair (first e) v) (rest rows))
      (pair (first rows) (self (rest rows) e v)))))

(def %py-dfind
  (fn (self k entries)
    (if (null? entries)
      ()
      (if (python-eq k (first (first entries)))
        (first entries)
        (self k (rest entries))))))

(def %py-dget
  (fn (_ d k)
    (let ((e (%py-dfind k (python-dict-entries d))))
      (if (null? e)
        ; a real instance, so `except KeyError as e: e.args` works
        (error (python-instantiate %py-exc-KeyError (list k)))
        (rest e)))))

(def %py-dappend
  (fn (self entries e)
    (if (null? entries) (list e) (pair (first entries) (self (rest entries) e)))))

; A module's namespace takes the store in its environment (python/types.x);
; its entries are made on each read, so one of them is not a place to write.
(def %py-dset
  (fn (_ d k v)
    (if (null? (first (first d)))
      (let ((e (%py-dfind k (python-dict-entries d))))
        (if (null? e)
          ; A new key goes on the END: insertion order is the printed order.
          (%py-dict-set! d (%py-dappend (python-dict-entries d) (pair k v)))
          (%seq (%set-rest! e v) ())))
      (%py-ns-put! (first (first d)) k v))))

(def %py-dkeys (fn (self entries) (if (null? entries) () (pair (first (first entries)) (self (rest entries))))))
(def %py-dvals (fn (self entries) (if (null? entries) () (pair (rest (first entries)) (self (rest entries))))))

; --- The list method surface -------------------------------------------------
; Each copy on the front, as %pb-repeat does and for its reason: on the end
; every copy copied all the copies before it.
(def python-els-repeat
  (fn (self l k acc) (if (<= k 0) acc (self l (- k 1) (python-list-cat l acc)))))
(def python-els-drop-at
  (fn (self l i) (if (null? l) () (if (= i 0) (rest l) (pair (first l) (self (rest l) (- i 1)))))))
(def python-els-insert-at
  (fn (self l i v) (if (= i 0) (pair v l) (if (null? l) (list v) (pair (first l) (self (rest l) (- i 1) v))))))
(def python-els-set-at
  (fn (self l i v) (if (null? l) () (if (= i 0) (pair v (rest l)) (pair (first l) (self (rest l) (- i 1) v))))))
(def python-els-index
  (fn (self l i stop v)
    (match
      ((null? l) (- 0 1))
      ((>= i stop) (- 0 1))
      ((%py-truthy (python-eq v (first l))) i)
      (#t (self (rest l) (+ i 1) stop v)))))
(def python-els-count
  (fn (self l v acc)
    (if (null? l) acc (self (rest l) v (if (%py-truthy (python-eq v (first l))) (+ acc 1) acc)))))
(def %py-list-kw-names
  (fn (_ name) (if (Str8 =? name "sort") (list "key" "reverse") ())))
(def %py-list-norm-i
  (fn (_ n i) (let ((k (python-boolnorm i))) (if (< k 0) (+ n k) k))))
(def python-list-clamp
  (fn (_ n v dflt)
    (let ((x (if (null? v) dflt (python-boolnorm v))))
      (if (< x 0) (let ((w (+ n x))) (if (< w 0) 0 w)) (if (> x n) n x)))))

; NOTHING IS READ AT THE LOOKUP.  `l.append` used to count the list on every
; access, whatever the name, which made each append O(n) before it did
; anything; and the length it counted went stale for a bound method kept
; across a change.  A method counts the list when it is called, if it needs
; to, and reads it with %py-list-peek where it keeps nothing.
(def %py-list-n (fn (_ obj) (%py-list-count obj)))
; the position a store or a delete names, or IndexError
(def %py-list-slot
  (fn (_ obj i)
    (let ((n (%py-list-count obj)))
      (let ((k (%py-list-norm-i n i)))
        (if (if (< k 0) #t (>= k n))
          (Err raise (lit index) "list assignment index out of range" ())
          k)))))
(def %py-list-attr
  (fn (_ obj name)
    (match
      ((Str8 =? name "append")
        (fn (_ . a)
          (if (not (= (python-length a) 1))
            (Err raise (lit type)
              (Str8 append "list.append() takes exactly one argument ("
                (Str8 append (python-str (python-length a)) " given)")) ())
            (%py-list-push! obj (first a)))))
      ((Str8 =? name "extend")
        (fn (_ it) (%py-list-grow! obj (python-iter-elems it))))
      ((Str8 =? name "insert")
        (fn (_ i v)
          (let ((n (%py-list-n obj)))
            (%py-list-set-n! obj (python-els-insert-at (python-list-elems obj) (python-list-clamp n i 0) v) (+ n 1)))))
      ; The keyword door hands sort exactly two slots (key, reverse); a
      ; call that arrives with any other count gave positional arguments,
      ; which sort does not take.
      ((Str8 =? name "sort")
        (fn (_ . a)
          (if (if (null? a) #f (not (= (python-length a) 2)))
            (Err raise (lit type) "sort() takes no positional arguments" ())
            ())
          (let ((key (python-opt a 0 ())))
            (let ((rev (python-opt a 1 #f)))
              (let ((l (%py-msort-by (python-list-elems obj) (if (null? key) %py-ident key))))
                (%py-list-set-n! obj (if (%py-truthy rev) (python-reverse l) l) (%py-list-n obj)))))))
      ((Str8 =? name "reverse")
        (fn (_) (%py-list-set-n! obj (python-reverse (python-list-elems obj)) (%py-list-n obj))))
      ((Str8 =? name "clear") (fn (_) (%py-list-set-n! obj () 0)))
      ((Str8 =? name "copy")
        (fn (_) (python-list-new (python-list-elems obj))))
      ((Str8 =? name "count")
        (fn (_ v) (python-els-count (%py-list-peek obj) v 0)))
      ((Str8 =? name "index")
        (fn (_ v . a)
          (let ((els (%py-list-peek obj)))
            (let ((n (python-length els)))
              (let ((lo (python-list-clamp n (%py-s-arg a 0) 0)))
                (let ((hi (python-list-clamp n (%py-s-arg a 1) n)))
                  (let ((i (python-els-index (python-drop els lo) lo hi v)))
                    (if (< i 0)
                      (error (python-instantiate python-exc-ValueError (list (Str8 append (python-repr-of v) " is not in list"))))
                      i))))))))
      ((Str8 =? name "remove")
        (fn (_ v)
          (let ((i (python-els-index (%py-list-peek obj) 0 (%py-list-n obj) v)))
            (if (< i 0)
              (error (python-instantiate python-exc-ValueError (list "list.remove(x): x not in list")))
              (%py-list-drop! obj i)))))
      ((Str8 =? name "pop")
        (fn (_ . a)
          (let ((n (%py-list-n obj)))
            (if (= n 0)
              (Err raise (lit index) "pop from empty list" ())
              (let ((i (if (null? a) (- n 1) (%py-list-norm-i n (first a)))))
                (if (if (< i 0) #t (>= i n))
                  (Err raise (lit index) "pop index out of range" ())
                  (let ((v (List ref i (%py-list-peek obj))))
                    (%seq (%py-list-drop! obj i) v))))))))
      ((Str8 =? name "__getitem__") (fn (_ i) (%py-index obj i)))
      ((Str8 =? name "__setitem__")
        (fn (_ i v) (%py-list-store! obj (%py-list-slot obj i) v)))
      ((Str8 =? name "__delitem__")
        (fn (_ i) (%py-list-drop! obj (%py-list-slot obj i))))
      (#t (python-class-row-attr %py-cls-list obj name "list")))))

; A tuple's count and index, read as a list's are, and the tuple class's rows
; for any other name.
(def %py-tuple-attr
  (fn (_ t name)
    (match
      ((Str8 =? name "count")
        (fn (_ . a)
          (if (= (python-length a) 1)
            (python-els-count (python-tuple-elems t) (first a) 0)
            (Err raise (lit type)
              (Str8 append "tuple.count() takes exactly one argument ("
                (Str8 append (python-str (python-length a)) " given)")) ()))))
      ((Str8 =? name "index")
        (fn (_ . a)
          (if (null? a)
            (Err raise (lit type) "index expected at least 1 argument, got 0" ())
            (let ((els (python-tuple-elems t)))
              (let ((n (python-length els)))
                (let ((lo (python-list-clamp n (%py-s-arg a 1) 0))
                      (hi (python-list-clamp n (%py-s-arg a 2) n)))
                  (let ((i (python-els-index (python-drop els lo) lo hi (first a))))
                    (if (< i 0)
                      (error (python-instantiate python-exc-ValueError
                               (list "tuple.index(x): x not in tuple")))
                      i))))))))
      (#t (python-class-row-attr python-cls-tuple t name "tuple")))))

(python-sweep!)
; --- Dict helpers ------------------------------------------------------------
(def %py-ditems
  (fn (self es)
    (if (null? es) () (pair (python-tuple-new (list (first (first es)) (rest (first es)))) (self (rest es))))))
(def %py-dict-drop
  (fn (self es k)
    (if (null? es) ()
      (if (%py-truthy (python-eq k (first (first es))))
        (self (rest es) k)
        (pair (first es) (self (rest es) k))))))
(def %py-pairs-of
  (fn (self vs acc)
    (if (null? vs) (python-reverse acc)
      (let ((kv (python-iter-elems (first vs))))
        (if (not (= (python-length kv) 2))
          (error (python-instantiate python-exc-ValueError
            (list (Str8 append
                    (Str8 append "dictionary update sequence element has length "
                      (python-str (python-length kv)))
                    "; 2 is required"))))
          (self (rest vs) (pair (pair (first kv) (first (rest kv))) acc)))))))
; A mapping argument as the dict constructors read it: a dict subclass instance
; stands for the dict it carries, and anything else is itself.
(def %py-dict-arg
  (fn (_ v)
    (let ((n (python-native-of v))) (if (%py-dict-is n) n v))))
(def %py-dict-merge!
  (fn (_ d o0)
    (let ((o (%py-dict-arg o0)))
      (let ((rows (if (python-dict? o) (%py-dict-copy (python-dict-entries o)) (%py-pairs-of (python-iter-elems o) ()))))
        (let ((put (fn (self l) (if (null? l) () (%seq (%py-dset d (first (first l)) (rest (first l))) (self (rest l)))))))
          (put rows))))))
(def %py-ddel
  (fn (_ d k)
    (if (null? (%py-dfind k (python-dict-entries d)))
      (error (python-instantiate %py-exc-KeyError (list k)))
      (%py-dict-set! d (%py-dict-drop (python-dict-entries d) k)))))
; dict.fromkeys, a classmethod: dict answers a new dict, and a subclass is
; called with no arguments and each key stored through its __setitem__, as in
; Python.
(def %py-dict-fromkeys
  (fn (_ cls it . v)
    (let ((val (if (null? v) () (first v))))
      (if (same? cls python-cls-dict)
        (let ((go (fn (self ks acc) (if (null? ks) (python-reverse acc) (self (rest ks) (pair (pair (first ks) val) acc))))))
          (python-dict-new (go (python-iter-elems it) ())))
        (%py-fromkeys-put! (python-instantiate cls ()) (python-iter-elems it) val)))))
(def %py-fromkeys-put!
  (fn (self o ks val)
    (if (null? ks) o (%seq (%py-setindex o (first ks) val) (self o (rest ks) val)))))

(def %py-dict-attr
  (fn (_ d name)
    (match
      ((Str8 =? name "keys")
        (fn (_) (%py-view-new "dict_keys" (%py-dkeys (python-dict-entries d)))))
      ((Str8 =? name "values")
        (fn (_) (%py-view-new "dict_values" (%py-dvals (python-dict-entries d)))))
      ((Str8 =? name "items")
        (fn (_) (%py-view-new "dict_items" (%py-ditems (python-dict-entries d)))))
      ((Str8 =? name "get")
        (fn (_ k . dflt)
          (let ((e (%py-dfind k (python-dict-entries d))))
            (if (null? e) (if (null? dflt) () (first dflt)) (rest e)))))
      ((Str8 =? name "setdefault")
        (fn (_ k . dflt)
          (let ((e (%py-dfind k (python-dict-entries d))))
            (if (not (null? e))
              (rest e)
              (let ((v (if (null? dflt) () (first dflt))))
                (%seq (%py-dset d k v) v))))))
      ((Str8 =? name "pop")
        (fn (_ k . dflt)
          (let ((e (%py-dfind k (python-dict-entries d))))
            (if (null? e)
              (if (null? dflt) (error (python-instantiate %py-exc-KeyError (list k))) (first dflt))
              (%seq (%py-dict-set! d (%py-dict-drop (python-dict-entries d) k)) (rest e))))))
      ((Str8 =? name "popitem")
        (fn (_)
          (let ((rows (python-dict-entries d)))
            (if (null? rows)
              (error (python-instantiate %py-exc-KeyError (list "popitem(): dictionary is empty")))
              (let ((last (List ref (- (python-length rows) 1) rows)))
                (%seq (%py-dict-set! d (python-drop-last rows))
                  (python-tuple-new (list (first last) (rest last)))))))))
      ((Str8 =? name "update")
        (fn (_ . a) (if (null? a) () (%py-dict-merge! d (first a)))))
      ((Str8 =? name "clear") (fn (_) (%py-dict-set! d ())))
      ((Str8 =? name "copy")
        (fn (_) (python-dict-new (%py-dict-copy (python-dict-entries d)))))
      ((Str8 =? name "__contains__")
        (fn (_ k) (not (null? (%py-dfind k (python-dict-entries d))))))
      ((Str8 =? name "__getitem__") (fn (_ k) (%py-dget d k)))
      ((Str8 =? name "__setitem__") (fn (_ k v) (%py-dset d k v)))
      ((Str8 =? name "__delitem__") (fn (_ k) (%py-ddel d k)))
      (#t (python-class-row-attr python-cls-dict d name "dict")))))

