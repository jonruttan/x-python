; # x-python -- Python on x-lang
;
; ## lib/python/protocols.x -- containers shared with every other lang
;
; @description Python's list and dict answer x-lang's Sequence and Mapping
;   protocols, and Python reaches a container that is not its own through
;   the same two protocols.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; ## ONE OBJECT, SEEN FROM EVERY LANG
;
; x/protocol/sequence and x/protocol/mapping name what an indexed and a
; keyed container can be asked: a length, an element, a store, an insert, a
; removal; a value by key, a store, a removal, the keys.  A lang answers
; them once for its own container types and registers the answer, and any
; other lang holding the value asks the registry, (Sequence of v) or
; (Mapping of v).  Nothing is copied: a store made from one lang is the
; store every other holder sees.
;
; Both directions are here.  PyListSequence and PyDictMapping are the
; answers for PY-LIST and PY-DICT.  The %py-foreign-* functions are what
; len(), a subscript, an item store, del and iteration fall to for a value
; that is none of Python's own, where they used to refuse outright: they
; ask the registry first and refuse only when nobody answers.
;
; Elements and keys cross as they are.  A Python int is an x integer, so
; those are the same thing on both sides; a Python str is not an x string,
; and a str key does not find an x string key.
(module python/core)

; Index I checked against 0 <= I < N, or raised in WHAT's name: the
; protocols' own rule for an index outside the value.
(def %py-proto-index
  (fn (_ i n what)
    (if (if (< i 0) #t (>= i n))
      (Err raise (lit index) (Str8 append what ": index out of range") ())
      i)))

(def-class PyListSequence (extends Sequence)
  (static
    (method length (self v) (%py-list-count v))
    (method ref (self i v)
      (first (%py-pair-at (%py-list-peek v)
               (%py-proto-index i (%py-list-count v) "PyListSequence ref"))))
    (method set! (self i x v)
      (%py-list-store! v (%py-proto-index i (%py-list-count v) "PyListSequence set!") x)
      v)
    (method insert! (self i x v)
      (let ((n (%py-list-count v)))
        (if (if (< i 0) #t (> i n))
          (Err raise (lit index) "PyListSequence insert!: index out of range" ())
          (do
            (%py-list-set-n! v (python-els-insert-at (python-list-elems v) i x) (+ n 1))
            v))))
    (method remove! (self i v)
      (let ((x (PyListSequence ref i v)))
        (%py-list-drop! v i)
        x))))

; Keys are compared as Python compares them, so 1 finds the entry 1.0 made.
(def-class PyDictMapping (extends Mapping)
  (static
    (method get (self k v)
      (let ((e (%py-dfind k (python-dict-entries v))))
        (if (null? e) (Mapping missing) (rest e))))
    (method set! (self k x v) (%py-dset v k x) v)
    (method del! (self k v)
      (%py-dict-set! v (%py-dict-drop (python-dict-entries v) k))
      v)
    (method keys (self v) (%py-dkeys (python-dict-entries v)))))

(Sequence register! (type-of (python-list-new ())) PyListSequence)
(Mapping register! (type-of (python-dict-new ())) PyDictMapping)

; --- A container that is not Python's own ---------------------------------
;
; Each is the last branch of the chain it serves, so a value of Python's
; own never reaches one.

; An index as Python counts it: an int, negative from the end, and
; IndexError outside the value.
(def %py-foreign-at
  (fn (_ i n)
    (let ((j (%py-seq-index i "sequence")))
      (let ((k (if (< j 0) (+ n j) j)))
        (if (if (< k 0) #t (>= k n))
          (Err raise (lit index) "index out of range" ())
          k)))))

(def %py-foreign-len
  (fn (_ v)
    (let ((s (Sequence of v)))
      (if (null? s)
        (let ((m (Mapping of v)))
          (if (null? m) (%py-no-len v) (m length v)))
        (s length v)))))

(def %py-foreign-index
  (fn (_ v i)
    (let ((s (Sequence of v)))
      (if (null? s)
        (let ((m (Mapping of v)))
          (if (null? m)
            (Err raise (lit type) "object is not subscriptable" ())
            (let ((x (m get i v)))
              (if (m missing? x)
                (error (python-instantiate %py-exc-KeyError (list i)))
                x))))
        (s ref (%py-foreign-at i (s length v)) v)))))

(def %py-foreign-setindex
  (fn (_ v i x)
    (let ((s (Sequence of v)))
      (if (null? s)
        (let ((m (Mapping of v)))
          (if (null? m)
            (Err raise (lit type) "object does not support item assignment" ())
            (do (m set! i x v) ())))
        (do (s set! (%py-foreign-at i (s length v)) x v) ())))))

(def %py-foreign-delindex
  (fn (_ v i)
    (let ((s (Sequence of v)))
      (if (null? s)
        (let ((m (Mapping of v)))
          (if (null? m)
            (Err raise (lit type) "object does not support item deletion" ())
            (if (m has? i v)
              (do (m del! i v) ())
              (error (python-instantiate %py-exc-KeyError (list i))))))
        (do (s remove! (%py-foreign-at i (s length v)) v) ())))))

; The elements a loop, a constructor or `in` walks: a sequence's elements,
; a mapping's keys.  WHO is python-iter-elems' door: the refusal a caller
; names for itself, or nil for the plain one.  It is made only when nobody
; answers for the value, since naming a value's type is itself refused for
; one that is not Python's.
(def %py-foreign-elems
  (fn (_ v who)
    (let ((s (Sequence of v)))
      (if (null? s)
        (let ((m (Mapping of v)))
          (if (null? m)
            (Err raise (lit type) (if (null? who) (%py-not-iterable v) (first who)) ())
            (m keys v)))
        (s ->list v)))))

; Whether another lang answers for v as a container.
(def %py-foreign-container?
  (fn (_ v)
    (if (null? (Sequence of v)) (not (null? (Mapping of v))) #t)))
