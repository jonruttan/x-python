; # x-python -- Python on x-lang
;
; ## lib/python/runtime-call.x -- keyword calls, super, sets, and the rendering builtins
;
; @description Calling with keywords against a signature registry, super()'s MRO
;   walk, the set surface, and the builtins that render or inspect.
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

; --- Keyword calls -----------------------------------------------------------
;
; A PYTHON FUNCTION IS A PLAIN x CLOSURE, and a closure does not know its
; parameter names.  So every def registers its signature here, keyed by the
; closure itself -- (name names nreq has-rest) -- and a keyword call looks it
; up, arranges the keywords into positional slots, and applies.  A slot left
; empty between given arguments carries python-dflt, which the callee's python-opt
; prelude reads as "take the default".
(module python/core)
(def %py-sig-of
  (fn (_ f)
    (def go
      (fn (self rows)
        (if (null? rows) ()
          ; same?, NOT eq?: eq? compares the value slot, and every closure's
          ; is the same, so eq? calls any two functions equal
          (if (same? (first (first rows)) f) (rest (first rows)) (self (rest rows))))))
    (go (first %py-sigs))))
; a method's signature seen from its object: self is already supplied
(def %py-sig-shift
  ; A METHOD'S SIGNATURE WITHOUT ITS self, for a call through the class.  The
  ; **name travels with it: dropping the field here is how `C(1, k=2)` came
  ; back saying __init__ got an unexpected keyword argument it had declared.
  ; One that names no self, `def m(*args)`, has it as the first of its *args,
  ; and its signature has nothing to drop.
  (fn (_ sig)
    (if (null? (List ref 1 sig))
      sig
      (list (first sig) (rest (List ref 1 sig)) (- (List ref 2 sig) 1)
        (List ref 3 sig)
        (if (> (python-length sig) 4) (List ref 4 sig) ())
        (if (> (python-length sig) 5) (List ref 5 sig) ())
        (if (> (python-length sig) 6) (List ref 6 sig) ())))))
(def python-drop
  (fn (self l k) (if (= k 0) l (if (null? l) () (self (rest l) (python-fx- k 1))))))
(def python-list-cat
  (fn (self a b) (if (null? a) b (pair (first a) (self (rest a) b)))))
; f() takes from NREQ to N positional arguments but M were given -- or, with
; no defaults, f() takes N positional arguments but M were given.  `more` is
; the tail past the required names, without the keyword box.
(def %py-arity!
  (fn (_ fname more0 nreq ndflts)
    (let ((more (%py-args-strip-kw (python-drop more0 nreq))))
      (if (> (python-length more) ndflts)
        (Err raise (lit type)
          (Str8 append fname
            (Str8 append (%py-takes-text nreq ndflts)
              (%py-given-text (+ nreq (python-length more)))))
          ())
        ()))))
(def %py-takes-text
  (fn (_ nreq ndflts)
    (if (= ndflts 0)
      (Str8 append "() takes "
        (Str8 append (python-str nreq)
          (if (= nreq 1) " positional argument but " " positional arguments but ")))
      (Str8 append "() takes from "
        (Str8 append (python-str nreq)
          (Str8 append " to "
            (Str8 append (python-str (+ nreq ndflts)) " positional arguments but ")))))))
(def %py-given-text
  (fn (_ n) (Str8 append (python-str n) (if (= n 1) " was given" " were given"))))
(def %py-kw-error
  (fn (_ fname msg)
    (Err raise (lit type) (Str8 append (Str8 append fname "() ") msg) ())))
