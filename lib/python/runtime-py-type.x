; # x-python -- Python on x-lang
;
; ## lib/python/runtime-py-type.x -- Python's type objects, constructors and slicing
;
; @description Python's type objects themselves, the constructors behind int() and
;   friends, and slicing.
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

; A sweep before each section (84M objects under x-lang 0.14.0 on
; x86-64 as one load); a section boundary is a quiet point.  See
; python/util.x.
(module python/core)
(python-sweep!)
; --- Type objects ------------------------------------------------------------
;
; `type(x)` answers a CLASS, and the builtin types get real class objects --
; ordinary PY-CLASS values, so `type(1) == int` is the same identity compare
; user classes already get, and print(int) goes through the same write handler.
;
; TWO x TYPES ARE ONE PYTHON TYPE.  A small integer and a bigint are different
; types to x's tower and both are `int` to Python, so the dispatch below maps
; both handles to one class -- measured with eq? on the handles, which is how
; the handles compare.  bool's base is int, which is Python's own arrangement
; and the reason isinstance(True, int) is True while isinstance(1, bool) is not.

(import x/core/doors char->int)
(def python-char-code char->int)

(python-sweep!)
; --- constructors ------------------------------------------------------------
; int('abc') is a ValueError with Python's own message, and the parse is walked
; BY HAND: the reader-base shortcut accepts prefixes ("12ab" would answer 12),
; and `Float from` answers 0.0 for garbage -- both silent wrong numbers, the
; failure mode this bundle keeps finding, so neither is trusted with input the
; program supplied.