(def %py-kw-args
  (fn (_ sig pos kws)
    (def fname (first sig))
    (def names (List ref 1 sig))
    (def nreq (List ref 2 sig))
    (def has-rest (List ref 3 sig))
    ; the **name this function declares, if it declares one
    (def kwname (if (> (python-length sig) 4) (List ref 4 sig) ()))
    ; the keyword-only names: never filled by position, and read from the
    ; box by the callee's prelude
    (def kwonly (if (> (python-length sig) 5) (List ref 5 sig) ()))
    (def n (python-length names))
    (def npos (python-length pos))
    (def known?
      (fn (self k ns)
        (if (null? ns) #f (if (Str8 =? k (first ns)) #t (self k (rest ns))))))
    (def check
      (fn (self ks)
        (match
          ((null? ks) ())
          ((known? (first (first ks)) names) (self (rest ks)))
          ((known? (first (first ks)) kwonly) (self (rest ks)))
          ; A FUNCTION THAT DECLARES **kwargs TAKES THE REST rather than
          ; refusing them, which is the whole point of declaring it.
          ((null? kwname)
            (%py-kw-error fname
              (Str8 append (Str8 append "got an unexpected keyword argument '" (first (first ks))) "'")))
          (#t (self (rest ks))))))
    ; the keywords no parameter claimed, as dict rows
    (def spare
      (fn (self ks acc)
        (if (null? ks)
          (python-reverse acc)
          (if (known? (first (first ks)) names)
            (self (rest ks) acc)
            ; the name crosses over: these rows become the **kwargs DICT, and
            ; a dict's keys are strs (see %py-dict-kwargs)
            (self (rest ks)
              (pair (pair (python-str-of-x (first (first ks))) (rest (first ks))) acc))))))
    (def slot
      (fn (_ i)
        (let ((nm (List ref i names)))
          (let ((kw (python-alist-find nm kws)))
            (if (null? kw)
              (if (< i npos)
                (List ref i pos)
                (if (< i nreq)
                  (%py-kw-error fname
                    (Str8 append (Str8 append "missing 1 required positional argument: '" nm) "'"))
                  python-dflt))
              (if (< i npos)
                (%py-kw-error fname
                  (Str8 append (Str8 append "got multiple values for argument '" nm) "'"))
                (rest kw)))))))
    (def build
      (fn (self i acc)
        (if (>= i n) (python-reverse acc) (self (+ i 1) (pair (slot i) acc)))))
    (check kws)
    (if (if (> npos n) (not has-rest) #f)
      (Err raise (lit type)
        (Str8 append fname
          (Str8 append (%py-takes-text n 0) (%py-given-text npos)))
        ())
      (let ((base (python-list-cat (build 0 ()) (python-drop pos n))))
        (if (if (null? kwname) (null? kwonly) #f)
          base
          ; the box goes last, where the prelude reads it
          (python-list-cat base (list (%py-kwbox (python-dict-new (spare kws ()))))))))))
; The keyword list a call sends, with every `**d` merged onto what was written
; by name.  A later spelling wins, which is what Python does when a name is
; given twice by different spellings.
(def %py-kw-spread
  (fn (_ written dicts)
    (%py-kw-spread-go written dicts)))
(def %py-kw-spread-go
  (fn (self acc dicts)
    (if (null? dicts)
      acc
      (self (%py-kw-put-rows acc (%py-mapping-rows (first dicts))) (rest dicts)))))
; The rows of a `**` argument: a dict's entries, or for any other object the
; mapping protocol -- each key from keys(), its value by subscript.
(def %py-mapping-rows
  (fn (_ d)
    (if (python-dict? d)
      (python-dict-entries d)
      (%py-rows-by-key d (python-iter-elems ((%py-getattr d "keys"))) ()))))
(def %py-rows-by-key
  (fn (self d keys acc)
    (if (null? keys) (python-reverse acc)
      (self d (rest keys) (pair (pair (first keys) (%py-index d (first keys))) acc)))))
; A `**dict` key is a str and a keyword name is the platform's string, so the
; key crosses over on the way in.  A name already given -- by an earlier `**`
; or written out -- is a TypeError, as in Python.
(def %py-kw-put-rows
  (fn (self acc rows)
    (if (null? rows)
      acc
      (let ((k (first (first rows))))
        (if (not (python-str-is k))
          (Err raise (lit type) "keywords must be strings" ())
          (let ((name (ps->x (python-str-cps k))))
            (if (not (null? (python-alist-find name acc)))
              (Err raise (lit type)
                (Str8 append "got multiple values for keyword argument '"
                  (Str8 append name "'")) ())
              (self (%py-attr-put acc name (rest (first rows))) (rest rows)))))))))

(def %py-kwcall
  (fn (_ f pos kws)
    (match
      ; a `**` that spread nothing leaves a plain call: f(*a, **{}) is f(*a),
      ; and a callee that takes no keywords still takes it
      ((null? kws) (%py-apply-any f pos))
      ((same? f %py-print) (%py-print-kw pos kws))
      ((if (same? f %py-min) #t (same? f %py-max)) (%py-minmax-kw f pos kws))
      ; dict(a=1): the keywords are the entries.  A subclass whose constructor
      ; is dict's and that writes no __init__ is built from that dict, the way
      ; D({"a": 1}) is.
      ; a metaclass's __call__ takes the keywords by its own signature
      ((not (null? (%py-meta-row-of f "__call__")))
        (%py-kwcall (%py-meta-get (rest (%py-meta-row-of f "__call__")) f "__call__") pos kws))
      ((%py-class-is f) (%py-kwcall-class f pos kws))
      ; a bound method: its function's signature, with self already supplied
      ((%py-bound-is f)
        (let ((sig (%py-sig-of (%py-bound-fn f))))
          (if (null? sig)
            (Err raise (lit type) "this callable takes no keyword arguments" ())
            (apply (%py-bound-fn f)
              (pair (%py-bound-self f) (%py-kw-args (%py-sig-shift sig) pos kws))))))
      ((not (if (%py-fn-is f) #t (python-obj-is f))) (%py-call-refuse f))
      ; an instance is called through its class's __call__, keywords and all:
      ; partial(f, x=1) is an instance, and so is anything with a __call__
      ((if (python-obj-is f) (null? (%py-sig-of f)) #f)
        (let ((call (guard (_ ()) (%py-getattr f "__call__"))))
          (if (null? call) (%py-call-refuse f) (%py-kwcall call pos kws))))
      (#t
        (let ((sig (%py-sig-of f)))
          (if (null? sig)
            (Err raise (lit type) "this callable takes no keyword arguments" ())
            (apply f (%py-kw-args sig pos kws))))))))
; the str methods that take keywords, and their parameter names; a slot a
; keyword call leaves empty is None, which is every one of these defaults
(def %py-str-kw-names
  (fn (_ name)
    (if (if (Str8 =? name "split") #t (Str8 =? name "rsplit")) (list "sep" "maxsplit")
      (if (Str8 =? name "splitlines") (list "keepends")
        (if (Str8 =? name "expandtabs") (list "tabsize")
          ())))))
(def %py-none-holes
  (fn (self l)
    (if (null? l) () (pair (if (same? (first l) python-dflt) () (first l)) (self (rest l))))))
; A class called with keywords, the way type calls one.
(def %py-kwcall-class
  (fn (_ f pos kws)
    (match
      ; dict(a=1): the keywords are the entries.  A subclass whose constructor
      ; is dict's and that writes no __init__ is built from that dict, the way
      ; D({"a": 1}) is.
      ((if (same? (%py-inherited-ctor f) %py-dict-ctor) (not (%py-init-below-ctor? f)) #f)
        (let ((d (if (null? pos) (python-dict-new ()) (%py-dict-ctor (first pos)))))
          (%seq (%py-dict-merge! d (python-dict-new (%py-dict-kwargs kws)))
            (if (same? f python-cls-dict) d (%py-instantiate-plain f (list d))))))
      (#t
        (let ((ctor (python-alist-find "%ctor" (%py-class-methods f))))
          (let ((csig (if (null? ctor) () (%py-sig-of (rest ctor)))))
            (if (not (null? csig))
              (apply (rest ctor) (%py-kw-args csig pos kws))
              ; a class with a constructor of its own is called through it and
              ; never runs an __init__, so only one without is asked for one
              (let ((init (if (null? ctor) (%py-method-find f "__init__") ())))
                (let ((sig (if (null? init) () (%py-sig-of init))))
                  (if (null? sig)
                    (Err raise (lit type)
                      (Str8 append (python-class-name f) "() takes no keyword arguments") ())
                    ; the class's own call door, direct: apply would reach it
                    ; through PY-CLASS's handler, dearer (see %py-apply-any)
                    (%py-instantiate-plain f (%py-kw-args (%py-sig-shift sig) pos kws))))))))))))

(def %py-kwcall-attr
  (fn (_ obj name pos kws)
    ; d.update(a=1) merges the keywords
    (match
      ; nothing spread is a plain call, as in %py-kwcall
      ((null? kws) (%py-apply-any (%py-getattr obj name) pos))
      ((if (python-dict? obj) (Str8 =? name "update") #f)
        (let ((d obj))
          (%seq (if (null? pos) () (%py-dict-merge! d (first pos)))
            (%py-dict-merge! d (python-dict-new (%py-dict-kwargs kws))))))
      ((python-list? obj)
        (let ((names (%py-list-kw-names name)))
          (if (null? names)
            (Err raise (lit type)
              (Str8 append (Str8 append "list." name) "() takes no keyword arguments") ())
            (apply (%py-list-attr obj name)
              (%py-none-holes (%py-kw-args (list name names 0 #f) pos kws))))))
      ((python-str-is obj)
        (if (Str8 =? name "format")
          ; the template crosses over and the result crosses back -- the brace
          ; engine works in platform strings from end to end
          (python-str-of-x (%py-strformat-kw (ps->x (python-str-cps obj)) pos kws))
          (let ((names (%py-str-kw-names name)))
            (if (null? names)
              (Err raise (lit type)
                (Str8 append (Str8 append "str." name) "() takes no keyword arguments") ())
              (apply (%py-str-attr obj name)
                (%py-none-holes
                  (%py-kw-args (list (Str8 append "str." name) names 0 #f) pos kws)))))))
      ((python-obj-is obj)
        (let ((m (%py-method-find (python-obj-class obj) name)))
          (let ((sig (if (null? m) () (%py-sig-of m))))
            (if (null? sig)
              (%py-kwcall (%py-getattr obj name) pos kws)
              (apply m (pair obj (%py-kw-args (%py-sig-shift sig) pos kws)))))))
      ; SUPER HAS TO BE ASKED THE SAME WAY.  Reaching it through %py-getattr
      ; answers a BOUND method, and a bound method is a new closure with no
      ; signature of its own -- so `super().__init__(**kw)` came back saying
      ; the callable takes no keyword arguments, which it plainly did.
      ((%py-super-is obj)
        (let ((m (%py-method-find (%py-class-base (%py-super-from obj)) name)))
          (let ((sig (if (null? m) () (%py-sig-of m))))
            (if (null? sig)
              (%py-kwcall (%py-getattr obj name) pos kws)
              (apply m
                (pair (%py-super-self obj)
                  (%py-kw-args (%py-sig-shift sig) pos kws)))))))
      (#t (%py-kwcall (%py-getattr obj name) pos kws)))))
(def %py-splat
  (fn (_ . segs)
    (def cat
      (fn (self ss)
        (if (null? ss) ()
          (if (null? (first ss)) (self (rest ss))
            (pair (first (first ss)) (self (pair (rest (first ss)) (rest ss))))))))
    (cat segs)))
(def %py-tuple? (fn (_ v) (python-tuple-is v)))

(python-sweep!)
; Unpacking is a count and a walk: `a, b = f()` is how a Python function
; returns two things, and Python is strict about the count.  A tuple or a list
; is counted whole; any other iterable is read one value past the count and no
; further, as CPython reads it, so a generator is never run to its end.
(def %py-unpack
  (fn (_ v n)
    (match
      ((python-tuple-is v) (%py-unpack-counted (python-tuple-elems v) n))
      ((python-list? v) (%py-unpack-counted (python-list-elems v) n))
      (#t (%py-unpack-pulled (%py-unpack-source v) n 0 ())))))
(def %py-unpack-counted
  (fn (_ es n)
    (let ((got (python-length es)))
      (match
        ((< got n) (%py-unpack-short n got))
        ((> got n) (%py-unpack-refuse "too many" (%number->str n) (%py-unpack-got got)))
        (#t es)))))
(def %py-unpack-pulled
  (fn (self src n i acc)
    (if (= i n)
      (if (same? (%py-iter-pull! src) %py-gen-done)
        (python-reverse acc)
        ; an iterator's length is not known, so CPython names no count
        (%py-unpack-refuse "too many" (%number->str n) ""))
      (let ((v (%py-iter-pull! src)))
        (if (same? v %py-gen-done)
          (%py-unpack-short n i)
          (self src n (+ i 1) (pair v acc)))))))
(def %py-unpack-short
  (fn (_ n got)
    (%py-unpack-refuse "not enough" (%number->str n) (%py-unpack-got got))))
(def %py-unpack-got (fn (_ got) (Str8 append ", got " (%number->str got))))
; too many values to unpack (expected 2, got 3): `expected` and `got` are text
(def %py-unpack-refuse
  (fn (_ what expected got)
    (Err raise (lit value)
      (Str8 append what
        (Str8 append " values to unpack (expected "
          (Str8 append expected (Str8 append got ")"))))
      ())))
; an iterable to pull from, or CPython's refusal naming what it is not
(def %py-unpack-source
  (fn (_ v)
    (%py-iter-open v
      (Str8 append "cannot unpack non-iterable "
        (Str8 append (python-class-name (python-type-of v)) " object")))))

; `a, *b, c = v`: before values, a list of the middle, after values -- every
; value read, since the star takes what the others leave
(def %py-unpack-star
  (fn (_ v before after)
    (let ((es (match
                ((python-tuple-is v) (python-tuple-elems v))
                ((python-list? v) (python-list-elems v))
                (#t (%py-unpack-drain (%py-unpack-source v) ())))))
      (let ((got (python-length es)) (least (+ before after)))
        (if (< got least)
          (%py-unpack-refuse "not enough" (Str8 append "at least " (%number->str least))
            (%py-unpack-got got))
          (let ((tail (python-drop es before)))
            (python-list-cat (python-take-n es before ())
              (pair (python-list-new (python-take-n tail (- got least) ()))
                (python-drop tail (- got least))))))))))
(def %py-unpack-drain
  (fn (self src acc)
    (let ((v (%py-iter-pull! src)))
      (if (same? v %py-gen-done) (python-reverse acc) (self src (pair v acc))))))

; --- super() -----------------------------------------------------------------
;
; `super()` STARTS FROM THE CLASS THE METHOD WAS WRITTEN IN, not from the
; instance's class.  That is Python's rule and it is not a detail: in
;
;   class Dog(Animal):
;       def speak(self): return super().speak()
;
; the instance is a Dog, so looking up `speak` from the instance's class finds
; Dog's own override and calls it again -- forever.  Starting from Dog and
; searching its BASE finds Animal's.
;
; The parser supplies the class, because Python's zero-argument `super()` is
; LEXICAL: it means the class whose body the call is written in.  Nothing about
; the object at run time can tell you that, which is why CPython gives methods a
; `__class__` cell rather than working it out from `self`.
(def %py-super
  (fn (_ cls obj)
    (if (not (%py-class-is cls))
      (Err raise (lit type) "super(): no class" ())
      (%py-super-new cls obj))))

(def %py-super-attr
  (fn (_ sup name)
    ; In a classmethod the super self is a class below the one super starts
    ; from: a method then comes back unbound, and a classmethod binds that
    ; class, as a lookup through the class would.
    (def obj (%py-super-self sup))
    (def cls? (if (%py-class-is obj) (python-subclass? obj (%py-super-from sup)) #f))
    (def owner (if cls? obj (python-type-of obj)))
    (let ((base (%py-class-base (%py-super-from sup))))
      (if (null? base)
        (Err raise (lit attribute)
          (Str8 append (Str8 append "'super' object has no attribute '" name) "'")
          ())
        (let ((m (%py-method-find base name)))
          (match
            ((null? m)
              (Err raise (lit attribute)
                (Str8 append
                  (Str8 append "'super' object has no attribute '" name) "'")
                ()))
            ; WHAT COMES BACK THROUGH super IS WHAT COMES BACK THROUGH THE
            ; INSTANCE: a class ATTRIBUTE is its value, not a method to bind --
            ; `super().bar` where bar = 123 answered #<fn> before, because
            ; everything found was bound.  The three built-in descriptors keep
            ; their meanings here too.
            ((%py-desc-is m)
              (let ((f (%py-desc-fn m)) (k (%py-desc-py-type m)))
                (match
                  ((eq? k (lit static)) f)
                  ((eq? k (lit classmethod)) (%py-bound-new f owner))
                  (cls? m)
                  (#t (%py-prop-get m obj name)))))
            ((%py-desc-get? m) ((python-dunder m "__get__") (if cls? () obj) owner))
            ((not (%py-fn-is m)) m)
            ; __new__ comes back unbound whatever the self, as the instance
            ; path reads it: CPython makes it a staticmethod
            ((if cls? #t (Str8 =? name "__new__")) m)
            (#t (%py-bound-new m obj))))))))

; --- Builtins that render ----------------------------------------------------
;
; `str` and `repr` need a value AS A STRING, and %py-write only emits -- the
; comment above it says so, and says why: rendering a number would need a
; number-to-string conversion this layer does not have.
;
; It does not need one.  `(prim-ref 'io 'write-to-str)` runs the writer with its
; sink redirected into a string, so a container's write handler -- and the
; callback into %py-write it makes for each element -- lands in the string
; instead of on stdout.  Nested containers come out right for free, because the
; same handlers do the same work.
;
; STRINGS ARE THE EXCEPTION, both ways.  x writes a string with double quotes;
; Python's repr uses single, and its str uses none at all.  That difference is
; the whole distinction between the two builtins, so it is stated here rather
; than pushed into the writer.
(import x/core/doors io-write-to-str)
(def %py-write-to-str io-write-to-str)

; THE INTERNAL str, AND IT ALWAYS ANSWERS A PLATFORM STRING.  Every caller is
; measuring or appending with Str8 -- an error message, a format field's
; padding and precision -- so answering the str UNCHANGED for a str argument
; (which this did) handed `Str8 length` a PY-TEXT and died with "not a string"
; in the middle of str.format.  str() the builtin is %py-str-ctor, and THAT is
; where a str argument comes back untouched, NUL and all.
;
; So a NUL-bearing str raises here, like at every other crossing: a format
; field is built as a platform string and cannot carry one.
(def python-str
  (fn (_ v)
    (match
      ((python-str-is v) (ps->x (python-str-cps v)))
      ((%py-fn-is v) (%py-fn-repr v))
      ((%py-bound-is v) (%py-bound-repr v))
      ; ALREADY TEXT, AND ALREADY THE PLATFORM'S.  A conversion has run ahead
      ; of this in the format path -- %py-fmtfield's !r and !s hand their
      ; answer on as a platform string -- and the last branch would `write` it,
      ; which QUOTES it: `f'{x=}'` came out as `x="7"`.  On main this branch
      ; did not need to exist, because a str WAS one of these.
      ((str? v) v)
      ((null? v) "None")
      ((eq? v #t) "True")
      ((eq? v #f) "False")
      ((%py-float-is v) (%py-frepr v))
      ((python-complex-is v) (%py-crepr v))
      ; str(e) is the MESSAGE, the same rule %py-write states for print(e)
      ((Err err? v) (v msg))
      ((python-obj-is v) (python-text->x (%py-obj-str v)))
      (#t (%py-write-to-str v)))))

; A STRING'S repr IS PYTHON'S: single quotes unless the text holds a single
; quote and no double, backslash and the chosen quote escaped, \n \r \t by
; name, any other control character (and DEL) as \xhh, everything else as
; itself -- non-ASCII bytes pass through untouched, which is Python 3's
; choice for printable text.
(def %py-hex2
  (fn (_ n) (Str8 append (Str8 sub (Num quotient n 16) 1 "0123456789abcdef") (Str8 sub (Num modulo n 16) 1 "0123456789abcdef"))))
(def %py-str-repr
  (fn (_ v)
    (let ((l (python-str-cps v)))
      (let ((q (if (if (%pb-in? (list 39) l) (not (%pb-in? (list 34) l)) #f) 34 39)))
        (let ((qs (python-list->string (list (%py-int->char q)))))
          (Str8 append qs (Str8 append (%py-str-repr-go l q "") qs)))))))

; A CODE POINT SHOWS AS ITSELF unless it cannot: the quote in use, a
; backslash, the three named controls, and anything below space as \xhh --
; which is how a NUL shows, now that one can be here.  Everything from space
; up goes out as its utf-8, so a repr keeps its accents and its emoji.
; The characters below 256 a repr writes as \xhh: C0 and DEL, which the note
; above names, and past them the C1 controls, the no-break space and the soft
; hyphen -- the Latin-1 half of what str.isprintable() refuses.
(def %py-repr-hidden?
  (fn (_ c)
    (match
      ((< c 32) #t)
      ((< c 127) #f)
      ((<= c 160) #t)
      (#t (= c 173)))))

(def %py-str-repr-go
  (fn (self l q acc)
    (if (null? l) acc
      (let ((c (first l)))
        (self (rest l) q
          (Str8 append acc
            (match
              ((= c 92) "\\\\")
              ((= c q) (Str8 append "\\" (python-list->string (list (%py-int->char c)))))
              ((= c 10) "\\n")
              ((= c 13) "\\r")
              ((= c 9) "\\t")
              ; DEL IS A CONTROL CHARACTER TOO, and the note above this function
              ; always said so ("any other control character (and DEL) as
              ; \xhh") -- the test just read `< 32` and let 0x7f through as
              ; itself, which prints as nothing at all.
              ((%py-repr-hidden? c) (Str8 append "\\x" (%py-hex2 c)))
              ; a lone surrogate prints as nothing a terminal can show, so
              ; Python writes the \u escape that names it
              ((if (>= c 55296) (<= c 57343) #f)
                (Str8 append "\\u"
                  (Str8 append (%py-hex2 (Num quotient c 256)) (%py-hex2 (% c 256)))))
              (#t (pb->str (ps-enc1 c))))))))))

(python-sweep!)
; <function NAME at 0xADDR>: the name is the signature's, the address is the
; identity every function already has for hashing.
(def %py-fn-repr
  (fn (_ v)
    (let ((sig (%py-sig-of v)))
      (Str8 append "<function "
        (Str8 append (if (null? sig) "?" (first sig))
          (Str8 append " at "
            (Str8 append (python-str (%py-hex (%py-id v))) ">")))))))

; <bound method CLASS.NAME of REPR>: the class is the receiver's, or the
; receiver itself when a classmethod was bound to a class.
(def %py-bound-repr
  (fn (_ v)
    (let ((m (%py-bound-fn v)) (self (%py-bound-self v)))
      (let ((sig (%py-sig-of m)))
        (Str8 append "<bound method "
          (Str8 append
            (if (%py-class-is self) (python-class-name self)
              (if (python-obj-is self) (python-class-name (python-obj-class self)) "?"))
            (Str8 append "."
              (Str8 append (if (null? sig) "?" (first sig))
                (Str8 append " of " (Str8 append (python-repr-of self) ">"))))))))))

; The attributes a bound method answers for: its name, its receiver, and the
; function underneath.
(def %py-bound-attr
  (fn (_ v name)
    (match
      ((Str8 =? name "__self__") (%py-bound-self v))
      ((Str8 =? name "__func__") (%py-bound-fn v))
      ((Str8 =? name "__name__")
        (let ((sig (%py-sig-of (%py-bound-fn v))))
          (if (null? sig)
            (Err raise (lit attribute) "'method' object has no attribute '__name__'" ())
            (python-str-of-x (first sig)))))
      ; anything else is the function's, as CPython's method forwards it:
      ; m.__doc__, m.__wrapped__, m.__module__
      ((not (null? (%py-sig-of (%py-bound-fn v)))) (%py-getattr (%py-bound-fn v) name))
      (#t
        (Err raise (lit attribute)
          (Str8 append (Str8 append "'method' object has no attribute '" name) "'") ())))))

; A class's text, now that every helper it needs is defined: its metaclass's
; __repr__ when the program wrote one, <class '...'> otherwise.
(set! %py-class-text
  (fn (_ c)
    (let ((m (%py-meta-dunder c "__repr__")))
      (if (null? m)
        (Str8 append "<class '" (Str8 append (python-class-qualname c) "'>"))
        (python-str (m))))))

(def python-repr-of
  (fn (_ v)
    (match
      ((null? v) "None")
      ((eq? v #t) "True")
      ((eq? v #f) "False")
      ((python-str-is v) (%py-str-repr v))
      ((%py-fn-is v) (%py-fn-repr v))
      ((%py-bound-is v) (%py-bound-repr v))
      ((%py-float-is v) (%py-frepr v))
      ((python-complex-is v) (%py-crepr v))
      ((python-obj-is v) (python-text->x (%py-obj-repr v)))
      ((eq? v %py-Ellipsis) "Ellipsis")
      (#t (%py-write-to-str v)))))

; repr() the BUILTIN, against python-repr-of the internal one -- the same split
; str() makes just above, and for the same reason: every other caller of
; python-repr-of is appending its answer to a platform string.  A repr never
; carries a NUL out (%py-str-repr writes one as \x00), so this crossing is
; always safe.
(def %py-repr-builtin (fn (_ v) (python-str-of-x (python-repr-of v))))
; ascii(o): repr(o) with every non-ASCII character escaped
(def %py-ascii-builtin (fn (_ v) (python-str-of-x (%py-ascii-of v))))
; format(value, format_spec=''): what an f-string field with that spec
; makes, which is a class's own __format__ when it has one (%py-format-spec)
(def %py-format-builtin
  (fn (_ v . more)
    (let ((spec (if (null? more) (python-str-of-x "") (first more))))
      (if (not (python-str-is spec))
        (Err raise (lit type)
          (Str8 append "format() argument 2 must be str, not "
            (python-class-name (python-type-of spec))) ())
        (python-str-of-x (%py-format-spec v (ps->x (python-str-cps spec))))))))

; str(o) and repr(o) for an object: __str__ (falling back to __repr__) and
; __repr__, each answering a string; an exception instance's str is its
; message; the default is the <qualname object> form.
(def %py-obj-default-repr
  (fn (_ o)
    (if (python-subclass? (python-obj-class o) %py-exc-BaseException)
      (Str8 append (python-class-name (python-obj-class o))
        (Str8 append ": " (%py-exc-msg o)))
      (let ((n (python-obj-native o)))
        (if (null? n)
          (Str8 append "<" (Str8 append (python-class-qualname (python-obj-class o)) " object>"))
          (python-repr-of n))))))
(def %py-obj-repr
  (fn (_ o)
    (let ((m (python-dunder o "__repr__")))
      (if (null? m) (%py-obj-default-repr o) (m)))))
(def %py-obj-str
  (fn (_ o)
    (let ((m (python-dunder o "__str__")))
      (if (not (null? m))
        (m)
        (let ((r (python-dunder o "__repr__")))
          (if (not (null? r))
            (r)
            (if (python-subclass? (python-obj-class o) %py-exc-Exception)
              (%py-exc-msg o)
              (%py-obj-default-repr o))))))))

; `list(x)` takes anything iterable, which is exactly what `for` already asks
; for -- so it is the same function, wrapped.
; --- More builtins -----------------------------------------------------------
;
; bin/hex/oct share the format engine's base conversion, so the digits and
; the bigint path are stated once.  The SIGN GOES BEFORE THE PREFIX:
; bin(-15) is -0b1111, not 0b-1111.
(def %py-based-str
  (fn (_ v0 base pfx)
    (def v (%py-index-of v0))
    (if (not (eq? (python-num-py-type (python-boolnorm v)) (lit int)))
      (Err raise (lit type) "an integer is required" ())
      (let ((m (%py-fmt-base (python-boolnorm v) base #f)))
        ; bin/hex/oct ARE PYTHON-FACING and answer strs -- its only three
        ; callers are those builtins.  `bin(b)[:20]` slices the result, and a
        ; platform string is not a str, so the subscript fell past the string
        ; arm into the mapping one and complained "unhashable type: 'slice'"
        ; about a perfectly ordinary slice.
        (python-str-of-x
          (Str8 append (if (first m) "-" "") (Str8 append pfx (rest m))))))))
(def %py-bin (fn (_ v) (%py-based-str v 2 "0b")))
(def %py-hex (fn (_ v) (%py-based-str v 16 "0x")))
(def %py-oct (fn (_ v) (%py-based-str v 8 "0o")))

(def %py-divmod
  (fn (_ a b)
    (match
      ((if (python-num? a) (python-num? b) #f)
        (python-tuple-new (list (python-floordiv a b) (python-mod a b))))
      ((if (python-obj-is a) #t (python-obj-is b))
        (%py-binop a b "__divmod__" "__rdivmod__" "divmod()"))
      (#t (%py-op-refuse "divmod()" a b)))))

; A CLOSURE HAS NO PREDICATE, so its type handle is taken from one built
; here and compared -- the same trick the arithmetic seams use for float.
(def %py-th-fn (%py-typeof-prim (fn (_) ())))
(def %py-fn-is (fn (_ v) (eq? (%py-typeof-prim v) %py-th-fn)))
(def %py-callable
  (fn (_ v)
    (match
      ((%py-fn-is v) #t)
      ((%py-bound-is v) #t)
      ((%py-class-is v) #t)
      ((python-obj-is v) (not (null? (python-dunder v "__call__"))))
      (#t #f))))

; Every call goes through one door.  The engine applies a closure, and an
; instance through its type's call handler -- but anything else it answers as
; data: `1()` was the list (1), and a list called with no argument reached the
; handler that subscripts it and died on the missing index.  So a call asks
; first, and refuses in CPython's words.
;
; EACH CALLABLE VARIANT KEEPS ITS OWN ARM, though apply no longer needs them.
; Since x-lang#782 (v0.15.0) apply takes any value through its type's call
; handler, which for a class, an instance and a bound method is the code the
; arm calls -- reached through the door's value path, which looks the type
; up first.  (Heap count) around one call, arm against apply: a class 26,515
; objects against 27,551, an instance with __call__ 9,254 against 10,259, a
; bound method 5,089 against 5,953.  The refusal cannot move to the door at
; all: apply subscripts a list and answers an int as data, (apply 5 (list 1))
; being (5 1), so it is asking first that makes `1()` a TypeError.
(def %py-apply-any
  (fn (_ f args)
    (match
      ((%py-fn-is f) (apply f args))
      ((%py-class-is f) (python-instantiate f args))
      ; the object's own door, which asks __call__ or names the class
      ((python-obj-is f) (%py-obj-call f args))
      ; a bound method: the receiver goes first, then the arguments
      ((%py-bound-is f) (apply (%py-bound-fn f) (pair (%py-bound-self f) args)))
      (#t (%py-call-refuse f)))))
; the plain call the parser emits
(def %py-call
  (fn (_ f . args) (%py-apply-any f args)))
(def %py-call-refuse
  (fn (_ f)
    (Err raise (lit type)
      (Str8 append (Str8 append "'" (python-class-name (python-type-of f)))
        "' object is not callable")
      ())))

; id() is an IDENTITY TABLE, not an address: the engine hands out no
; addresses, and what Python promises is only that the number is unique and
; stable while the object lives.  Values are compared with same?, so two
; equal lists get two ids and one list gets one.
(def %py-ids (pair () ()))
(def %py-id
  (fn (_ v)
    (def go
      (fn (self rows)
        (if (null? rows) ()
          (if (same? (first (first rows)) v) (rest (first rows)) (self (rest rows))))))
    (let ((found (go (first %py-ids))))
      (if (not (null? found))
        found
        (let ((n (+ 4300000000 (* 16 (python-length (first %py-ids))))))
          (%seq (%set-first! %py-ids (pair (pair v n) (first %py-ids))) n))))))

; getattr's default catches ONLY AttributeError, as in Python
;
; AN ATTRIBUTE NAME IS A PLATFORM STRING INSIDE, a Python str outside.  The
; attribute tables are keyed by the platform's strings and compared with
; `Str8 =?`, so a name arriving from Python code has to cross over -- which is
; what this returns.  Its callers must USE that return: it reads like a pure
; assertion (the `!`), and it was one before str became a code point list, but
; passing the ORIGINAL value on from here hands `Str8 =?` a PY-TEXT and the
; lookup dies with "not a string" instead of answering.
(def %py-attr-name!
  (fn (_ n)
    (match
      ((python-str-is n) (ps->x (python-str-cps n)))
      ; ALREADY THE PLATFORM'S, AND SO ALREADY DONE.  These doors have two variants
      ; of caller: getattr/setattr/delattr/hasattr, where the name is a str the
      ; program computed, and the PARSER, where `del obj.x` read the name out of
      ; the source and never had a str to begin with.  Refusing the second variant
      ; made `del obj.x` raise "attribute name must be string" about a name that
      ; is right there in the statement.
      ((str? n) n)
      (#t (Err raise (lit type) "attribute name must be string" ())))))
(def %py-getattr3
  (fn (_ o n0 . d)
    (def n (%py-attr-name! n0))
    (if (null? d)
      (%py-getattr o n)
      (guard (e (if (%py-exc-match e %py-exc-AttributeError) (first d) (error e)))
        (%py-getattr o n)))))
(def %py-setattr3
  (fn (_ o n0 v)
    (def n (%py-attr-name! n0))
    (if (match ((python-obj-is o) #t) ((%py-class-is o) #t) ((%py-mod-is o) #t)
          (#t (not (null? (%py-sig-of o)))))
      (%py-setattr o n v)
      (Err raise (lit attribute) "object has no settable attributes" ()))))
(def %py-delattr
  (fn (_ o n0)
    (def n (%py-attr-name! n0))
    (if (%py-class-is o)
      ; a metaclass's __delattr__ takes `del C.x` first
      (let ((h (%py-meta-dunder o "__delattr__")))
        (if (null? h) (%py-class-del! o n) (%seq (h (python-str-of-x n)) ())))
      (%py-delattr-rest o n))))
; `del C.x`: the row leaves the class's own table; a builtin type refuses, as
; in Python
(def %py-class-del!
  (fn (_ o n)
      (match
        ((%py-class-builtin? o) (%py-immutable-type! "delete" o n))
        ((null? (python-alist-find n (%py-class-methods o)))
          (Err raise (lit attribute)
            (Str8 append (Str8 append "type object '" (python-class-name o))
              (Str8 append "' has no attribute '" (Str8 append n "'"))) ()))
        (#t (%seq (python-class-methods-set! o (%py-attr-drop (%py-class-methods o) n)) ())))))
; `del obj.x` on anything but a class
(def %py-delattr-rest
  (fn (_ o n)
    (if (not (python-obj-is o))
      (match
        ((%py-mod-is o) (%py-mod-del! o n))
        ((not (null? (%py-sig-of o))) (%py-fn-del! o (%py-sig-of o) n))
        (#t (Err raise (lit attribute) "object has no deletable attributes" ())))
      ; __delattr__ is the same hook on `del obj.x`, and it is PYTHON code: it
      ; takes the name as a str, not as the platform string the tables below are
      ; keyed by.  Built from the CROSSED name rather than from the argument,
      ; because the argument is a str from delattr() and a platform string from
      ; the parser -- only one of those is a value to hand to a Python method.
      ; object carries a __delattr__ as well, so the lookup always finds one:
      ; a class supplies a hook when what the walk finds is not object's
      ; default, and the default is the drop below.
      (let ((h (%py-method-find (python-obj-class o) "__delattr__")))
        (if (if (null? h) #f (not (same? h %py-object-delattr)))
          (%seq ((%py-bind-method h o) (python-str-of-x n)) ())
          (let ((d (%py-method-find (python-obj-class o) n)))
            (match
              ((%py-prop? d) (%py-prop-del d o n))
              ((%py-desc-delete? d) (%seq ((python-dunder d "__delete__") o) ()))
              (#t (%py-obj-drop-attr! o n)))))))))
(def %py-attr-drop
  (fn (self as n)
    (if (null? as) ()
      (if (Str8 =? (first (first as)) n)
        (self (rest as) n)
        (pair (first as) (self (rest as) n))))))

(python-sweep!)
; the explicit super(type, obj) form: unimplemented, and every argument
; signature the corpus passes is one Python itself rejects
; super(type, obj): the explicit form, the same record the zero-argument
; form builds from the class the parser supplies.  obj may be an instance
; of type or a subclass of it.
(def %py-super-args
  (fn (_ . a)
    (match
      ((if (null? a) #t (not (%py-class-is (first a))))
        (Err raise (lit type) "super() argument 1 must be a type" ()))
      ((null? (rest a))
        (Err raise (lit type) "super() argument 2 is required here" ()))
      (#t
        (let ((cls (first a)) (obj (first (rest a))))
          (if (if (python-obj-is obj) (python-subclass? (python-obj-class obj) cls)
                (if (%py-class-is obj) (python-subclass? obj cls) #f))
            (%py-super-new cls obj)
            (Err raise (lit type)
              "super(type, obj): obj must be an instance or subtype of type" ())))))))

(def %py-issubclass
  (fn (_ c b)
    (match
      ((not (%py-class-is c))
        (Err raise (lit type) "issubclass() arg 1 must be a class" ()))
      ((python-tuple-is b) (%py-any-subclass? c (python-tuple-elems b)))
      ((%py-class-is b) (%py-subclass-ask c b))
      (#t
        (Err raise (lit type)
          "issubclass() arg 2 must be a class or tuple of classes" ())))))
; B's metaclass decides when the program wrote a __subclasscheck__ for it
(def %py-subclass-ask
  (fn (_ c b)
    (let ((ask (if (%py-class-program? b) (%py-meta-dunder b "__subclasscheck__") ())))
      (if (null? ask) (python-subclass? c b) (%py-truthy (ask c))))))
(def %py-any-subclass?
  (fn (self c bs)
    (match
      ((null? bs) #f)
      ((not (%py-class-is (first bs)))
        (Err raise (lit type) "issubclass() arg 2 must be a class or tuple of classes" ()))
      ((%py-subclass-ask c (first bs)) #t)
      (#t (self c (rest bs))))))

; enumerate and filter are builtin iterators, like map (%py-it): a step over
; the source opened at the call, ending with the StopIteration its source
; raised (%py-iter-next).
(def %py-enumerate
  (python-sig!
    (fn (_ . a)
      (if (null? a)
        (Err raise (lit type) "enumerate() missing required argument 'iterable'" ())
        ())
      (%py-enumerate-over (%py-iter-open (python-opt a 0 ())) (pair (python-opt a 1 0) ())))
    "enumerate" (list "iterable" "start") 1 #f))
; `at` is the count the next item gets, in a cell the step moves on
(def %py-enumerate-over
  (fn (_ src at)
    (%py-it-new (fn (_) (%py-enumerate-item at (%py-iter-next src)))
      %py-cls-enumerate)))
(def %py-enumerate-item
  (fn (_ at v) (if (same? v %py-gen-done) v (%py-enumerate-pair at (first at) v))))
(def %py-enumerate-pair
  (fn (_ at i v) (%seq (%set-first! at (+ i 1)) (python-tuple-new (list i v)))))
; filter(None, it) keeps the truthy elements
(def %py-filter
  (fn (_ f it)
    (%py-filter-over f (%py-iter-open it))))
(def %py-filter-over
  (fn (_ f src)
    (%py-it-new (fn (_) (%py-filter-next f src)) %py-cls-filter)))
(def %py-filter-next
  (fn (self f src)
    (%py-filter-keep self f src (%py-iter-next src))))
(def %py-filter-keep
  (fn (_ go f src v)
    (match
      ((same? v %py-gen-done) v)
      ((%py-truthy (if (null? f) v (f v))) v)
      (#t (go f src)))))

; reversed(): __reversed__ first, then the length/getitem protocol, then
; anything materialisable
(def %py-rev-index
  (fn (self g i acc)
    (if (< i 0) (python-reverse acc) (self g (- i 1) (pair (g i) acc)))))
(def %py-reversed
  (fn (_ v)
    (match
      ((python-obj-is v)
        (let ((m (python-dunder v "__reversed__")))
          (if (not (null? m))
            (m)
            (let ((l (python-dunder v "__len__")))
              (let ((g (python-dunder v "__getitem__")))
                (if (if (null? l) #t (null? g))
                  (Err raise (lit type) "object is not reversible" ())
                  ; %py-rev-index already walks from the end
                  (python-list-new (%py-rev-index g (- (l) 1) ()))))))))
      ((%py-range-is v) (%py-range-reversed v))
      ((if (%py-class-is v) (%py-meta-has? v "__reversed__") #f) ((%py-meta-dunder v "__reversed__")))
      (#t (python-list-new (python-reverse (python-iter-elems v)))))))

; --- Sets --------------------------------------------------------------------
;
; Membership is Python's equality, so `{False, True, 0, 1, 2}` holds three
; elements and the FIRST of an equal pair is the one kept -- which is why
; every builder folds through %py-set-put rather than filtering afterwards.
(def %py-set-has?
  (fn (self v es)
    (if (null? es) #f (if (%py-truthy (python-eq v (first es))) #t (self v (rest es))))))
; a set, list or dict cannot be a set element or a dict key; a frozenset can
(def %py-hashable?
  (fn (_ v)
    (match
      ((%py-list-is v) #f)
      ((%py-dict-is v) #f)
      ((python-set-is v) (%py-set-frozen? v))
      ((python-dq-is v) #f)
      ((python-barr-is v) #f)
      ; an instance is as its class decides (%py-hash-rule)
      ((python-obj-is v)
        (let ((rule (%py-hash-rule (python-obj-class v))))
          (match
            ((null? rule) #t)
            ((eq? rule (lit own)) #t)
            ((eq? rule (lit native)) (%py-hashable? (python-native-of v)))
            (#t #f))))
      (#t #t))))
; cannot use 'list' as a set element (unhashable type: 'list'), ROLE being
; what v was to be
(def %py-check-hashable!
  (fn (_ v role)
    (if (%py-hashable? v)
      ()
      (let ((name (%py-type-name v)))
        (Err raise (lit type)
          (Str8 append "cannot use '"
            (Str8 append name
              (Str8 append "' as "
                (Str8 append role
                  (Str8 append " (unhashable type: '" (Str8 append name "')")))))) ())))))
; unhashable type: 'list'
(def %py-unhashable
  (fn (_ v)
    (Err raise (lit type)
      (Str8 append (Str8 append "unhashable type: '" (%py-type-name v)) "'") ())))
(def %py-type-name (fn (_ v) (python-class-name (python-type-of v))))
; append v unless an equal element is already there
(def %py-set-put
  (fn (_ es v)
    (%py-check-hashable! v "a set element")
    (if (%py-set-has? v es) es (%py-append-elem es v))))
(def %py-set-fold
  (fn (self es vs)
    (if (null? vs) es (self (%py-set-put es (first vs)) (rest vs)))))
(def %py-set-of (fn (_ frozen vs) (%py-set-new frozen (%py-set-fold () vs))))
(def %py-mkset (fn (_ . vs) (%py-set-of #f vs)))
; set(x) / frozenset(x): from any iterable, or empty
(def %py-set-ctor
  (fn (_ . a)
    (%seq (%py-at-most-one! "set" a)
      (%py-set-of #f (if (null? a) () (python-iter-elems (first a)))))))
(def %py-frozenset-ctor
  (fn (_ . a)
    (%seq (%py-at-most-one! "frozenset" a)
      (%py-set-of #t (if (null? a) () (python-iter-elems (first a)))))))
; the elements of any iterable, as a plain list
(def %py-set-args
  (fn (self as acc)
    (if (null? as) acc (self (rest as) (%py-append acc (python-iter-elems (first as)))))))
(def %py-set-minus
  (fn (self es drop)
    (if (null? es) ()
      (if (%py-set-has? (first es) drop)
        (self (rest es) drop)
        (pair (first es) (self (rest es) drop))))))
(def %py-set-keep
  (fn (self es keep)
    (if (null? es) ()
      (if (%py-set-has? (first es) keep)
        (pair (first es) (self (rest es) keep))
        (self (rest es) keep)))))
(def %py-set-subset?
  (fn (self es other)
    (if (null? es) #t
      (if (%py-set-has? (first es) other) (self (rest es) other) #f))))
(def %py-dict-eq?
  (fn (_ ea eb)
    (def same
      (fn (self l)
        (if (null? l) #t
          (let ((e (%py-dfind (first (first l)) eb)))
            (if (null? e) #f
              (if (%py-truthy (python-eq (rest (first l)) (rest e))) (self (rest l)) #f))))))
    (if (= (python-length ea) (python-length eb)) (same ea) #f)))

(def %py-set-eq?
  (fn (_ a b)
    (if (= (python-length a) (python-length b)) (%py-set-subset? a b) #f)))
; a mutating method on a frozenset is simply absent, as in Python
(def %py-set-mutate!
  (fn (_ s name new)
    (if (%py-set-frozen? s)
      (Err raise (lit attribute)
        (Str8 append (Str8 append "'frozenset' object has no attribute '" name) "'") ())
      (%py-set-set! s new))))

; The operators, which Python spells for sets only -- `{1} | [2]` is a
; TypeError there, so the mixed cases refuse rather than convert.  The
; result takes the LEFT operand's frozen bit, as in Python.
(def %py-set-binop
  (fn (_ a b op body)
    (if (if (python-set-is a) (python-set-is b) #f)
      (%py-set-new (%py-set-frozen? a) (body (python-set-elems a) (python-set-elems b)))
      (%py-op-refuse op a b))))
(def %py-set-or  (fn (_ a b) (%py-set-binop a b "|" (fn (_ x y) (%py-set-fold x y)))))
(def %py-set-and (fn (_ a b) (%py-set-binop a b "&" (fn (_ x y) (%py-set-keep x y)))))
(def %py-set-sub (fn (_ a b) (%py-set-binop a b "-" (fn (_ x y) (%py-set-minus x y)))))
(def %py-set-xor
  (fn (_ a b)
    (%py-set-binop a b "^"
      (fn (_ x y) (%py-set-fold (%py-set-minus x y) (%py-set-minus y x))))))
; <= is subset, < is proper subset (and the mirror for >= and >
(def %py-set-cmp
  (fn (_ a b op)
    (if (if (python-set-is a) (python-set-is b) #f)
      (let ((x (python-set-elems a)) (y (python-set-elems b)))
        (match
          ((Str8 =? op "<=") (%py-set-subset? x y))
          ((Str8 =? op "<")
            (if (%py-set-subset? x y) (< (python-length x) (python-length y)) #f))
          ((Str8 =? op ">=") (%py-set-subset? y x))
          ((%py-set-subset? y x) (> (python-length x) (python-length y)))
          (#t #f)))
      (%py-ord-refuse op a b))))

; The set methods that change the set, which a frozenset does not have.
(def %py-set-mutator?
  (fn (_ name)
    (match
      ((Str8 =? name "add") #t)
      ((Str8 =? name "discard") #t)
      ((Str8 =? name "remove") #t)
      ((Str8 =? name "pop") #t)
      ((Str8 =? name "clear") #t)
      ((Str8 =? name "update") #t)
      ((Str8 =? name "intersection_update") #t)
      ((Str8 =? name "difference_update") #t)
      ((Str8 =? name "symmetric_difference_update") #t)
      (#t #f))))

(def %py-set-no-attr!
  (fn (_ frozen name)
    (Err raise (lit attribute)
      (Str8 append
        (Str8 append (Str8 append "'" (if frozen "frozenset" "set")) "' object has no attribute '")
        (Str8 append name "'"))
      ())))

(def %py-set-attr
  (fn (_ s name)
    (def es (fn (_) (python-set-elems s)))
    (def frozen (%py-set-frozen? s))
    (def like (fn (_ l) (%py-set-new frozen l)))
    (match
      ; a frozenset's missing methods are missing when they are looked up
      ((if frozen (%py-set-mutator? name) #f) (%py-set-no-attr! frozen name))
      ((Str8 =? name "add")
        (fn (_ v) (%py-set-mutate! s "add" (%py-set-put (es) v))))
      ((Str8 =? name "discard")
        (fn (_ v) (%py-set-mutate! s "discard" (%py-set-minus (es) (list v)))))
      ((Str8 =? name "remove")
        (fn (_ v)
          (if (not (%py-set-has? v (es)))
            (error (python-instantiate %py-exc-KeyError (list v)))
            (%py-set-mutate! s "remove" (%py-set-minus (es) (list v))))))
      ((Str8 =? name "pop")
        (fn (_)
          (if (null? (es))
            (error (python-instantiate %py-exc-KeyError (list "pop from an empty set")))
            (let ((v (first (es))))
              (%seq (%py-set-mutate! s "pop" (rest (es))) v)))))
      ((Str8 =? name "clear") (fn (_) (%py-set-mutate! s "clear" ())))
      ((Str8 =? name "copy") (fn (_) (like (es))))
      ((Str8 =? name "union")
        (fn (_ . a) (%py-set-new frozen (%py-set-fold (es) (%py-set-args a ())))))
      ((Str8 =? name "intersection")
        (fn (_ . a) (like (%py-set-keep (es) (%py-set-args a ())))))
      ((Str8 =? name "difference")
        (fn (_ . a) (like (%py-set-minus (es) (%py-set-args a ())))))
      ((Str8 =? name "symmetric_difference")
        (fn (_ o)
          (let ((os (python-iter-elems o)))
            (like (%py-set-fold (%py-set-minus (es) os) (%py-set-minus os (es)))))))
      ((Str8 =? name "update")
        (fn (_ . a) (%py-set-mutate! s "update" (%py-set-fold (es) (%py-set-args a ())))))
      ((Str8 =? name "intersection_update")
        (fn (_ . a) (%py-set-mutate! s "intersection_update" (%py-set-keep (es) (%py-set-args a ())))))
      ((Str8 =? name "difference_update")
        (fn (_ . a) (%py-set-mutate! s "difference_update" (%py-set-minus (es) (%py-set-args a ())))))
      ((Str8 =? name "symmetric_difference_update")
        (fn (_ o)
          (let ((os (python-iter-elems o)))
            (%py-set-mutate! s "symmetric_difference_update"
              (%py-set-fold (%py-set-minus (es) os) (%py-set-minus os (es)))))))
      ((Str8 =? name "issubset")
        (fn (_ o) (%py-set-subset? (es) (python-iter-elems o))))
      ((Str8 =? name "issuperset")
        (fn (_ o) (%py-set-subset? (python-iter-elems o) (es))))
      ((Str8 =? name "isdisjoint")
        (fn (_ o) (null? (%py-set-keep (es) (python-iter-elems o)))))
      ((Str8 =? name "__contains__") (fn (_ v) (%py-set-has? v (es))))
      (#t
        (python-class-row-attr (if frozen %py-cls-frozenset %py-cls-set) s name
          (if frozen "frozenset" "set"))))))

(python-sweep!)
(def %py-mklist-of
  (fn (_ v) (python-list-new (python-iter-elems v))))

; --- dir ---------------------------------------------------------------------
;
; The names a thing answers to: its own, then its class's, then the bases' --
; sorted, and each name once however many ancestors offer it.
;
; A BARE dir() IS THE NAMES WHERE IT IS CALLED.  Python's answers with the
; current local namespace, which only the call's own environment can list, so
; the parser hands that over (python/runtime-flow.x, %py-bare-call).  Called
; here without an argument -- by another name, or at the prompt, whose names
; are x's root -- it refuses rather than answer wrongly.
;
; A BUILTIN TYPE'S METHODS COME FROM A TABLE.  `dir(list)` lists `append`,
; though this runtime reaches a list's methods by type at the seam rather than
; hanging them off the class object: python/runtime-py-type.x keeps CPython's
; public names for each builtin type and lists the ones the seam answers
; (%py-dir-builtin).  A value that is not an instance -- `dir([])` -- is
; listed as its type is.  The runtime's own rows, keyed with a %, are no
; one's names, on a class or an instance.
(def %py-dir-keys
  (fn (self rows acc)
    (if (null? rows)
      acc
      (self (rest rows) (pair (first (first rows)) acc)))))

(def %py-dir-class
  (fn (self c acc)
    (if (null? c)
      acc
      (%py-dir-bases (%py-class-bases c)
        (%py-dir-builtin c (%py-dir-keys (%py-named-rows (%py-class-methods c)) acc))))))

(def %py-dir-bases
  (fn (self bs acc)
    (if (null? bs)
      acc
      (self (rest bs) (%py-dir-class (first bs) acc)))))

(def %py-dir-of
  (fn (_ v)
    (match
      ((%py-class-is v) (%py-dir-class v ()))
      ((python-obj-is v)
        (%py-dir-class (python-obj-class v) (%py-dir-keys (%py-named-rows (python-obj-attrs v)) ())))
      ((%py-mod-is v) (%py-dir-keys (%py-mod-rows v) ()))
      (#t (%py-dir-class (guard (e ()) (python-type-of v)) ())))))

(def %py-dir-seen?
  (fn (self n seen)
    (if (null? seen) #f
      (if (Str8 =? n (first seen)) #t (self n (rest seen))))))

(def %py-dir-uniq
  (fn (self names acc)
    (if (null? names)
      acc
      (self (rest names)
        (if (%py-dir-seen? (first names) acc) acc (pair (first names) acc))))))

; THE NAMES CROSS BACK BEFORE THEY ARE SORTED.  They come off the attribute
; tables as the platform's strings, and what dir() answers is a list of strs --
; so they are wrapped here, ahead of the sort, because the sort is Python's `<`
; and the numeric one underneath it has no answer for a platform string ("no <
; for STRING").  Wrapping after the sort would leave the order to that error.
(def %py-dir-strs
  (fn (self l acc)
    (if (null? l) acc
      (self (rest l) (pair (python-str-of-x (first l)) acc)))))

; Names, as the platform's strings, to the sorted list of strs dir() answers.
(def %py-dir-sorted
  (fn (_ names)
    (python-list-new (%py-msort-by (%py-dir-strs (%py-dir-uniq names ()) ()) %py-ident))))

(def %py-dir
  (python-sig!
    (fn (_ . a)
      (if (null? a)
        (Err raise (lit type)
          "dir() with no arguments needs a namespace this runtime does not keep" ())
        ; an object's class may say what dir() lists (__dir__); a class is
        ; listed by type's rule, the walk below, whatever its own __dir__ says
        (let ((m (if (python-obj-is (first a)) (python-dunder (first a) "__dir__") ())))
          (if (null? m)
            (%py-dir-sorted (%py-dir-of (first a)))
            (python-list-new (%py-msort-by (python-iter-elems (m)) %py-ident))))))
    "dir" (list "object") 0 #f))

; `hasattr` is defined in terms of getattr in Python too: it is "does this
; raise?", not a separate lookup, so anything reachable by attribute access is
; reachable here and the two can never disagree.
(def %py-hasattr
  (fn (_ o name0)
    (def name (%py-attr-name! name0))
    (guard (e (if (%py-exc-match e %py-exc-AttributeError) #f (error e)))
      (%seq (%py-getattr o name) #t))))