; Digits in a base (2, 8, 16), promoting through the tower like the
; decimal parser; used by the 0x/0o/0b literals.
(def %py-int-of-based
  (fn (_ s base)
    (def n (Str8 length s))
    (def val
      (fn (_ c)
        (match
          ((if (>= c 48) (<= c 57) #f) (- c 48))
          ((if (>= c 97) (<= c 122) #f) (- c 87))
          ((if (>= c 65) (<= c 90) #f) (- c 55))
          (#t 99))))
    (def go
      (fn (self i acc)
        (if (>= i n) acc
          (let ((c (python-char-code (%str-ref s i))))
            (if (= c 95) (self (+ i 1) acc)
              (let ((v (val c)))
                (if (>= v base)
                  (Err raise (lit value) (Str8 append "invalid literal for int() with base: " s) ())
                  (self (+ i 1) (+ (* acc base) v)))))))))
    (if (= n 0) (Err raise (lit value) "invalid literal for int()" ()) (go 0 0))))

(def %py-int-of-str
  (fn (_ s)
    (def n (python-byte-len s))
    (def bad
      (fn (_)
        (Err raise (lit value)
          (Str8 append
            (Str8 append "invalid literal for int() with base 10: '" s) "'")
          ())))
    (def code (fn (_ i) (python-char-code (%str-ref s i))))
    (def digits
      (fn (self i acc seen)
        (if (>= i n)
          (if seen acc (bad))
          (let ((c (code i)))
            (if (if (>= c 48) (<= c 57) #f)
              (self (+ i 1) (+ (* acc 10) (- c 48)) #t)
              ; underscores are spelling (`1_2_3`), skipped the way the
              ; float path strips them
              (if (= c 95)
                (self (+ i 1) acc seen)
                (bad)))))))
    (if (= n 0)
      (bad)
      (let ((c0 (code 0)))
        (if (= c0 45)
          (- 0 (digits 1 0 #f))
          (if (= c0 43)
            (digits 1 0 #f)
            (digits 0 0 #f)))))))

; float('...') is structure-checked before python-strtod sees it: sign, digits, one
; dot, one exponent.  Stricter than CPython (no inf/nan, no surrounding
; spaces), and strictness fails LOUDLY where the alternative answered 0.0.
(def %py-float-str-ok?
  (fn (_ s)
    (def n (Str8 length s))
    (def code (fn (_ i) (python-char-code (%str-ref s i))))
    (def walk
      (fn (self i seen-digit seen-dot seen-e)
        (if (>= i n)
          seen-digit
          (let ((c (code i)))
            (match
              ((if (>= c 48) (<= c 57) #f) (self (+ i 1) #t seen-dot seen-e))
              ((= c 46)
                (if (if seen-dot #t seen-e) #f (self (+ i 1) seen-digit #t seen-e)))
              ((if (= c 101) #t (= c 69))
                (if seen-e #f
                  (if (not seen-digit) #f
                    (let ((j (if (< (+ i 1) n)
                               (if (if (= (code (+ i 1)) 43) #t (= (code (+ i 1)) 45))
                                 (+ i 2) (+ i 1))
                               (+ i 1))))
                      (self j #f seen-dot #t)))))
              (#t #f))))))
    (if (= n 0)
      #f
      (let ((c0 (code 0)))
        (if (if (= c0 45) #t (= c0 43))
          (if (= n 1) #f (walk 1 #f #f #f))
          (walk 0 #f #f #f))))))

; Python's float() also takes "inf", "infinity" and "nan" in any case, with an
; optional sign and surrounding whitespace, and underscores between digits.
; The specials are matched HERE and handed to strtod by their canonical
; spelling; everything else is underscore-stripped and structure-checked as before.
(def %py-f-trim
  (fn (_ s)
    (def n (Str8 length s))
    (def ws? (fn (_ c) (match
                         ((= c 32) #t)
                         ((= c 9) #t)
                         ((= c 10) #t)
                         (#t (= c 13)))))
    (def a
      (fn (self i)
        (if (>= i n) i (if (ws? (%py-f-code s i)) (self (+ i 1)) i))))
    (def b
      (fn (self i)
        (if (< i 0) i (if (ws? (%py-f-code s i)) (self (- i 1)) i))))
    (let ((lo (a 0)))
      (let ((hi (b (- n 1))))
        (if (> lo hi) "" (Str8 sub lo (+ (- hi lo) 1) s))))))

(def %py-f-lower
  (fn (_ s)
    (def n (Str8 length s))
    (def go
      (fn (self i acc)
        (if (>= i n)
          acc
          (let ((c (%py-f-code s i)))
            (self (+ i 1)
              (Str8 append acc
                (if (if (>= c 65) (<= c 90) #f)
                  (Str8 sub (- c 65) 1 "abcdefghijklmnopqrstuvwxyz")
                  (Str8 sub i 1 s))))))))
    (go 0 "")))

(def %py-f-strip-us
  (fn (_ s)
    (if (null? (Str8 index-of "_" s))
      s
      (do
        (def n (Str8 length s))
        (def go
          (fn (self i acc)
            (if (>= i n)
              acc
              (let ((c (Str8 sub i 1 s)))
                (self (+ i 1)
                  (if (Str8 =? c "_") acc (Str8 append acc c)))))))
        (go 0 "")))))

(def python-float-of-str
  (fn (_ s0)
    (def s (%py-f-trim s0))
    (def bad
      (fn (_)
        (Err raise (lit value)
          (Str8 append
            (Str8 append "could not convert string to float: '" s0) "'")
          ())))
    (def signed
      (fn (_)
        (if (= (Str8 length s) 0)
          (pair "" "")
          (let ((c (%py-f-code s 0)))
            (if (= c 45) (pair "-" (Str8 sub 1 (- (Str8 length s) 1) s))
              (if (= c 43) (pair "" (Str8 sub 1 (- (Str8 length s) 1) s))
                (pair "" s)))))))
    (let ((sp (signed)))
      (let ((low (%py-f-lower (rest sp))))
        (if (if (Str8 =? low "inf") #t (Str8 =? low "infinity"))
          (python-strtod (Str8 append (first sp) "inf"))
          (if (Str8 =? low "nan")
            (python-strtod "nan")
            (let ((t (%py-f-strip-us s)))
              (if (%py-float-str-ok? t)
                (python-strtod t)
                (bad)))))))))

(python-sweep!)
; --- int(text, base) ---------------------------------------------------------
; Surrounding whitespace, a sign, the 0x/0o/0b prefix the base allows (any of
; them when the base is 0), then digits with underscores between; a bytes-like
; argument is its text.  Python's message names the base and the whole text.
(def %py-int-ws?
  (fn (_ c)
    (match ((= c 32) #t) ((= c 9) #t) ((= c 10) #t) ((= c 13) #t) ((= c 11) #t) ((= c 12) #t) (#t #f))))

(def %py-int-text-bad
  (fn (_ s base)
    (Err raise (lit value)
      (Str8 append "invalid literal for int() with base "
        (Str8 append (python-str base) (Str8 append ": '" (Str8 append s "'"))))
      ())))

; (base . start): where the digits begin past a prefix the base allows, and
; the base a prefix decides when it was 0
(def %py-int-prefix
  (fn (_ code i j base)
    (let ((c (if (< (+ i 1) j) (if (= (code i) 48) (code (+ i 1)) 0) 0)))
      (match
        ((if (if (= c 120) #t (= c 88)) (if (= base 0) #t (= base 16)) #f) (pair 16 (+ i 2)))
        ((if (if (= c 111) #t (= c 79)) (if (= base 0) #t (= base 8)) #f) (pair 8 (+ i 2)))
        ((if (if (= c 98) #t (= c 66)) (if (= base 0) #t (= base 2)) #f) (pair 2 (+ i 2)))
        (#t (pair (if (= base 0) 10 base) i))))))

(def %py-int-of-text
  (fn (_ s base)
    (def n (python-byte-len s))
    (def code (fn (_ i) (python-char-code (%str-ref s i))))
    (def skip (fn (self i) (if (if (< i n) (%py-int-ws? (code i)) #f) (self (+ i 1)) i)))
    (def back (fn (self j) (if (if (> j 0) (%py-int-ws? (code (- j 1))) #f) (self (- j 1)) j)))
    (let ((i (skip 0)) (j (back n)))
      (if (>= i j)
        (%py-int-text-bad s base)
        (let ((c0 (code i)))
          (let ((p (%py-int-prefix code (if (if (= c0 45) #t (= c0 43)) (+ i 1) i) j base)))
            (if (>= (rest p) j)
              (%py-int-text-bad s base)
              (let ((v (guard (e (%py-int-text-bad s base))
                         (%py-int-of-based (Str8 sub (rest p) (- j (rest p)) s) (first p)))))
                ; with base 0 and no prefix, a leading zero may only spell zero
                (if (if (= base 0) (if (= (first p) 10) (if (= (code (rest p)) 48) (not (= v 0)) #f) #f) #f)
                  (%py-int-text-bad s base)
                  (if (= c0 45) (- 0 v) v))))))))))

; what an object's __int__ answered, which int() takes only as an int -- a bool
; as the int it is
(def %py-int-answer
  (fn (_ v)
    (if (eq? (python-num-py-type (python-boolnorm v)) (lit int))
      (python-boolnorm v)
      (Err raise (lit type)
        (Str8 append "__int__ returned non-int (type "
          (Str8 append (python-class-name (python-type-of v)) ")"))
        ()))))

(def %py-int-ctor
  (python-sig!
    (fn (_ . a)
      (match
        ((null? a) 0)
        ; an explicit base takes text only
        ((not (null? (rest a)))
          (let ((v (first a)) (base (python-boolnorm (first (rest a)))))
            (match
              ((not (eq? (python-num-py-type base) (lit int)))
                (Err raise (lit type) "'base' must be an integer" ()))
              ((if (= base 0) #f (if (< base 2) #t (> base 36)))
                (Err raise (lit value) "int() base must be >= 2 and <= 36, or 0" ()))
              ((python-str-is v) (%py-int-of-text (ps->x (python-str-cps v)) base))
              ((python-bytes-is v) (%py-int-of-text (python-bytes-str v) base))
              (#t (Err raise (lit type) "int() can't convert non-string with explicit base" ())))))
        (#t
          (let ((v (first a)))
            (match
              ((eq? v #t) 1)
              ((eq? v #f) 0)
              ((python-str-is v) (%py-int-of-text (ps->x (python-str-cps v)) 10))
              ; any buffer's text, which int() reads without a base; with one it
              ; takes bytes and a bytearray only, as the arm above does
              ((python-buffer? v) (%py-int-of-text (python-buffer-text v) 10))
              ((python-obj-is v)
                (let ((m (python-dunder v "__int__")))
                  (if (null? m)
                    (Err raise (lit type) "int() argument must be a number or string" ())
                    (%py-int-answer (m)))))
              (#t
                (let ((k (python-num-py-type v)))
                  (if (eq? k (lit int)) v
                  (if (eq? k (lit float))
                    ; toward zero, as math.trunc takes it
                    (%py-mwhole v (lit trunc))
                    (Err raise (lit type) "int() argument must be a number or string" ()))))))))))
    "int" (list "x" "base") 0 #f))

; What an object answers through __float__, which float(), the float
; conversions and math take only as a float; an object without one is refused
; as float() refuses anything else, in CPython's words.
(def %py-obj-float
  (fn (_ v)
    (let ((m (python-dunder v "__float__")))
      (if (null? m)
        (%py-float-refuse v)
        (let ((r (m)))
          (if (%py-float-is r)
            r
            (Err raise (lit type)
              (Str8 append (python-class-name (python-obj-class v))
                (Str8 append ".__float__ returned non-float (type "
                  (Str8 append (python-class-name (python-type-of r)) ")")))
              ())))))))
(def %py-float-refuse
  (fn (_ v)
    (Err raise (lit type)
      (Str8 append "float() argument must be a string or a real number, not '"
        (Str8 append (python-class-name (python-type-of v)) "'"))
      ())))

(def %py-float-ctor
  (fn (_ . a)
    (if (null? a)
      0.0
      (let ((v (first a)))
        (match
          ((eq? v #t) 1.0)
          ((eq? v #f) 0.0)
          ((python-str-is v) (python-float-of-str (ps->x (python-str-cps v))))
          ; a buffer's own text, as int() reads one
          ((python-buffer? v) (python-float-of-str (python-buffer-text v)))
          ((python-obj-is v) (%py-obj-float v))
          (#t
            (let ((k (python-num-py-type v)))
              (if (eq? k (lit float)) v
              (if (eq? k (lit int)) (* v 1.0)
                (%py-float-refuse v))))))))))

; Python's truthiness, stated once: the empties and the zeros are false and
; everything else is true.  Objects and classes are unconditionally true.
(def %py-class-truthy
  (fn (_ v)
    (match
      ((%py-meta-has? v "__bool__") (%py-truthy ((%py-meta-dunder v "__bool__"))))
      ((%py-meta-has? v "__len__") (not (= ((%py-meta-dunder v "__len__")) 0)))
      (#t #t))))
(def %py-truthy
  (fn (_ v)
    (match
      ((eq? v #f) #f)
      ((eq? v #t) #t)
      ((null? v) #f)
      ((python-str-is v) (> (pb-len (python-str-cps v)) 0))
      ((%py-list-is v) (not (null? (%py-list-peek v))))
      ((python-set-is v) (not (null? (python-set-elems v))))
      ((%py-view-is v) (not (null? (%py-view-elems v))))
      ((%py-dict-is v) (not (null? (python-dict-entries v))))
      ((python-tuple-is v) (not (null? (python-tuple-elems v))))
      ((python-arr-is v) (not (null? (python-arr-el v))))
      ((python-mv-is v) (< 0 (python-mv-len v)))
      ((python-dq-is v) (not (null? (python-dq-el v))))
      ((%py-range-is v) (not (= (%py-range-length v) 0)))
      ; a class is true unless its metaclass says otherwise, by __bool__ or
      ; __len__, as it would of an instance
      ((%py-class-is v) (%py-class-truthy v))
      ; __bool__, then __len__, then the value a subclass of a builtin carries:
      ; an int subclass at 0 is false, as its int is
      ((python-obj-is v)
        (let ((b (python-dunder v "__bool__")))
          (if (not (null? b))
            (%py-truthy (b))
            (let ((l (python-dunder v "__len__")))
              (if (not (null? l))
                (not (= (l) 0))
                (let ((n (python-obj-native v)))
                  (if (null? n) #t (%py-truthy n))))))))
      ((%py-class-is v) #t)
      (#t (not (= v 0))))))

(def %py-bool-ctor
  (fn (_ . a) (if (null? a) #f (%py-truthy (first a)))))

; str() IS THE PYTHON-FACING DOOR and answers a str; python-str under it is the
; INTERNAL one and answers a platform string, which is what its nineteen other
; callers want (they are building error messages with `Str8 append`).  Only
; this door crosses back.
;
; A str ARGUMENT IS RETURNED AS IT CAME, never round-tripped: str(s) on a
; NUL-bearing s would otherwise go out through a platform string and refuse.
(def %py-str-ctor
  (fn (_ . a)
    (match
      ((null? a) (python-str-new ()))
      ((null? (rest a))
        (let ((v (first a)))
          (if (python-str-is v) v (python-str-of-x (python-str v)))))
      (#t (%py-str-decode a)))))

; str(b, encoding[, errors]) decodes a buffer -- bytes, a bytearray, an array
; or a view of one -- through the same codec bytes.decode reads, with the same
; two arguments and the same three error handlers.
(def %py-str-decode
  (fn (_ a)
    (let ((v (python-native-of (first a))))
      (match
        ((> (python-length a) 3)
          (Err raise (lit type)
            (Str8 append "str expected at most 3 arguments, got " (python-str (python-length a)))
            ()))
        ((python-str-is v) (Err raise (lit type) "decoding str is not supported" ()))
        ((python-buffer? v)
          (python-str-new
            (ps-decode-as (python-buffer-bytes v) (%py-codec-arg (rest a) 0 "utf-8")
              (%py-codec-arg (rest a) 1 "strict"))))
        (#t
          (Err raise (lit type)
            (Str8 append "decoding to str: need a bytes-like object, "
              (Str8 append (python-class-name (python-type-of v)) " found"))
            ()))))))

; A constructor or __init__ that takes at most one argument refuses a second, in
; CPython's words.
(def %py-at-most-one!
  (fn (_ cname args)
    (if (if (null? args) #t (null? (rest args)))
      ()
      (Err raise (lit type)
        (Str8 append cname
          (Str8 append " expected at most 1 argument, got " (python-str (python-length args))))
        ()))))

; bytearray and deque say it their own way: bytearray() takes at most 3 arguments
; (4 given).
(def python-takes-at-most!
  (fn (_ cname limit n)
    (if (> n limit)
      (Err raise (lit type)
        (Str8 append cname
          (Str8 append "() takes at most "
            (Str8 append (python-str limit)
              (Str8 append (if (= limit 1) " argument (" " arguments (")
                (Str8 append (python-str n) " given)")))))
        ())
      ())))

(def %py-list-ctor
  (fn (_ . a)
    (%seq (%py-at-most-one! "list" a)
      (if (null? a) (python-list-new ()) (%py-mklist-of (first a))))))

(def %py-dict-copy
  (fn (self es)
    (if (null? es)
      ()
      (pair (pair (first (first es)) (rest (first es))) (self (rest es))))))

(def %py-dict-ctor
  (fn (_ . a)
    (if (null? a)
      (python-dict-new ())
      (let ((m (%seq (%py-at-most-one! "dict" a) (%py-dict-arg (first a)))))
        (if (%py-dict-is m)
          ; a COPY, with fresh entry pairs: dict(d) in Python is a new dict, and
          ; sharing the pairs would make a store into one visible in the other
          (python-dict-new (%py-dict-copy (python-dict-entries m)))
          ; any other iterable is a sequence of (key, value) pairs
          (python-dict-new (%py-entries-merge (%py-pairs-of (python-iter-elems m) ()) ())))))))
; dict(a=1) and d.update(a=1): the keywords ARE the entries
; dict(a=1) MAKES A str KEY.  A keyword name is the platform's string -- it
; came off the call syntax -- and a dict's keys are Python values, so it
; crosses over here.  Left bare the entry was still findable by another bare
; one, which is why this showed up as a repr (`{colour: 'red'}`, the key with
; no quotes) rather than as a lookup failure.
(def %py-dict-kwargs
  (fn (_ kws)
    (def go
      (fn (self l acc)
        (if (null? l) (python-reverse acc)
          (self (rest l)
            (pair (pair (python-str-of-x (first (first l))) (rest (first l))) acc)))))
    (go kws ())))

(python-sweep!)
(def %py-tuple-ctor
  (fn (_ . a)
    (%seq (%py-at-most-one! "tuple" a)
      (if (null? a) (python-tuple-new ()) (python-tuple-new (python-iter-elems (first a)))))))

; type(x) is x's class; type(name, bases, dict) makes a class the way the
; class statement does (%py-mkclass), the dict's entries as its rows and
; object as the base when the tuple names none.
(def %py-type-ctor
  (fn (_ . a)
    (def n (python-length a))
    (match
      ((= n 1) (python-type-of (first a)))
      ((= n 3) (%py-type-new (first a) (first (rest a)) (first (rest (rest a)))))
      (#t (Err raise (lit type) "type() takes 1 or 3 arguments" ())))))
; the dict may be a subclass of dict, an OrderedDict say: its entries are the
; dict it carries
(def %py-type-new
  (fn (_ name bases attrs0)
    (%py-type-new-as %py-cls-type (list name bases attrs0) ())))
; type.__new__(mcls, name, bases, ns, **kwds): the class MCLS makes, from a
; dict -- or a dict's subclass, an OrderedDict or a metaclass's own namespace
; -- whose entries are its rows.  KWS are the class header's other keywords,
; as (name . value) rows, for __init_subclass__.
(def %py-type-new-as
  (fn (_ mcls a kws)
    (if (not (= (python-length a) 3))
      (Err raise (lit type)
        (Str8 append "type.__new__() takes exactly 3 arguments ("
          (Str8 append (python-str (python-length a)) " given)"))
        ())
      (let ((name (first a)) (bases (first (rest a))) (attrs0 (first (rest (rest a)))))
        (def attrs (python-native-of attrs0))
        (match
          ((not (python-str-is name)) (%py-type-new-refuse 1 "str" name))
          ((not (python-tuple-is bases)) (%py-type-new-refuse 2 "tuple" bases))
          ((not (python-dict? attrs)) (%py-type-new-refuse 3 "dict" attrs0))
          (#t
            (let ((bs (python-tuple-elems bases)))
              (%py-type-make mcls (ps->x (python-str-cps name))
                (if (null? bs) (list python-cls-object) bs)
                (%py-class-rows-of (python-dict-entries attrs))
                kws))))))))
; a **kwargs dict as the (name . value) rows a keyword call carries
(def %py-kws-of-dict
  (fn (_ d)
    (%py-kws-of-entries (python-dict-entries d))))
(def %py-kws-of-entries
  (fn (self es)
    (if (null? es) ()
      (pair (pair (%py-attr-name! (first (first es))) (rest (first es)))
        (self (rest es))))))
; the class rows a dict's entries make: attribute names are the platform's
(def %py-class-rows-of
  (fn (self es)
    (if (null? es) ()
      (pair (pair (%py-attr-name! (first (first es))) (rest (first es)))
        (self (rest es))))))
(def %py-type-new-refuse
  (fn (_ i what v)
    (Err raise (lit type)
      (Str8 append "type.__new__() argument "
        (Str8 append (%number->str i)
          (Str8 append " must be "
            (Str8 append what
              (Str8 append ", not " (python-class-name (python-type-of v)))))))
      ())))

(python-sweep!)
; --- the class objects -------------------------------------------------------
; int before bool, because bool derives from it.

(python-sweep!)
; --- int.to_bytes and int.from_bytes ------------------------------------------
; Both take byteorder as "big" or "little" and a keyword-only signed flag;
; since 3.11 to_bytes defaults to one big-endian byte and from_bytes to big.
; The arithmetic is the tower's, so a value past the machine word is an
; ordinary int here as it is in Python.

; The two byteorder spellings as code points, built once.  The argument is
; compared as code points rather than converted to a platform string: the
; conversion costs more objects than the whole conversion below does.
(def %py-int-cps-little (%ps-of-x "little"))
(def %py-int-cps-big (%ps-of-x "big"))

; The platform string "big" or "little", or the ValueError Python raises.
(def %py-int-byteorder
  (fn (_ v)
    (match
      ((str? v) v)
      ((not (python-str-is v)) (Err raise (lit type) "byteorder must be str" ()))
      ((%pb-eq? (python-str-cps v) %py-int-cps-little) "little")
      ((%pb-eq? (python-str-cps v) %py-int-cps-big) "big")
      (#t (Err raise (lit value) "byteorder must be either 'little' or 'big'" ())))))

(def %py-int-overflow
  (fn (_ msg) (Err raise (lit overflow) msg ())))

; Six bytes per division.  A division of a value past the machine word runs
; in the tower's bigint code and allocates tens of thousands of objects, so
; the value is divided by 2^48 at a time and the remainder, a fixnum, gives
; up its bytes with fixnum arithmetic; nothing here raises 2 to a power.
(def %py-int-pow256
  (list 1 256 65536 16777216 4294967296 1099511627776 281474976710656))

; w bytes of the fixnum r, in front of acc: big-endian, since each byte
; peeled is less significant than the one placed before it.
(def %py-int-fix-bytes
  (fn (self r w acc)
    (if (eq? w 0) acc
      (self (Num quotient r 256) (- w 1) (pair (% r 256) acc)))))

; (leftover . bytes): the nb low bytes of a non-negative v, big-endian, and
; what remains of v above them -- zero when they hold it.
(def %py-int-split
  (fn (_ v nb)
    (def go
      (fn (self v k acc)
        (if (eq? k 0)
          (pair v acc)
          (let ((w (if (< k 6) k 6)))
            (let ((d (List ref w %py-int-pow256)))
              (self (Num quotient v d) (- k w) (%py-int-fix-bytes (% v d) w acc)))))))
    (go v nb ())))

(def python-int-invert
  (fn (self bs acc)
    (if (null? bs) (List reverse acc) (self (rest bs) (pair (- 255 (first bs)) acc)))))

; The nb bytes of n in the given order, or the OverflowError Python raises
; when they cannot hold it.  A negative value goes through its one's
; complement: -n - 1 is non-negative, and inverting every byte of it gives
; the two's complement bytes without a power of two to compute.
(def python-int-encode
  (fn (_ n nb order signed)
    (match
      ((if signed #f (< n 0))
        (%py-int-overflow "can't convert negative int to unsigned"))
      ((if (= nb 0) (not (= n 0)) #f)
        (%py-int-overflow "int too big to convert"))
      (#t
        (let ((neg (< n 0)))
          (let ((sp (%py-int-split (if neg (- (- 0 n) 1) n) nb)))
            ; a signed value also keeps its top bit clear
            (if (if (not (= (first sp) 0)) #t
                  (if (if signed (> nb 0) #f) (>= (first (rest sp)) 128) #f))
              (%py-int-overflow "int too big to convert")
              (let ((big (if neg (python-int-invert (rest sp) ()) (rest sp))))
                (if (Str8 =? order "little") (List reverse big) big)))))))))

(def %py-int-length
  (fn (_ v)
    (let ((n (python-boolnorm v)))
      (if (not (eq? (python-num-py-type n) (lit int)))
        (Err raise (lit type) "'length' must be an integer" ())
        (if (< n 0)
          (Err raise (lit value) "length argument must be non-negative" ())
          n)))))

(def %py-int-to-bytes
  (python-sig!
    (fn (_ self . more)
      (let ((n (python-boolnorm (python-native-of self)))
            (nb (%py-int-length (python-opt more 0 1)))
            (order (%py-int-byteorder (python-opt more 1 "big")))
            (signed (%py-truthy (%py-kwonly more "signed" #f))))
        (python-bytes-new (python-int-encode n nb order signed))))
    "to_bytes" (list "self" "length" "byteorder") 1 #f () (list "signed")))

; A bytes-like value's bytes, or any iterable of ints in range, as
; from_bytes takes them.
(def %py-int-bytes-arg
  (fn (_ v)
    (if (python-bytes-is v)
      (python-bytes-list v)
      (python-bytes-of-codes (python-iter-elems v) ()))))

(def %py-int-mod6 (fn (self k) (if (< k 6) k (self (- k 6)))))

; k big-endian bytes into the fixnum v.
(def %py-int-fix-join
  (fn (self bs k v)
    (if (eq? k 0) v (self (rest bs) (- k 1) (+ (* v 256) (first bs))))))

; The value of big-endian bytes: a first chunk of the odd few, then one
; multiply and one add per six.
(def python-int-join
  (fn (_ bs)
    (def go
      (fn (self bs acc)
        (if (null? bs) acc
          (self (python-drop bs 6) (+ (* acc 281474976710656) (%py-int-fix-join bs 6 0))))))
    (let ((w (%py-int-mod6 (List length bs))))
      (if (eq? w 0) (go bs 0) (go (python-drop bs w) (%py-int-fix-join bs w 0))))))

(def %py-int-from-bytes
  (python-sig!
    (fn (_ cls bs . more)
      (let ((codes (%py-int-bytes-arg bs))
            (order (%py-int-byteorder (python-opt more 0 "big")))
            (signed (%py-truthy (%py-kwonly more "signed" #f))))
        (let ((big (if (Str8 =? order "little") (List reverse codes) codes)))
          (if (if signed (if (null? big) #f (>= (first big) 128)) #f)
            ; a set top bit is a negative: the inverted bytes are its one's
            ; complement, and the value is one less than that, negated
            (- (- 0 (python-int-join (python-int-invert big ()))) 1)
            (python-int-join big)))))
    "from_bytes" (list "cls" "bytes" "byteorder") 2 #f () (list "signed")))

; n.bit_length() and n.bit_count(): the digits of |n| in base 2, counted --
; all of them, and the ones.  %py-fmt-base takes a bigint too (python/format.x).
(def %py-int-bits
  (fn (_ self)
    (let ((n (python-boolnorm (python-native-of self))))
      (if (= n 0) "" (rest (%py-fmt-base n 2 #f))))))
(def %py-int-bit-length
  (python-sig! (fn (_ self) (Str8 length (%py-int-bits self)))
    "bit_length" (list "self") 1 #f))
(def %py-int-bit-count
  (python-sig!
    (fn (_ self)
      (let ((s (%py-int-bits self)))
        (def go
          (fn (self i k)
            (if (>= i (Str8 length s)) k
              (self (+ i 1) (if (Str8 =? (Str8 sub i 1 s) "1") (+ k 1) k)))))
        (go 0 0)))
    "bit_count" (list "self") 1 #f))

; int's arithmetic, as the methods a subclass of int inherits.  A plain int
; never reaches these -- the operators take machine numbers directly -- but an
; instance of `class C(int)` is an object carrying its int, and the operators
; ask an object's class.  Each row works on the value the instance carries,
; and answers NotImplemented for an operand that is no number, so the other
; side's reflected method is asked and the refusal names the subclass.  The
; answer is a plain int, as CPython's is.
(def %py-int-intlike?
  (fn (_ v) (if (python-num? v) (eq? (python-num-py-type (python-boolnorm v)) (lit int)) #f)))
(def %py-int-op
  (fn (_ op ok? flip)
    (fn (_ self o)
      (let ((b (python-native-of o)))
        (if (ok? b)
          (if flip (op b (python-native-of self)) (op (python-native-of self) b))
          %py-NotImplemented)))))
(def %py-int-num-op (fn (_ op flip) (%py-int-op op python-num? flip)))
(def %py-int-bit-op (fn (_ op flip) (%py-int-op op %py-int-intlike? flip)))
(def %py-int-un-op (fn (_ op) (fn (_ self) (op (python-native-of self)))))
(def %py-int-arith-rows
  (list
    (pair "__add__"       (%py-int-num-op python-add #f))
    (pair "__radd__"      (%py-int-num-op python-add #t))
    (pair "__sub__"       (%py-int-num-op python-sub #f))
    (pair "__rsub__"      (%py-int-num-op python-sub #t))
    (pair "__mul__"       (%py-int-num-op python-mul #f))
    (pair "__rmul__"      (%py-int-num-op python-mul #t))
    (pair "__truediv__"   (%py-int-num-op python-div #f))
    (pair "__rtruediv__"  (%py-int-num-op python-div #t))
    (pair "__floordiv__"  (%py-int-num-op python-floordiv #f))
    (pair "__rfloordiv__" (%py-int-num-op python-floordiv #t))
    (pair "__mod__"       (%py-int-num-op python-mod #f))
    (pair "__rmod__"      (%py-int-num-op python-mod #t))
    (pair "__divmod__"    (%py-int-num-op %py-divmod #f))
    (pair "__rdivmod__"   (%py-int-num-op %py-divmod #t))
    (pair "__pow__"       (%py-int-num-op %py-pow #f))
    (pair "__rpow__"      (%py-int-num-op %py-pow #t))
    (pair "__lshift__"    (%py-int-bit-op %py-lshift #f))
    (pair "__rlshift__"   (%py-int-bit-op %py-lshift #t))
    (pair "__rshift__"    (%py-int-bit-op %py-rshift #f))
    (pair "__rrshift__"   (%py-int-bit-op %py-rshift #t))
    (pair "__and__"       (%py-int-bit-op %py-bitand #f))
    (pair "__rand__"      (%py-int-bit-op %py-bitand #t))
    (pair "__or__"        (%py-int-bit-op %py-bitor #f))
    (pair "__ror__"       (%py-int-bit-op %py-bitor #t))
    (pair "__xor__"       (%py-int-bit-op %py-bitxor #f))
    (pair "__rxor__"      (%py-int-bit-op %py-bitxor #t))
    (pair "__neg__"       (%py-int-un-op %py-neg))
    (pair "__pos__"       (%py-int-un-op %py-pos))
    (pair "__invert__"    (%py-int-un-op %py-invert))
    (pair "__abs__"       (%py-int-un-op %py-abs-num))
    (pair "__eq__"        (%py-int-num-op python-eq #f))
    (pair "__lt__"        (%py-int-num-op python-lt #f))
    (pair "__gt__"        (%py-int-num-op python-gt #f))
    (pair "__le__"        (%py-int-num-op python-le #f))
    (pair "__ge__"        (%py-int-num-op python-ge #f))
    ; what int(), float(), an index, bool() and hash() read off an instance
    (pair "__int__"       (%py-int-un-op python-boolnorm))
    (pair "__index__"     (%py-int-un-op python-boolnorm))
    (pair "__float__"     (%py-int-un-op %py-float-ctor))
    (pair "__bool__"      (%py-int-un-op (fn (_ n) (not (= (python-boolnorm n) 0)))))
    (pair "__hash__"      (%py-int-un-op %py-hash))
    ; an int as the rational and the complex number it also is
    (pair "real"          (python-desc-new (lit property) (%py-int-un-op python-boolnorm)))
    (pair "imag"          (python-desc-new (lit property) (fn (_ self) 0)))
    (pair "numerator"     (python-desc-new (lit property) (%py-int-un-op python-boolnorm)))
    (pair "denominator"   (python-desc-new (lit property) (fn (_ self) 1)))
    (pair "conjugate"     (python-sig! (%py-int-un-op python-boolnorm) "conjugate" (list "self") 1 #f))
    (pair "as_integer_ratio"
      (python-sig! (fn (_ self) (python-tuple-new (list (python-boolnorm (python-native-of self)) 1)))
        "as_integer_ratio" (list "self") 1 #f))
    (pair "is_integer"    (python-sig! (fn (_ self) #t) "is_integer" (list "self") 1 #f))))

(def %py-cls-int
  (python-class-new "int" python-cls-object
    (pair (pair "%ctor" %py-int-ctor)
      (pair (pair "to_bytes" %py-int-to-bytes)
        (pair (pair "bit_length" %py-int-bit-length)
          (pair (pair "bit_count" %py-int-bit-count)
            ; a classmethod, as in Python: int.from_bytes and (5).from_bytes
            ; both bind the class
            (pair (pair "from_bytes" (python-desc-new (lit classmethod) %py-int-from-bytes))
              %py-int-arith-rows)))))
    "int"))

; An int's or a float's attribute is a method of its class CLS, which Python
; calls PYNAME, bound to the value -- a classmethod binds the class -- or Python's
; AttributeError.
(def %py-num-attr
  (fn (_ v name cls pyname)
    (let ((m (%py-method-find cls name)))
      (match
        ((null? m)
          (Err raise (lit attribute)
            (Str8 append "'"
              (Str8 append pyname
                (Str8 append "' object has no attribute '" (Str8 append name "'")))) ()))
        ((%py-desc-is m)
          (match
            ((eq? (%py-desc-py-type m) (lit classmethod)) (%py-bound-new (%py-desc-fn m) cls))
            ((eq? (%py-desc-py-type m) (lit property)) ((%py-desc-fn m) v))
            (#t (%py-desc-fn m))))
        (#t (%py-bound-new m v))))))
(def %py-cls-bool
  (python-class-new "bool" %py-cls-int
    (list (pair "%final" #t) (pair "%ctor" %py-bool-ctor)) "bool"))
; x.as_integer_ratio(): the float's s * 2**k as two ints in lowest terms, which
; for a negative k means halving s and the 2**-k together while s is even.
(def %py-float-ratio-low
  (fn (self s k)
    (if (if (= k 0) #t (= (Num modulo s 2) 1))
      (python-tuple-new (list s (Num expt 2 k)))
      (self (Num quotient s 2) (- k 1)))))
(def %py-float-ratio
  (fn (_ v)
    (match
      ((Float nan? v) (Err raise (lit value) "cannot convert NaN to integer ratio" ()))
      ((Float inf? v) (Err raise (lit overflow) "cannot convert Infinity to integer ratio" ()))
      (#t
        (let ((p (%py-float-parts v)))
          (match
            ((= (first p) 0) (python-tuple-new (list 0 1)))
            ((< (rest p) 0) (%py-float-ratio-low (first p) (- 0 (rest p))))
            (#t (python-tuple-new (list (* (first p) (Num expt 2 (rest p))) 1)))))))))
(def %py-float-rows
  (list
    (pair "real"          (python-desc-new (lit property) (%py-int-un-op %py-ident)))
    (pair "imag"          (python-desc-new (lit property) (fn (_ self) 0.0)))
    (pair "conjugate"     (python-sig! (%py-int-un-op %py-ident) "conjugate" (list "self") 1 #f))
    (pair "as_integer_ratio"
      (python-sig! (%py-int-un-op %py-float-ratio) "as_integer_ratio" (list "self") 1 #f))
    (pair "is_integer"
      (python-sig!
        (%py-int-un-op (fn (_ v) (if (Float finite? v) (= v (Float floor v)) #f)))
        "is_integer" (list "self") 1 #f))))
(def %py-cls-float
  (python-class-new "float" python-cls-object
    (pair (pair "%ctor" %py-float-ctor) %py-float-rows) "float"))
(def %py-cls-complex
  (python-class-new "complex" python-cls-object (list (pair "%ctor" %py-complex-ctor)) "complex"))
(def %py-str-methods
  (list
    (pair "%ctor" %py-str-ctor)
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
    (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
    (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
    (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
    (pair "__str__"      (fn (_ self) (python-str (python-native-of self))))
    (pair "__repr__"     (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__add__"      (fn (_ self o) (python-add (python-native-of self) (python-native-of o))))
    (pair "__radd__"     (fn (_ self o) (python-add (python-native-of o) (python-native-of self))))))

(def %py-cls-str
  (python-class-new "str" python-cls-object %py-str-methods "str"))

(python-sweep!)
; --- the __init__ rows of list, set and dict -----------------------------------
; Each fills the value an instance carries from the arguments, and each carries
; a signature, so `super().__init__(*args, **kwargs)` reaches it.

; The TypeError an __init__ read off a builtin class raises for a receiver of
; another type, in CPython's words.
(def python-init-receiver!
  (fn (_ cname self)
    (Err raise (lit type)
      (Str8 append (Str8 append "descriptor '__init__' requires a '" cname)
        (Str8 append "' object but received a '"
          (Str8 append (python-class-name (python-type-of self)) "'")))
      ())))

; The positional arguments an __init__ row was given, checked as CPython checks
; them: keywords are refused unless the builtin takes them, then more than one
; positional argument is.
(def %py-init-pos!
  (fn (_ cname more keywords?)
    (let ((pos (%py-args-strip-kw more)))
      (if (if keywords? #f (not (null? (python-dict-entries (%py-kwargs-of more)))))
        (Err raise (lit type) (Str8 append cname "() takes no keyword arguments") ())
        (%seq (%py-at-most-one! cname pos) pos)))))

; list.__init__ replaces the contents with an iterable's, or empties the list.
(def %py-list-init
  (python-sig!
    (fn (_ self . more)
      (if (not (%py-list-is (python-native-of self)))
        (python-init-receiver! "list" self)
        (let ((pos (%py-init-pos! "list" more #f)))
          (%seq (%py-list-set! self (if (null? pos) () (python-iter-elems (first pos)))) ()))))
    "__init__" (list "self") 1 #t "kwargs" () #t))

; set.__init__ replaces the carried set's contents in the same way.
(def %py-set-init
  (python-sig!
    (fn (_ self . more)
      (let ((s (python-native-of self)))
        (if (if (python-set-is s) (%py-set-frozen? s) #t)
          (python-init-receiver! "set" self)
          (let ((pos (%py-init-pos! "set" more #f)))
            (%seq (%py-set-set! s (python-set-elems (apply %py-set-ctor pos))) ())))))
    "__init__" (list "self") 1 #t "kwargs" () #t))

; THE BUILTIN TYPE OBJECT CARRIES THE PROTOCOL, which is what makes
; `class mylist(list)` work without teaching seventy dispatch sites about
; wrappers: a subclass inherits these through the base walk that was already
; there, so every `(python-dunder obj "__len__")` in this file finds one.  Each
; reads through python-native-of, which is the instance's value for a subclass
; and the value itself for a plain list.
(def %py-list-methods
  (list
    (pair "%ctor" %py-list-ctor)
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__setitem__"  (fn (_ self i v) (%py-setindex (python-native-of self) i v)))
    (pair "__delitem__"  (fn (_ self i) (%py-delindex (python-native-of self) i)))
    ; __iter__ answers the list itself; %py-obj-elems takes a non-iterator
    ; answer and iterates it, which is exactly what is wanted here.
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__add__"      (fn (_ self o) (python-add (python-native-of self) (python-native-of o))))
    (pair "__radd__"     (fn (_ self o) (python-add (python-native-of o) (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__str__"      (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__repr__"     (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__init__"     %py-list-init)))

; THE LAZY BUILTINS ARE CLASSES IN PYTHON, not functions -- `class mymap(map)`
; is ordinary code, and the corpus writes it.  Each keeps the function it
; always was as its %ctor, so `map(f, xs)` answers exactly what it did; what is
; new is that the name is a CLASS, so it can be named as a base and a subclass
; inherits an iterator's surface: __iter__ answers the value the instance
; carries, and __next__ pulls from it.
(def %py-lazy-methods
  (fn (_ ctor)
    (list
      (pair "%ctor" ctor)
      (pair "__iter__" (fn (_ self) (python-native-of self)))
      (pair "__next__" (fn (_ self) (%py-next (python-native-of self)))))))

(def %py-cls-list
  (python-class-new "list" python-cls-object %py-list-methods "list"))

; A subclass prints under its own name, T({1, 2}) or T() when empty; set and
; frozenset themselves print as the value does.
(def %py-set-class-repr
  (fn (_ self)
    (let ((s (python-native-of self)) (cls (python-type-of self)))
      (match
        ((if (same? cls %py-cls-set) #t (same? cls %py-cls-frozenset)) (python-repr-of s))
        ((null? (python-set-elems s)) (Str8 append (python-class-name cls) "()"))
        (#t
          (Str8 append (python-class-name cls)
            (Str8 append "("
              (Str8 append (python-repr-of (%py-set-new #f (python-set-elems s))) ")"))))))))

; The rows set and frozenset share, read through python-native-of as the list and
; dict rows are.  An operator answers a plain set or frozenset, as in Python.
; There is no __str__, so print reaches __repr__, a subclass's own included.
(def %py-set-methods
  (fn (_ ctor)
    (list
      (pair "%ctor" ctor)
      (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
      (pair "__iter__"     (fn (_ self) (python-native-of self)))
      (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
      (pair "__hash__"     (fn (_ self) (%py-hash (python-native-of self))))
      (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
      (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
      (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
      (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
      (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
      (pair "__or__"       (fn (_ self o) (%py-bitor (python-native-of self) (python-native-of o))))
      (pair "__ror__"      (fn (_ self o) (%py-bitor (python-native-of o) (python-native-of self))))
      (pair "__and__"      (fn (_ self o) (%py-bitand (python-native-of self) (python-native-of o))))
      (pair "__rand__"     (fn (_ self o) (%py-bitand (python-native-of o) (python-native-of self))))
      (pair "__sub__"      (fn (_ self o) (python-sub (python-native-of self) (python-native-of o))))
      (pair "__rsub__"     (fn (_ self o) (python-sub (python-native-of o) (python-native-of self))))
      (pair "__xor__"      (fn (_ self o) (%py-bitxor (python-native-of self) (python-native-of o))))
      (pair "__rxor__"     (fn (_ self o) (%py-bitxor (python-native-of o) (python-native-of self))))
      (pair "__repr__"     %py-set-class-repr))))

; The rows only set carries, since they change the carried set: __init__, and
; the in-place operators, which store their result into it and answer the
; instance, so `t |= s` keeps a subclass instance.  frozenset has none: its `|=`
; answers a new frozenset, as in Python.
(def %py-set-update!
  (fn (_ self s) (%seq (%py-set-set! (python-native-of self) (python-set-elems s)) self)))
(def %py-set-mutating-methods
  (list
    (pair "__init__" %py-set-init)
    (pair "__ior__"  (fn (_ self o) (%py-set-update! self (%py-bitor (python-native-of self) (python-native-of o)))))
    (pair "__iand__" (fn (_ self o) (%py-set-update! self (%py-bitand (python-native-of self) (python-native-of o)))))
    (pair "__isub__" (fn (_ self o) (%py-set-update! self (python-sub (python-native-of self) (python-native-of o)))))
    (pair "__ixor__" (fn (_ self o) (%py-set-update! self (%py-bitxor (python-native-of self) (python-native-of o)))))))

(def %py-cls-set
  (python-class-new "set" python-cls-object
    (python-list-cat (%py-set-methods %py-set-ctor) %py-set-mutating-methods) "set"))
(def %py-cls-frozenset
  (python-class-new "frozenset" python-cls-object (%py-set-methods %py-frozenset-ctor) "frozenset"))

; dict.__init__ merges a mapping or an iterable of pairs, then the keywords, into
; the dict an instance carries, as in Python; what is there already stays.
(def %py-dict-init
  (python-sig!
    (fn (_ self . more)
      (let ((d (python-native-of self)))
        (if (not (%py-dict-is d))
          (python-init-receiver! "dict" self)
          (let ((pos (%py-init-pos! "dict" more #t)))
            (%seq
              (if (null? pos) () (%py-dict-merge! d (first pos)))
              (%seq (%py-dict-merge! d (%py-kwargs-of more)) ()))))))
    "__init__" (list "self") 1 #t "kwargs" () #t))

(def %py-dict-methods
  (list
    (pair "%ctor" %py-dict-ctor)
    (pair "__init__"     %py-dict-init)
    (pair "fromkeys"     (python-desc-new (lit classmethod) %py-dict-fromkeys))
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
    (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
    (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
    (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
    (pair "__str__"      (fn (_ self) (python-str (python-native-of self))))
    (pair "__repr__"     (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__setitem__"  (fn (_ self i v) (%py-setindex (python-native-of self) i v)))
    (pair "__delitem__"  (fn (_ self i) (%py-delindex (python-native-of self) i)))))

(def python-cls-dict
  (python-class-new "dict" python-cls-object %py-dict-methods "dict"))
(def %py-tuple-methods
  (list
    (pair "%ctor" %py-tuple-ctor)
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
    (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
    (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
    (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
    (pair "__str__"      (fn (_ self) (python-str (python-native-of self))))
    (pair "__repr__"     (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__add__"      (fn (_ self o) (python-add (python-native-of self) (python-native-of o))))
    (pair "__radd__"     (fn (_ self o) (python-add (python-native-of o) (python-native-of self))))))

(python-sweep!)
(def python-cls-tuple
  (python-class-new "tuple" python-cls-object %py-tuple-methods "tuple"))
; type's rows are what a metaclass the program writes inherits: __new__ makes
; the class, __init__ accepts it, __call__ is the call every class answers,
; and __setattr__, __delattr__ and __prepare__ are the defaults a metaclass
; can reach with super().
(def %py-cls-type
  (python-class-new "type" python-cls-object
    (list (pair "%ctor" %py-type-ctor)
      (pair "__new__"
        (python-sig!
          (fn (_ mcls . a)
            (%py-type-new-as mcls (%py-args-strip-kw a) (%py-kws-of-dict (%py-kwargs-of a))))
          "__new__" (list "mcls" "name" "bases" "ns") 4 #f "kwds" () #f))
      (pair "__init__"
        (python-sig! (fn (_ cls . a) ()) "__init__" (list "cls") 1 #t "kwds" () #t))
      (pair "__call__"
        (python-sig!
          (fn (_ cls . a) (%py-type-call cls a))
          "__call__" (list "cls") 1 #t "kwargs" () #t))
      (pair "__setattr__"
        (fn (_ cls n v) (%seq (%py-class-store! cls (%py-attr-name! n) v) ())))
      (pair "__delattr__"
        (fn (_ cls n) (%py-class-del! cls (%py-attr-name! n))))
      (pair "__prepare__"
        (python-desc-new (lit classmethod)
          (python-sig! (fn (_ mcls . a) (python-dict-new ()))
            "__prepare__" (list "mcls") 1 #t "kwds" () #t)))
      ; what isinstance() and issubclass() ask, for a metaclass to override
      (pair "__instancecheck__" (fn (_ cls v) (python-subclass? (python-type-of v) cls)))
      (pair "__subclasscheck__"
        (fn (_ cls c)
          (if (%py-class-is c) (python-subclass? c cls)
            (Err raise (lit type) "issubclass() arg 1 must be a class" ())))))
    "type"))

; The types a callable, a generator and a bound method answer to.  CPython
; separates a def from a builtin, and the seventh signature field is what
; tells them apart here: a def or a lambda records one, a builtin does not.
; None of them, nor NoneType, is an acceptable base, as in CPython.
; function(code, globals) is the code's function over those globals
; (python/base.x, %py-function-over).
(def %py-cls-function
  (python-class-new "function" python-cls-object
    (list (pair "%final" #t)
      (pair "%ctor" (fn (_ code globals . more) (%py-function-over code globals))))
    "function"))
(def %py-cls-builtin-function
  (python-class-new "builtin_function_or_method" python-cls-object (list (pair "%final" #t))
    "builtin_function_or_method"))
(def %py-cls-generator
  (python-class-new "generator" python-cls-object (list (pair "%final" #t)) "generator"))
(def %py-cls-coroutine
  (python-class-new "coroutine" python-cls-object (list (pair "%final" #t)) "coroutine"))
(def %py-cls-async-generator
  (python-class-new "async_generator" python-cls-object (list (pair "%final" #t))
    "async_generator"))
; the awaitables an async generator's methods and anext() answer
(def %py-cls-agen-asend
  (python-class-new "async_generator_asend" python-cls-object (list (pair "%final" #t))
    "async_generator_asend"))
(def %py-cls-agen-athrow
  (python-class-new "async_generator_athrow" python-cls-object (list (pair "%final" #t))
    "async_generator_athrow"))
(def %py-cls-anext-awaitable
  (python-class-new "anext_awaitable" python-cls-object (list (pair "%final" #t))
    "anext_awaitable"))
(def %py-gen-class
  (fn (_ g)
    (let ((k (first (%py-gen-kind g))))
      (match
        ((eq? k (lit generator)) %py-cls-generator)
        ((eq? k (lit coroutine)) %py-cls-coroutine)
        ((eq? k (lit asend)) %py-cls-agen-asend)
        ((eq? k (lit athrow)) %py-cls-agen-athrow)
        ((eq? k (lit anext)) %py-cls-anext-awaitable)
        (#t %py-cls-async-generator)))))
; types.MethodType(f, obj) binds f to obj, as an attribute read does
(def %py-cls-method
  (python-class-new "method" python-cls-object
    (list (pair "%final" #t)
      (pair "%ctor" (fn (_ f obj) (%py-bound-new f obj))))
    "method"))
(def %py-cls-NoneType
  (python-class-new "NoneType" python-cls-object (list (pair "%final" #t)) "NoneType"))
; the classes of the two other singletons, under CPython's names
(def %py-cls-ellipsis
  (python-class-new "ellipsis" python-cls-object (list (pair "%final" #t)) "ellipsis"))
(def %py-cls-NotImplementedType
  (python-class-new "NotImplementedType" python-cls-object (list (pair "%final" #t))
    "NotImplementedType"))

; types.SimpleNamespace: an object that is only its attributes.  A mapping
; given first sets them, then the keywords do; it prints them in the order they
; were set, as namespace(a=1, b=2) -- a subclass under its own name -- and two
; are equal when they hold the same names with equal values, in any order.
(def python-cls-SimpleNamespace ())

(def %py-ns-fill
  (fn (self o rows)
    (if (null? rows)
      ()
      (if (python-str-is (first (first rows)))
        (%seq
          (python-obj-set-attrs! o
            (%py-attr-put (python-obj-attrs o) (python-text->x (first (first rows)))
              (rest (first rows))))
          (self o (rest rows)))
        (Err raise (lit type) "keywords must be strings" ())))))

(def %py-ns-init
  (fn (_ o . more)
    (let ((pos (%py-args-strip-kw more)))
      (%seq
        (if (null? pos) () (%py-ns-fill o (python-dict-entries (%py-dict-ctor (first pos)))))
        (%seq (%py-ns-fill o (python-dict-entries (%py-kwargs-of more))) ())))))

(def %py-ns-body
  (fn (self rows lead acc)
    (if (null? rows)
      acc
      (self (rest rows) ", "
        (Str8 append acc
          (Str8 append lead
            (Str8 append (python-text->x (first (first rows)))
              (Str8 append "=" (python-repr-of (rest (first rows)))))))))))

(def %py-ns-repr
  (fn (_ o)
    (let ((cls (python-obj-class o)))
      (Str8 append (if (same? cls python-cls-SimpleNamespace) "namespace" (python-class-name cls))
        (Str8 append "("
          (Str8 append (%py-ns-body (%py-attr-entries (python-obj-attrs o)) "" "") ")"))))))

(def %py-ns-eq
  (fn (_ o other)
    (if (if (python-obj-is other) (python-subclass? (python-obj-class other) python-cls-SimpleNamespace) #f)
      (python-eq (python-dict-new (%py-attr-entries (python-obj-attrs o)))
              (python-dict-new (%py-attr-entries (python-obj-attrs other))))
      #f)))

(set! python-cls-SimpleNamespace
  (python-class-new "SimpleNamespace" python-cls-object
    (list
      (pair "__init__" (python-sig! %py-ns-init "__init__" (list "self") 1 #t "kwargs" () #t))
      (pair "__repr__" %py-ns-repr)
      (pair "__str__" %py-ns-repr)
      (pair "__eq__" %py-ns-eq))
    "types.SimpleNamespace"))

; bytes(...) -- from a str and its encoding, from a list of ints, from a count
; (that many zero bytes), or from something already bytes.  The type object
; makes `bytes` a name and gives type(b'a') something to answer.
(def %py-bytes-ctor
  (fn (_ . args)
    (if (null? args)
      (python-bytes-new ())
      (let ((v (%py-bytes-source "bytes" args)))
        (match
          ((same? v python-dflt) (python-bytes-new ()))
          ; bytes(bytearray(b'x')) is a bytes, and a bytes of its own -- this
          ; is one of the two places the strict test earns its keep.
          ((python-bytes-only? v) v)
          ((python-bytes-is v) (python-bytes-new (python-bytes-list v)))
          ((python-list? v)
            (python-bytes-new (python-bytes-of-codes (python-list-elems v) ())))
          ((python-tuple-is v)
            (python-bytes-new (python-bytes-of-codes (python-tuple-elems v) ())))
          ; an array or a view hands over its bytes, which is what it is
          ((python-buffer? v) (python-bytes-new (python-buffer-bytes v)))
          ((%py-bytes-count? v) (python-bytes-new (%py-bytes-zeros v ())))
          ; a subclass instance converts as the value it carries
          ((if (python-obj-is v) (not (null? (python-obj-native v))) #f)
            (%py-bytes-ctor (python-obj-native v)))
          ; any other iterable of ints, which is what bytearray already took;
          ; a value that is not one refuses in CPython's words
          (#t
            (python-bytes-new
              (python-bytes-of-codes
                (python-iter-elems v (%py-bytes-refusal v "bytes")) ()))))))))

; A NUL BYTE CANNOT BE CARRIED HERE, and saying so is better than answering a
; short bytes.  A string on this platform is a C STRING BY AN ENGINE GUARANTEE
; -- `str/nul-terminated`, in docs/engine-contract.md -- so it ends at its
; first NUL and there is no argument that changes that.  The limit is the
; string layer's, not this constructor's; what this constructor does is refuse
; to hide it.
;
; EVERY SPELLING REFUSES, with this sentence: the literals `'\x00'` and
; `b'\x00'` in python/tokens.x, chr(0) and so `'%c' % 0` in %py-chr, and both
; arms here.  docs/nul-and-the-string-layer.md is the decision and its cost --
; including why carrying a NUL in bytes ALONE would move the silent loss to
; .decode() rather than remove it.
; A ZERO IS A BYTE LIKE ANY OTHER NOW.  This used to refuse it -- and so did
; bytes(n), chr(0) and every literal -- because the payload was a string that
; would have ended there.  The payload is a byte list; the only rule left is
; Python's own, that a byte is in range(0, 256).
;
; Anything but an int is the TypeError Python gives, raised before it reaches a
; comparison that has no answer for it.
(def python-bytes-of-codes
  (fn (self codes acc)
    (if (null? codes)
      (List reverse acc)
      (let ((c (python-boolnorm (first codes))))
        (match
          ((not (eq? (python-num-py-type c) (lit int)))
            (Err raise (lit type)
              (Str8 append (Str8 append "'" (python-class-name (python-type-of c)))
                "' object cannot be interpreted as an integer") ()))
          ((if (< c 0) #t (> c 255))
            (Err raise (lit value) "bytes must be in range(0, 256)" ()))
          (#t (self (rest codes) (pair c acc))))))))

; THE COUNT IS VALIDATED BEFORE THE BYTES ARE BUILT, and negative is its own
; answer rather than a share of zero's.  Measured, CPython 3.14.7: bytes(0) is
; b'', bytes(-1) is ValueError("negative count").  A positive count asks for
; that many NUL bytes, and now gets them.
; A count past the machine word is Python's OverflowError, said before a
; single zero is built.
(def %py-index-max (- (Num expt 2 63) 1))
(def %py-bytes-zeros
  (fn (_ n0 acc)
    (def go (fn (self k acc) (if (= k 0) acc (self (- k 1) (pair 0 acc)))))
    (let ((n (python-boolnorm n0)))
      (match
        ((< n 0) (Err raise (lit value) "negative count" ()))
        ((> n %py-index-max)
          (Err raise (lit overflow) "cannot fit 'int' into an index-sized integer" ()))
        (#t (go n acc))))))

(def %py-bytes-methods
  (list
    (pair "%ctor" (python-sig! %py-bytes-ctor "bytes" (list "source" "encoding" "errors") 0 #f))
    (pair "fromhex"      (python-desc-new (lit classmethod) %py-bytes-fromhex))
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
    (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
    (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
    (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
    (pair "__str__"      (fn (_ self) (python-str (python-native-of self))))
    (pair "__repr__"     (fn (_ self) (python-repr-of (python-native-of self))))
    (pair "__add__"      (fn (_ self o) (python-add (python-native-of self) (python-native-of o))))
    (pair "__radd__"     (fn (_ self o) (python-add (python-native-of o) (python-native-of self))))))

(def %py-cls-bytes
  (python-class-new "bytes" python-cls-object %py-bytes-methods "bytes"))

; A subclass prints under its own name, BA(b'xy'), as CPython's bytearray repr
; does; bytearray itself prints as the value does.
(def %py-bytearray-class-repr
  (fn (_ self)
    (let ((cls (python-type-of self)))
      (if (same? cls %py-cls-bytearray)
        (python-repr-of (python-native-of self))
        (Str8 append (python-class-name cls)
          (Str8 append "("
            (Str8 append (%py-bytes-repr (python-bytes-list (python-native-of self))) ")")))))))

; bytearray.__init__(source, encoding, errors) replaces the contents with what
; bytearray() builds from the same arguments.  Its signature names the three, so
; they can be given by keyword and pass through super().
(def %py-bytearray-init
  (python-sig!
    (fn (_ self . more)
      (let ((b (python-native-of self)))
        (if (not (python-barr-is b))
          (python-init-receiver! "bytearray" self)
          (%seq (python-barr-set! b (python-bytes-list (apply %py-bytearray-ctor more))) ()))))
    "__init__" (list "self" "source" "encoding" "errors") 1 #f () () #t))

(def %py-bytearray-methods
  (list
    (pair "%ctor"
      (python-sig! %py-bytearray-ctor "bytearray" (list "source" "encoding" "errors") 0 #f))
    (pair "__init__"     %py-bytearray-init)
    (pair "fromhex"      (python-desc-new (lit classmethod) %py-bytes-fromhex))
    (pair "__len__"      (fn (_ self) (%py-len (python-native-of self))))
    (pair "__getitem__"  (fn (_ self i) (%py-index (python-native-of self) i)))
    (pair "__iter__"     (fn (_ self) (python-native-of self)))
    (pair "__contains__" (fn (_ self x) (python-in x (python-native-of self))))
    (pair "__eq__"       (fn (_ self o) (python-eq (python-native-of self) (python-native-of o))))
    (pair "__lt__"       (fn (_ self o) (python-lt (python-native-of self) (python-native-of o))))
    (pair "__gt__"       (fn (_ self o) (python-gt (python-native-of self) (python-native-of o))))
    (pair "__le__"       (fn (_ self o) (python-le (python-native-of self) (python-native-of o))))
    (pair "__ge__"       (fn (_ self o) (python-ge (python-native-of self) (python-native-of o))))
    (pair "__str__"      %py-bytearray-class-repr)
    (pair "__repr__"     %py-bytearray-class-repr)
    (pair "__add__"      (fn (_ self o) (python-add (python-native-of self) (python-native-of o))))
    (pair "__radd__"     (fn (_ self o) (python-add (python-native-of o) (python-native-of self))))))

(python-sweep!)
(def %py-cls-bytearray
  (python-class-new "bytearray" python-cls-object %py-bytearray-methods "bytearray"))

(def python-type-of
  ; ELEVEN ARMS, so a match: the class a value answers to, asked once per
  ; type.  bool is checked before int because True is an int in this runtime
  ; as it is in Python, and the numeric types are read from one place at the
  ; end rather than re-asked per arm.
  (fn (_ v)
    (match
      ((eq? v #t) %py-cls-bool)
      ((eq? v #f) %py-cls-bool)
      ((null? v) %py-cls-NoneType)
      ((eq? v %py-Ellipsis) %py-cls-ellipsis)
      ((eq? v %py-NotImplemented) %py-cls-NotImplementedType)
      ((python-barr-is v) %py-cls-bytearray)
      ((python-bytes-is v) %py-cls-bytes)
      ((python-str-is v) %py-cls-str)
      ((%py-list-is v) %py-cls-list)
      ((python-set-is v) (if (%py-set-frozen? v) %py-cls-frozenset %py-cls-set))
      ((%py-dict-is v) python-cls-dict)
      ((python-tuple-is v) python-cls-tuple)
      ((python-io-is v) (python-io-class v))
      ((python-arr-is v) python-cls-array)
      ((python-mv-is v) python-cls-memoryview)
      ((%py-sl-is v) %py-cls-slice)
      ((python-dq-is v) python-cls-deque)
      ((%py-range-is v) %py-cls-range)
      ((%py-desc-is v) (%py-desc-class v))
      ((python-obj-is v) (python-obj-class v))
      ((%py-mod-is v) %py-cls-module)
      ((%py-code-is v) %py-cls-code)
      ((%py-class-is v) (%py-meta-of v))
      ((%py-gen-is v) (%py-gen-class v))
      ((%py-agen-is v) %py-cls-async-generator)
      ((%py-it-is v) (%py-it-class v))
      ((%py-bound-is v) %py-cls-method)
      ((%py-fn-is v) (if (%py-user-fn? v) %py-cls-function %py-cls-builtin-function))
      ; an error the runtime raised by label is an instance of the class
      ; the label names, as far as type() can tell
      ((Err err? v) (%py-exc-class-of v))
      (#t
        (let ((k (python-num-py-type v)))
          (match
            ((eq? k (lit int)) %py-cls-int)
            ((eq? k (lit float)) %py-cls-float)
            ((eq? k (lit complex)) %py-cls-complex)
            (#t (Err raise (lit type) "type: unsupported value"))))))))

; isinstance walks the base chain with the same python-subclass? the exception
; matcher uses, so user classes, user exceptions and builtins all answer from
; one definition.  The tuple form is Python's "any of these".
(def %py-isinstance-any ())
(set! %py-isinstance-any
  (fn (self v clss)
    (if (null? clss)
      #f
      (if (%py-isinstance v (first clss)) #t (self v (rest clss))))))

(def %py-isinstance
  (fn (_ v cls)
    (if (python-tuple-is cls)
      (%py-isinstance-any v (python-tuple-elems cls))
      (if (not (%py-class-is cls))
        (Err raise (lit type)
          "isinstance() arg 2 must be a type or tuple of types" ())
        (let ((c (python-type-of v)))
          (if (eq? c cls)
            #t
            (let ((ask (if (%py-class-program? cls) (%py-meta-dunder cls "__instancecheck__") ())))
              (if (null? ask) (python-subclass? c cls) (%py-truthy (ask v))))))))))

(python-sweep!)
; --- Slicing -----------------------------------------------------------------
;
; Python's slice rules, stated once and used by str, list and tuple:
;
;   - a missing step is 1, and step 0 is a ValueError
;   - negative indices count from the end, AFTER which anything still out of
;     range CLAMPS rather than raising -- `lst[1:100]` answers what is there,
;     which is the deliberate difference between slicing and indexing
;   - a negative step defaults start to the last element and stop to "before
;     the first", which is how 'hello'[::-1] reverses
;
; The walk collects INDICES, then each type maps them its own way: a sequence
; through List ref over its element list, a string through one-character subs
; joined at the end.

(def %py-sl-adj
  (fn (_ v len step lo hi)
    (let ((a (if (< v 0) (+ v len) v)))
      (if (< a lo) lo (if (> a hi) hi a)))))

(def %py-sl-bounds
  (fn (_ len start stop step)
    (if (> step 0)
      (pair
        (if (null? start) 0 (%py-sl-adj start len step 0 len))
        (if (null? stop) len (%py-sl-adj stop len step 0 len)))
      (pair
        (if (null? start) (- len 1) (%py-sl-adj start len step (- 0 1) (- len 1)))
        (if (null? stop) (- 0 1) (%py-sl-adj stop len step (- 0 1) (- len 1)))))))

(def %py-sl-idxs
  (fn (self i stop step acc)
    (if (if (> step 0) (>= i stop) (<= i stop))
      (python-reverse acc)
      (self (+ i step) stop step (pair i acc)))))

(def %py-slice-idxs
  (fn (_ len start stop step)
    (let ((b (%py-sl-bounds len start stop step)))
      (%py-sl-idxs (first b) (rest b) step ()))))

(def %py-sl-pick
  (fn (self elems idxs acc)
    (if (null? idxs)
      (python-reverse acc)
      (self elems (rest idxs) (pair (List ref (first idxs) elems) acc)))))

(def %py-sl-chars
  (fn (self str idxs acc)
    (if (null? idxs)
      (python-reverse acc)
      (self str (rest idxs) (pair (Str sub (first idxs) 1 str) acc)))))

(python-sweep!)
; --- slice, the object a program can hold ------------------------------------
;
; Three values and nothing else: start, stop and step, each None where the
; subscript left it out.  A sequence never needs one -- the parser hands the
; three parts straight to %py-slice above -- but a CLASS does: `a[1:2:3]` on an
; object with a __getitem__ is a call with one argument, and that argument is
; this.  A program can build one itself, and ask it what it means for a length.
(def %py-sl ())
(def %py-sl-new
  (fn (_ start stop step) (make-instance %py-sl (list start stop step))))
(def %py-sl-is (fn (_ v) (type? v %py-sl)))
(def %py-sl-start (fn (_ v) (first (first v))))
(def %py-sl-stop (fn (_ v) (first (rest (first v)))))
(def %py-sl-step (fn (_ v) (first (rest (rest (first v))))))

(set! %py-sl
  (make-type
    "PY-SLICE"
    (list
      (pair (lit write)
        (fn (_ self)
          (display "slice(")
          (%py-repr (%py-sl-start self))
          (display ", ")
          (%py-repr (%py-sl-stop self))
          (display ", ")
          (%py-repr (%py-sl-step self))
          (display ")"))))))

; slice(stop), slice(start, stop), slice(start, stop, step) -- the arguments
; are not checked, since Python does not check them either: slice("a", None)
; is a slice, and only using it complains.
(def %py-slice-ctor
  (fn (_ . a)
    (match
      ((null? a)
        (Err raise (lit type) "slice expected at least 1 argument, got 0" ()))
      ((null? (rest a)) (%py-sl-new () (first a) ()))
      ((null? (rest (rest a))) (%py-sl-new (first a) (first (rest a)) ()))
      ((null? (rest (rest (rest a))))
        (%py-sl-new (first a) (first (rest a)) (first (rest (rest a)))))
      (#t
        (Err raise (lit type)
          (Str8 append "slice expected at most 3 arguments, got "
            (python-str (python-length a))) ())))))

; s.indices(len) resolves the slice against a length: the same clamping the
; sequences get, answered as the triple rather than walked.
(def %py-sl-indices
  (fn (_ v n)
    (match
      ((not (eq? (python-num-py-type (python-boolnorm n)) (lit int)))
        (Err raise (lit type)
          (Str8 append "'" (Str8 append (python-class-name (python-type-of n))
            "' object cannot be interpreted as an integer")) ()))
      ((< n 0) (Err raise (lit value) "length should not be negative" ()))
      (#t
        (let ((st (if (null? (%py-sl-step v)) 1 (%py-sl-step v))))
          (if (= st 0)
            (Err raise (lit value) "slice step cannot be zero" ())
            (let ((b (%py-sl-bounds n (%py-sl-start v) (%py-sl-stop v) st)))
              (python-tuple-new (list (first b) (rest b) st)))))))))

(def %py-sl-eq
  (fn (_ a b)
    (if (%py-sl-is b)
      (if (%py-truthy (python-eq (%py-sl-start a) (%py-sl-start b)))
        (if (%py-truthy (python-eq (%py-sl-stop a) (%py-sl-stop b)))
          (%py-truthy (python-eq (%py-sl-step a) (%py-sl-step b)))
          #f)
        #f)
      #f)))

(def %py-sl-attr
  (fn (_ v name)
    (match
      ((Str8 =? name "start") (%py-sl-start v))
      ((Str8 =? name "stop") (%py-sl-stop v))
      ((Str8 =? name "step") (%py-sl-step v))
      (#t (python-class-row-attr %py-cls-slice v name "slice")))))

(def %py-sl-methods
  (list
    (pair "%ctor" %py-slice-ctor)
    (pair "indices" (fn (_ o n) (%py-sl-indices (python-native-of o) n)))
    (pair "__eq__"
      (fn (_ o other) (%py-sl-eq (python-native-of o) (python-native-of other))))
    (pair "start"
      (python-desc-new (lit property) (fn (_ o) (%py-sl-start (python-native-of o)))))
    (pair "stop"
      (python-desc-new (lit property) (fn (_ o) (%py-sl-stop (python-native-of o)))))
    (pair "step"
      (python-desc-new (lit property) (fn (_ o) (%py-sl-step (python-native-of o)))))))

(def %py-cls-slice
  (python-class-new "slice" python-cls-object %py-sl-methods "slice"))

(def %py-sl-bool?
  (fn (self xs)
    (match
      ((null? xs) #f)
      ((eq? (first xs) #t) #t)
      ((eq? (first xs) #f) #t)
      (#t (self (rest xs))))))
(def %py-sl-bad?
  (fn (self xs)
    (match
      ((null? xs) #f)
      ((null? (first xs)) (self (rest xs)))
      ((python-obj-is (first xs)) (self (rest xs)))
      ((eq? (python-num-py-type (python-boolnorm (first xs))) (lit int)) (self (rest xs)))
      (#t #t))))

(def %py-slice
  (fn (_ obj start stop step)
    (let ((st (if (null? step) 1 step)))
      (match
        ; A CLASS TAKES THE SLICE ITSELF.  Its __getitem__ is a one-argument
        ; call, and the argument is the object above -- which is why the object
        ; exists.
        ((if (python-obj-is obj)
           (%py-user-fn? (%py-method-find (python-obj-class obj) "__getitem__"))
           #f)
          ((python-dunder obj "__getitem__") (%py-sl-new start stop step)))
        ; a deque is indexed but never sliced
        ((python-dq-is obj)
          (Err raise (lit type) "sequence index must be integer, not 'slice'" ()))
        ; a sequence's slice bounds are ints or None; a dict's slice is a
        ; key, and an instance checks the value it carries
        ((if (python-dict? obj) #f
           (if (python-obj-is obj) #f (%py-sl-bad? (list start stop step))))
          (Err raise (lit type)
            "slice indices must be integers or None or have an __index__ method" ()))
        ; True and False bound a slice as 1 and 0
        ((%py-sl-bool? (list start stop step))
          (%py-slice obj (python-boolnorm start) (python-boolnorm stop) (python-boolnorm step)))
        ((= st 0) (Err raise (lit value) "slice step cannot be zero" ()))
        ((%py-range-is obj) (%py-range-slice obj start stop st))
        ((python-str-is obj)
          (let ((l (python-str-cps obj)))
            (python-str-new (%py-sl-pick l (%py-slice-idxs (pb-len l) start stop st) ()))))
        ((python-bytes-is obj)
          (let ((l (python-bytes-list obj)))
            ((if (python-barr-is obj) %py-barr-new python-bytes-new)
              (%py-sl-pick l (%py-slice-idxs (pb-len l) start stop st) ()))))
        ((python-mv-is obj) (python-mv-slice obj start stop step))
        ((%py-list-is obj)
          (python-list-new
            (%py-sl-pick (%py-list-peek obj)
              (%py-slice-idxs (%py-list-count obj) start stop st) ())))
        ((python-tuple-is obj)
          (python-tuple-new
            (%py-sl-pick (python-tuple-elems obj)
              (%py-slice-idxs (python-length (python-tuple-elems obj)) start stop st) ())))
        ; A builtin's subclass slices the value it carries and answers the
        ; builtin's type -- sys.version_info[:2] is a plain tuple -- unless its
        ; class writes a __getitem__ of its own.
        ((if (python-obj-is obj)
           (if (null? (python-obj-native obj))
             #f
             (not (%py-user-fn? (%py-method-find (python-obj-class obj) "__getitem__"))))
           #f)
          (%py-slice (python-obj-native obj) start stop step))
        ; A DICT IS NOT A SEQUENCE: its subscript is a key lookup, so a slice
        ; there is a key like any other -- and one that is usually missing.
        ((python-dict? obj) (%py-dget obj (%py-sl-new start stop step)))
        (#t (Err raise (lit type) "unhashable type: 'slice'" ()))))))

(python-sweep!)
; Each of these was a bare function until the corpus asked to subclass one.
(def %py-cls-map       (python-class-new "map"       python-cls-object (%py-lazy-methods %py-map)       "map"))
(def %py-cls-filter    (python-class-new "filter"    python-cls-object (%py-lazy-methods %py-filter)    "filter"))
(def %py-cls-zip       (python-class-new "zip"       python-cls-object (%py-lazy-methods %py-zip)       "zip"))
(def %py-cls-enumerate (python-class-new "enumerate" python-cls-object (%py-lazy-methods %py-enumerate) "enumerate"))
(def %py-cls-reversed  (python-class-new "reversed"  python-cls-object (%py-lazy-methods %py-reversed)  "reversed"))
; NOT EVERY BUILTIN IS AN ACCEPTABLE BASE.  CPython refuses `class X(range)`
; and `class X(bool)` outright -- "type 'range' is not an acceptable base
; type" -- so the marker below says so, under a key no Python name can spell.
; A range is a PY-RANGE value, never an instance, so its rows read it as is.
(def %py-cls-range
  (python-class-new "range" python-cls-object
    (list
      (pair "%final" #t)
      (pair "%ctor" %py-range)
      (pair "count" (fn (_ r x) (%py-range-count r x)))
      (pair "index" (fn (_ r x) (%py-range-index r x)))
      (pair "__iter__" (fn (_ r) (%py-range-iter r)))
      (pair "__reversed__" (fn (_ r) (%py-range-reversed r)))
      (pair "__len__" (fn (_ r) (%py-len r)))
      (pair "__contains__" (fn (_ r x) (%py-range-has? r x)))
      (pair "__getitem__" (fn (_ r i) (%py-index r i))))
    "range"))
(def %py-cls-range-iterator
  (python-class-new "range_iterator" python-cls-object (list (pair "%final" #t))
    "range_iterator"))

; --- what dir() lists for a builtin type ---------------------------------------
;
; A BUILTIN TYPE'S METHODS ARE NOT ROWS ON ITS CLASS.  A list's `append` is
; reached by type, at the seam (%py-list-attr and its siblings), so walking the
; class finds only the protocol rows.  So each table below is CPython 3.14's
; public names for one type, a fact about Python and not about this runtime,
; and dir() lists a name only when this runtime's own lookup answers it on an
; empty value of the type, built by the type's %ctor.  A table cannot then
; claim a method the seam lacks, and the seam stays the one place a method is
; written.
(def %py-dir-public
  (list
    (pair %py-cls-str
      (list "capitalize" "casefold" "center" "count" "encode" "endswith" "expandtabs" "find"
            "format" "format_map" "index" "isalnum" "isalpha" "isascii" "isdecimal" "isdigit"
            "isidentifier" "islower" "isnumeric" "isprintable" "isspace" "istitle" "isupper"
            "join" "ljust" "lower" "lstrip" "maketrans" "partition" "removeprefix" "removesuffix"
            "replace" "rfind" "rindex" "rjust" "rpartition" "rsplit" "rstrip" "split"
            "splitlines" "startswith" "strip" "swapcase" "title" "translate" "upper" "zfill"))
    (pair %py-cls-list
      (list "append" "clear" "copy" "count" "extend" "index" "insert" "pop" "remove"
            "reverse" "sort"))
    (pair python-cls-tuple (list "count" "index"))
    (pair python-cls-dict
      (list "clear" "copy" "fromkeys" "get" "items" "keys" "pop" "popitem" "setdefault"
            "update" "values"))
    (pair %py-cls-set
      (list "add" "clear" "copy" "difference" "difference_update" "discard" "intersection"
            "intersection_update" "isdisjoint" "issubset" "issuperset" "pop" "remove"
            "symmetric_difference" "symmetric_difference_update" "union" "update"))
    (pair %py-cls-frozenset
      (list "copy" "difference" "intersection" "isdisjoint" "issubset" "issuperset"
            "symmetric_difference" "union"))
    (pair %py-cls-bytes
      (list "capitalize" "center" "count" "decode" "endswith" "expandtabs" "find" "fromhex"
            "hex" "index" "isalnum" "isalpha" "isascii" "isdigit" "islower" "isspace" "istitle"
            "isupper" "join" "ljust" "lower" "lstrip" "maketrans" "partition" "removeprefix"
            "removesuffix" "replace" "rfind" "rindex" "rjust" "rpartition" "rsplit" "rstrip"
            "split" "splitlines" "startswith" "strip" "swapcase" "title" "translate" "upper"
            "zfill"))
    (pair %py-cls-bytearray
      (list "append" "capitalize" "center" "clear" "copy" "count" "decode" "endswith"
            "expandtabs" "extend" "find" "fromhex" "hex" "index" "insert" "isalnum" "isalpha"
            "isascii" "isdigit" "islower" "isspace" "istitle" "isupper" "join" "ljust" "lower"
            "lstrip" "maketrans" "partition" "pop" "remove" "removeprefix" "removesuffix"
            "replace" "resize" "reverse" "rfind" "rindex" "rjust" "rpartition" "rsplit" "rstrip"
            "split" "splitlines" "startswith" "strip" "swapcase" "title" "translate" "upper"
            "zfill"))
    (pair %py-cls-int
      (list "as_integer_ratio" "bit_count" "bit_length" "conjugate" "denominator" "from_bytes"
            "imag" "is_integer" "numerator" "real" "to_bytes"))
    (pair %py-cls-float
      (list "as_integer_ratio" "conjugate" "from_number" "fromhex" "hex" "imag" "is_integer"
            "real"))
    (pair %py-cls-complex (list "conjugate" "from_number" "imag" "real"))))

(def %py-dir-answers
  (fn (self v names acc)
    (if (null? names)
      acc
      (self v (rest names)
        (if (guard (e #f) (%seq (%py-getattr v (first names)) #t))
          (pair (first names) acc)
          acc)))))

; The public names of builtin class C that this runtime answers, onto ACC; a
; class with no table, or whose %ctor will not build an empty value, adds none.
(def %py-dir-builtin
  (fn (self c acc)
    (let ((row (%py-dir-row c %py-dir-public)))
      (if (null? row)
        acc
        (let ((bc (python-alist-find "%ctor" (%py-class-methods c))))
          (let ((v (guard (e %py-dir-public) ((rest bc)))))
            (if (same? v %py-dir-public) acc (%py-dir-answers v (rest row) acc))))))))
(def %py-dir-row
  (fn (self c rows)
    (match
      ((null? rows) ())
      ((same? (first (first rows)) c) (first rows))
      (#t (self c (rest rows))))))
