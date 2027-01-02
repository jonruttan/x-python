; # x-python -- Python on x-lang
;
; ## lib/python/parse.x -- tokens to forms
;
; @description Precedence-climbing over the token stream, emitting calls to
;   python/runtime rather than to x's operators.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; ## THE LAYOUT: (form . rest)
;
; Every parse function takes a token list and returns a pair of the form it
; built and the tokens it did not consume. No mutable cursor, no index
; arithmetic, and a parser that backtracks by simply not using its result.
;
; ## PRECEDENCE IS A LADDER, NOT A TABLE
;
; One function per level, each calling the next tighter one. It is more lines
; than a table-driven climb and it is what makes the grammar readable as
; grammar: `comparison` is written in terms of `sum`, which is written in terms
; of `product`. Python's own reference reads the same way.
;
;   comparison   ==  !=  <  >  <=  >=      left
;   sum          +  -                      left
;   product      *  /  //  %               left
;   unary        -                         prefix
;   power        **                        RIGHT -- 2**3**2 is 2**(3**2)
;   postfix      f(...)                    left
;   atom         number  string  name  ( ) 
;
; ## NUMBERS ARE READ BY x's OWN READER
;
; A literal's text goes through the sexp reader on a default base, which is what
; lib/x/repl/ansi.x does to turn a code string into forms. That hands back the
; whole numeric tower for free -- and Python 3's int being arbitrary-precision
; makes that not a convenience but a requirement.
;
; It is also where the spellings diverge: `1_000` and `0x10` are Python numbers
; that x's reader does not spell the same way, and they will need handling here
; rather than a different reader.
;
; No module of its own, by measurement.  With a (module python/parse) header, a
; parse of a 200-line program took 19 s against 17 s without it, the parse
; itself some 15-20% slower: every name this file reads from the root -- first,
; rest, match, the token and runtime doors -- is found only after a walk of the
; module's own 315 names.  x-lang keeps its hot modules unscoped for the same
; measured reason (docs/namespaces.md).

; A NAME BECOMES A SYMBOL THROUGH THE ENGINE'S OWN DOOR.  (prim-ref str ->sym)
; is the interning the reader itself uses -- four objects, even for a symbol
; it has never seen.  This file used to re-READ the text through a (Base make)
; child as a sexp to get the same symbol, 171,149 objects a name, and kept
; that child base as process state with image-transient rows to match.  The
; child was also why a float or a bigint could not be read there: the tower
; is a library, loaded on the ambient base, and a child has none of it.
(module python/core)
(import x/core/doors str->sym str-append char->int str-byte-ref str-byte-len int= int+)


; A FLOAT LITERAL IS READ IN THE AMBIENT BASE, by python-strtod: float is a
; LIBRARY type registered on whichever base loaded it, and a child base has
; none of the tower.  When this file kept a (Base make) child for interning,
; reading a literal there let the int type accept the "1" of "1.5" and drop
; the fraction SILENTLY -- `print(2 * 1.5)` answered 2.  The child is gone;
; the constraint that decided python/types.x still stands: work in the base
; that already has what you need.
; UNDERSCORES ARE SPELLING, NOT VALUE.  The tokenizer accepts `1_000.1_8`
; loosely and this is the strip that makes the pair honest: everything the
; lexer let through is removed before either number path parses.
(def %py-num-tail (fn (_ t) (Str8 sub 1 (- (python-byte-len t) 1) t)))
(def %py-num-init (fn (_ t) (Str8 sub 0 (- (python-byte-len t) 1) t)))

; UNDERSCORES ARE SPELLING, NOT VALUE.  The tokenizer accepts `1_000.1_8`
; loosely and this is the strip that makes the pair honest.  A byte scan first,
; through the raw door: the common literal has no underscore and pays one
; walk; only one that does is rebuilt.
(def %py-has-underscore?
  (fn (self s i n)
    (if (>= i n) #f (if (= (python-code-at s i) 95) #t (self s (+ i 1) n)))))
(def %py-num-strip
  (fn (_ s)
    (let ((n (python-byte-len s)))
      (if (not (%py-has-underscore? s 0 n))
        s
        ((fn (go i acc)
           (if (>= i n) acc
             (go (+ i 1)
               (if (= (python-code-at s i) 95) acc (str-append acc (Str8 sub i 1 s))))))
         0 "")))))

; 0x 0o 0b literals: the base from the second character, digits after it.
(def %py-num-base-of
  (fn (_ t)
    (if (< (python-byte-len t) 3) ()
      (if (not (= (python-code-at t 0) 48)) ()
        (let ((c (python-code-at t 1)))
          (match
            ((if (= c 120) #t (= c 88)) 16)
            ((if (= c 111) #t (= c 79)) 8)
            ((if (= c 98) #t (= c 66)) 2)
            (#t ())))))))

; THE LABEL IS THE TOKEN'S, decided by the analyser (python/tokens.x, the number-label
; channel): 1 integer, 2 float, 3 imaginary, 4 based.  Nothing here rescans
; the text to find out what it is; each arm converts what it was told.
; ONLY A BASED LITERAL HAS ITS SIGN TAKEN OFF (-0x10 is the sign applied to
; 0x10): the integer loop and python-strtod read a signed text themselves, and
; a float must, or -0.0 -- negated after the fact -- comes back as 0.0.
(def %py-num
  (fn (self text label)
    (let ((t (%py-num-strip text)))
      (let ((c0 (python-code-at t 0)))
        (match
          ((if (= label 4) (if (= c0 45) #t (= c0 43)) #f)
            (let ((v (self (%py-num-tail t) label)))
              (if (= c0 45) (%py-neg v) v)))
          ((= label 4) (%py-int-of-based (%py-num-tail (%py-num-tail t)) (%py-num-base-of t)))
          ; complex parts are always floats in Python, so `2j` is 0.0+2.0j
          ((= label 3) (Complex make 0.0 (python-strtod (%py-num-init t))))
          ((= label 2) (python-strtod t))
          ; THE HAND PARSER for the integer: bigint is a library type, and
          ; %py-int-of-str promotes through the tower digit by digit.
          (#t (%py-int-of-str t)))))))

; A sweep before each section: this file's load is the largest between
; two sweeps by a distance (138M objects on x-lang main, past a 12 GB
; cap on 0.14.0, in a helium boot on x86-64), and a section boundary
; is a quiet point.  See python/util.x.
(python-sweep!)
; --- Token helpers -----------------------------------------------------------
; Guarded for the same reason as python/indent.x's %py-tok-type: (first 2)
; segfaults rather than raising (x-engine-c#16), and a bare value can still
; reach here from the tokenizer.
(def %py-label (fn (_ t) (match ((pair? t) (first t)) (#t ()))))
(def %py-val (fn (_ t) (first (rest t))))
; a number token's label -- (tok-number "text" LABEL), python/tokens.x
(def %py-tok-number-label (fn (_ t) (first (rest (rest t)))))

; MATCH, NOT IF, IN THE HELPERS THE WALKS CALL MOST.  `if` is an operative
; the library writes over match, so each one is a call of its own; profiled
; on a 923-line module, `if` was the most evaluated body of the whole parse,
; over six million evaluations, most of them from the dozen helpers here and
; below that every token and every name goes through.
; str=? THROUGHOUT THESE, not Str8 =?: the class call was 19,347 objects on a
; hit and the parser asked it 700 times a parse; the boot layer's block
; compare it wraps is at the floor.
(def %py-op-is?
  (fn (_ t s)
    (match
      ((eq? t ()) #f)
      ((eq? (%py-label t) (lit tok-op)) (str=? (%py-val t) s))
      (#t #f))))

; A KEYWORD IS ITS OWN TOKEN LABEL, decided by the analyser (python/tokens.x,
; PY-KEYWORD), so the question this parser asks most is a label and a byte
; compare.  It used to be a name test against every keyword string, at every
; grammar decision.
(def %py-kw?
  (fn (_ t s)
    (match
      ((eq? t ()) #f)
      ((eq? (%py-label t) (lit tok-kw)) (str=? (%py-val t) s))
      (#t #f))))

; A NAME that is a particular name -- `super`, the one the grammar asks
; about.  Never a keyword: those do not reach this label.
(def %py-name-is?
  (fn (_ t s)
    (match
      ((eq? t ()) #f)
      ((eq? (%py-label t) (lit tok-name)) (str=? (%py-val t) s))
      (#t #f))))

; The operator at the head, as one of a set -- returns the runtime function's
; symbol or nil.  A table rather than a chain of ifs at each level, because the
; levels differ only in which operators they accept.
(def %py-op-sym
  (fn (_ t table)
    (match
      ((eq? t ()) ())
      ((eq? (%py-label t) (lit tok-op)) ((fn (_ v)
           (def %look
            (fn (self rows)
              (match
                ((eq? rows ()) ())
                ((str=? v (first (first rows))) (first (rest (first rows))))
                (#t (self (rest rows))))))
           (%look table))
         (%py-val t)))
      (#t ()))))

(python-sweep!)
; --- Signed numbers in operator position ------------------------------------
; The tokenizer claims `+2` and `-3` as number tokens, because that is the only
; way to outscore the sexp integer type (see python/tokens.x).  Here is where
; the sign comes back off: with a left operand already parsed, a signed number
; IS an operator followed by a literal.  `1-2` is a subtraction; `-2` alone,
; with nothing to its left, is the literal it looks like.
(def %py-signed?
  (fn (_ t)
    (match
      ((eq? t ()) #f)
      ((eq? (%py-label t) (lit tok-number)) ((fn (_ v)
           (match
             ((> (Str8 length v) 1) ((fn (_ c) (match ((= c 43) #t) (#t (= c 45)))) (char->int (Str8 ref 0 v))))
             (#t #f)))
         (%py-val t)))
      (#t #f))))

(def %py-signed-op   (fn (_ t) (Str8 sub 0 1 (%py-val t))))
(def %py-signed-num
  (fn (_ t)
    (let ((v (%py-val t)))
      (mk-tok-number (Str8 sub 1 (- (Str8 length v) 1) v) (%py-tok-number-label t)))))

; Augmented assignment: the operator that folds the old value with the new.
; EVERY op= GETS ITS OWN DUNDER, not just +=.  Each of these tries __iop__
; on an object first and falls back to the binary op, which is Python's rule
; (runtime.x, %py-inplace); for everything that is not an object they ARE the
; binary op.
(def %py-aug-ops
  (list (list "+=" (lit %py-iadd)) (list "-=" (lit %py-isub))
        (list "*=" (lit %py-imul)) (list "/=" (lit %py-idiv))
        (list "@=" (lit %py-imatmul))
        (list "%=" (lit %py-imod))
        (list "|=" (lit %py-ibitor)) (list "&=" (lit %py-ibitand))
        (list "^=" (lit %py-ibitxor))
        ; the three-character forms; the tokenizer reads a third `=` after
        ; the doubled operators, which is what these need (tokens.x,
        ; %py-op-triple?)
        (list "//=" (lit %py-ifloordiv)) (list "**=" (lit %py-ipow))
        (list "<<=" (lit %py-ilshift))   (list ">>=" (lit %py-irshift))))

(def %py-cmp-ops
  (list (list "==" (lit python-eq)) (list "!=" (lit %py-ne))
        (list "<"  (lit python-lt)) (list ">"  (lit python-gt))
        (list "<=" (lit python-le)) (list ">=" (lit python-ge))))
(def %py-sum-ops
  (list (list "+" (lit python-add)) (list "-" (lit python-sub))))
; The bitwise levels sit between comparison and arithmetic, loosest first:
; | then ^ then &, Python's own order.
(def %py-bor-ops  (list (list "|" (lit %py-bitor))))
(def %py-bxor-ops (list (list "^" (lit %py-bitxor))))
(def %py-band-ops (list (list "&" (lit %py-bitand))))
(def %py-shift-ops
  (list (list "<<" (lit %py-lshift)) (list ">>" (lit %py-rshift))))
(def %py-product-ops
  (list (list "*" (lit python-mul)) (list "/" (lit python-div))
        (list "//" (lit python-floordiv)) (list "%" (lit python-mod))
        (list "@" (lit %py-matmul))))

(python-sweep!)
; --- The ladder --------------------------------------------------------------
(def %py-comparison ())
(def %py-bor ())
(def %py-bxor ())
(def %py-band ())
(def %py-shift ())
(def %py-sum ())
(def %py-product ())
(def %py-unary ())
(def %py-power ())
(def %py-postfix ())
(def %py-atom ())

; A left-associative level: parse the tighter thing, then fold while the head is
; one of ours.  Written once and shared by all three, because the only thing
; that differs is the operator table and the next level down.
(def %py-left
  (fn (_ toks table next)
    (def %first (next toks))
    ; `more`, NOT `rest`: naming a parameter `rest` shadows the builtin, so
    ; (rest more) inside the loop called a LIST as a function.  Every expression
    ; failed with "unexpected end of input" because the tail never advanced.
    (def %go
      (fn (self acc more)
        (def %head (match ((eq? more ()) ()) (#t (first more))))
        (def %sym (%py-op-sym %head table))
        (match ((eq? %sym ())
          ; Not a bare operator.  A SIGNED NUMBER here is one: we have a left
          ; operand, so the sign binds as an operator and the digits are its
          ; right-hand side.
          (match
            ((%py-signed? %head) ((fn (_ opsym)
                 (match
                   ((eq? opsym ()) (pair acc more))
                   (#t ((fn (_ r)
                           (self (list opsym acc (first r)) (rest r)))
                         (next (pair (%py-signed-num %head) (rest more)))))))
               (%py-op-sym (mk-tok-op (%py-signed-op %head)) table)))
            (#t (pair acc more))))
          (#t ((fn (_ r) (self (list %sym acc (first r)) (rest r))) (next (rest more)))))))
    (%go (first %first) (rest %first))))

; The comparison level.  Python chains: `a < b < c` is `a < b and b < c` with
; b evaluated once, and the answer is the first comparison that is not true,
; or the last one.  So the level collects every operand and operator before
; it emits: one operator is the plain call, and a chain binds each middle
; operand once (%py-cmp-chain).  `in`, `not in`, `is` and `is not` are
; spelled as names, so the operator table cannot see them and the collector
; reads them itself; the for-statement and comprehension `in`s are consumed
; positionally by their own parsers before any expression parse begins, so
; this never collides with them.
(set! %py-comparison
  (fn (_ toks)
    ; the operator at the head of more, as (emitter . rest), or ()
    (def op-at
      (fn (_ more)
        (def head (match ((eq? more ()) ()) (#t (first more))))
        (def next (match
                    ((match ((eq? more ()) #t) (#t (eq? (rest more) ()))) ())
                    (#t (first (rest more)))))
        (def sym (%py-op-sym head %py-cmp-ops))
        (match
          ((not (eq? sym ())) (pair (%py-cmp-op sym #f) (rest more)))
          ((%py-kw? head "in") (pair (%py-cmp-op (lit python-in) #f) (rest more)))
          ((match ((%py-kw? head "not") (%py-kw? next "in")) (#t #f))
            (pair (%py-cmp-op (lit python-in) #t) (rest (rest more))))
          ((match ((%py-kw? head "is") (%py-kw? next "not")) (#t #f))
            (pair (%py-cmp-op (lit %py-is) #t) (rest (rest more))))
          ((%py-kw? head "is") (pair (%py-cmp-op (lit %py-is) #f) (rest more)))
          (#t ()))))
    ; every (emitter . operand) after the first operand
    (def go
      (fn (self acc more)
        ((fn (_ o)
            (match
              ((eq? o ()) (pair (python-reverse acc) more))
              (#t ((fn (_ r)
                      (self (pair (pair (first o) (first r)) acc) (rest r)))
                    (%py-bor (rest o))))))
          (op-at more))))
    (let ((a (%py-bor toks)))
      (let ((c (go () (rest a))))
        (pair
          (match ((match ((eq? (first c) ()) #t) (#t (eq? (rest (first c)) ())))
            (%py-cmp-chain (first a) (first c) 1))
            ; a chain binds its first operand before the second is evaluated,
            ; which is Python's order
            (#t ((fn (_ t0)
                (list (lit let) (list (list t0 (first a)))
                (%py-cmp-chain t0 (first c) 1)))
              (%py-cmp-sym "t" 0))))
          (rest c))))))
; the form one comparison emits: (python-lt l r), or its negation for `not in`
; and `is not`
(def %py-cmp-op
  (fn (_ sym negated)
    (if negated
      (fn (_ l r) (list (lit not) (list sym l r)))
      (fn (_ l r) (list sym l r)))))
; left, then the (emitter . operand) pairs: a chain binds each middle operand
; and each comparison's answer once, and stops at the first that is not true
(def %py-cmp-chain
  (fn (self left ops k)
    (match
      ((eq? ops ()) left)
      ((eq? (rest ops) ()) ((first (first ops)) left (rest (first ops))))
      (#t
        ((fn (_ t r)
            (list (lit let) (list (list t (rest (first ops))))
            (list (lit let) (list (list r ((first (first ops)) left t)))
              (list (lit if) (list (lit %py-truthy) r)
                (self t (rest ops) (+ k 1))
                r))))
          (%py-cmp-sym "t" k) (%py-cmp-sym "r" k))))))
; %py-ct1, %py-cr1, ...: a chain's temporaries, one pair a level so an inner
; comparison's left operand names the outer level's binding
(def %py-cmp-sym
  (fn (_ which k)
    (str->sym (Str8 append "%py-c" (Str8 append which (%number->str k))))))
(set! %py-bor  (fn (_ toks) (%py-left toks %py-bor-ops %py-bxor)))
(set! %py-bxor (fn (_ toks) (%py-left toks %py-bxor-ops %py-band)))
(set! %py-band (fn (_ toks) (%py-left toks %py-band-ops %py-shift)))
(set! %py-shift (fn (_ toks) (%py-left toks %py-shift-ops %py-sum)))

(python-sweep!)
; --- or / and / not ----------------------------------------------------------
;
; PYTHON'S and/or RETURN AN OPERAND, NOT A BOOLEAN.  `[] or 5` is 5 and
; `0 and x` is 0 -- the truth TEST picks which operand, and the operand itself
; is the answer.  So each emits a let binding the left side once (it must not
; evaluate twice) and an if over (%py-truthy ...) choosing between the bound
; value and the right side -- which also gives short-circuit for free, because
; the right side sits in an if branch that may never run.
;
; The temp is %py-lhs, which cannot collide: every Python name is emitted with
; a py- prefix, and nesting shadows it correctly because the inner form's only
; reference to it is within the inner let.
;
; Precedence, loosest first: or, then and, then not, then comparison -- so
; `not a == b` is not(a == b), Python's reading.

(def %py-not-e ())
(def %py-and-e ())
(def %py-or-e ())

(set! %py-not-e
  (fn (_ toks)
    (match
      ((%py-kw? (match ((eq? toks ()) ()) (#t (first toks))) "not") ((fn (_ r)
           (pair (list (lit not) (list (lit %py-truthy) (first r))) (rest r)))
         (%py-not-e (rest toks))))
      (#t (%py-comparison toks)))))

(def %py-bool-fold
  (fn (self kw emit next toks)
    (def %go
      (fn (go2 acc more)
        (match
          ((%py-kw? (match ((eq? more ()) ()) (#t (first more))) kw) ((fn (_ r) (go2 (emit acc (first r)) (rest r))) (next (rest more))))
          (#t (pair acc more)))))
    ((fn (_ f) (%go (first f) (rest f))) (next toks))))

(def %py-emit-and
  (fn (_ l r)
    (list (lit let) (list (list (lit %py-lhs) l))
      (list (lit if) (list (lit %py-truthy) (lit %py-lhs)) r (lit %py-lhs)))))

(def %py-emit-or
  (fn (_ l r)
    (list (lit let) (list (list (lit %py-lhs) l))
      (list (lit if) (list (lit %py-truthy) (lit %py-lhs)) (lit %py-lhs) r))))

(set! %py-and-e
  (fn (_ toks) (%py-bool-fold "and" %py-emit-and %py-not-e toks)))
(set! %py-or-e
  (fn (_ toks) (%py-bool-fold "or" %py-emit-or %py-and-e toks)))
(set! %py-sum        (fn (_ toks) (%py-left toks %py-sum-ops %py-product)))
(set! %py-product    (fn (_ toks) (%py-left toks %py-product-ops %py-unary)))

(set! %py-unary
  (fn (_ toks)
    (def t (match ((eq? toks ()) ()) (#t (first toks))))
    (match
      ((%py-op-is? t "-")
        ((fn (_ r) (pair (list (lit %py-neg) (first r)) (rest r))) (%py-unary (rest toks))))
      ((%py-op-is? t "+")
        ((fn (_ r) (pair (list (lit %py-pos) (first r)) (rest r))) (%py-unary (rest toks))))
      ((%py-op-is? t "~")
        ((fn (_ r) (pair (list (lit %py-invert) (first r)) (rest r))) (%py-unary (rest toks))))
      (#t (%py-power toks)))))

; RIGHT-ASSOCIATIVE, and it matters: 2**3**2 is 2**(3**2) = 512, not 64.  The
; recursion goes back to `unary` rather than to `power`, which is also how
; Python binds a unary minus tighter on the right of ** than on the left.
(set! %py-power
  (fn (_ toks)
    (def %head (match ((eq? toks ()) ()) (#t (first toks))))
    ; `-2 ** 2` IS `-(2 ** 2)`, which is -4, not `(-2) ** 2` = 4.  Unary minus
    ; binds LOOSER than **, and the tokenizer has already glued the sign to the
    ; literal -- so a signed literal standing in front of ** has to give its
    ; sign back before the power is taken.  Getting this wrong produces a
    ; different number rather than an error, which is the whole hazard of
    ; claiming signed literals in the tokenizer.
    (match
      ((match
         ((%py-signed? %head) (%py-op-is? (match ((eq? (rest toks) ()) ()) (#t (first (rest toks)))) "**"))
         (#t #f)) ((fn (_ r)
           (match
             ((= (char->int (Str8 ref 0 (%py-val %head))) 45) (pair (list (lit %py-neg) (first r)) (rest r)))
             (#t r)))
         (%py-power (pair (%py-signed-num %head) (rest toks)))))
      (#t (%py-power-tail toks)))))

; `await E` DELEGATES, which is what `yield from` does: the awaited
; coroutine's yields travel out to whoever is driving this one, and its
; return value is the expression's.  It takes a PRIMARY, so `await x ** 2`
; raises what was awaited rather than awaiting a power.
(def %py-power-tail
  (fn (_ toks)
    (def %base
      (match
        ((%py-kw? (match ((eq? toks ()) ()) (#t (first toks))) "await") (match
           ((eq? (first %py-in-async) ()) (Err raise (lit syntax)
            (match
              ((eq? (first %py-fn-depth) 0) "'await' outside function")
              (#t "'await' outside async function"))
            ()))
           (#t ((fn (_ r)
                   (%seq (%set-first! %py-awaits #t)
                   (pair (list (lit %py-await) (lit %py-gen) (first r)) (rest r))))
                 (%py-postfix (rest toks))))))
        (#t (%py-postfix toks))))
    (match
      ((%py-op-is? (match ((eq? (rest %base) ()) ()) (#t (first (rest %base)))) "**") ((fn (_ r)
           (pair (list (lit %py-pow) (first %base) (first r)) (rest r)))
         (%py-unary (rest (rest %base)))))
      (#t %base))))

; Calls, left-associative so f(1)(2) works when there is something to return a
; callable.  Subscripts and attributes belong here too and are not here yet.
; (joined-text . rest): the literal plus every literal with the same label that
; follows it directly.
; ADJACENT LITERALS JOIN, and a bytes literal's value is a byte LIST now
; while a str literal's is still text -- so the join is whichever one of
; those two the values are.
(def %py-adjacent
  (fn (self label acc toks)
    (if (if (null? toks) #f (eq? (%py-label (first toks)) label))
      (self label (%py-lit-join acc (%py-val (first toks))) (rest toks))
      (pair acc toks))))
; BOTH LITERAL VARIANTS ARE LISTS NOW -- a bytes literal's bytes, a str
; literal's utf-8 -- so adjacency is one join.
(def %py-lit-join (fn (_ a b) (%py-append a b)))
; `'a' b'b'`: adjacent literals join, and a str and a bytes cannot
(def %py-mixed-literals
  (fn (_) (Err raise (lit syntax) "cannot mix bytes and nonbytes literals" ())))

; A RUN OF ADJACENT TEXT LITERALS, which is where an f-string joins the
; others: Python concatenates the pieces, and one f-string among them makes
; the whole run one.  A plain piece beside it stays literal text, braces
; included, because only an f-string's own body carries fields.
(def %py-text-tok?
  (fn (_ t)
    (match ((eq? (%py-label t) (lit tok-string)) #t) (#t (eq? (%py-label t) (lit tok-fstring))))))
(def %py-text-run
  (fn (self toks acc)
    (if (if (null? toks) #f (%py-text-tok? (first toks)))
      (self (rest toks) (pair (first toks) acc))
      (pair (python-reverse acc) toks))))
(def %py-any-fstring?
  (fn (self ts)
    (if (null? ts)
      #f
      (if (eq? (%py-label (first ts)) (lit tok-fstring)) #t (self (rest ts))))))
(def %py-text-join
  (fn (self ts acc)
    (if (null? ts) acc (self (rest ts) (%py-append acc (%py-val (first ts)))))))
(def %py-text-parts
  (fn (self ts acc)
    (if (null? ts)
      acc
      (self (rest ts)
        (%py-append acc
          (if (eq? (%py-label (first ts)) (lit tok-fstring))
            (%py-fstring-parts (pb->str (%py-val (first ts))))
            (list (pb->str (%py-val (first ts))))))))))

; THE RUN'S CODE POINTS ARE DECIDED HERE, once, at parse time: the tokenizer
; hands over the utf-8 (it cannot reach python/str.x, which imports it), and
; the emitted form is the code point list itself rather than a decode the
; evaluator would repeat on every evaluation.
;
; AN f-STRING BODY IS SCANNED AS A PLATFORM STRING.  The token carries utf-8
; like a plain literal, but this body is not a value -- it is SOURCE,
; re-tokenized field by field -- and the scanner reads it with Str8 doors, so
; it crosses over here instead of being decoded to code points.  That makes a
; zero byte in a run holding an f-string raise where a plain run carries it:
; pb->str refuses rather than truncate.  It is the same limit the format
; engines have, and where the f-string case in 64-inplace-and-bytes.spec.md
; lands.
;
; AND THE RESULT IS A str.  %py-fjoin builds a PLATFORM string, which is right
; for the other caller -- a nested spec, handed to %py-format-spec as one.
; Here the value is what the program gets, so it crosses back: without this an
; f-string evaluated to a platform string and print showed it QUOTED (`x="7"`
; for `f'{x=}'`), because %py-display saw something that was not a str and fell
; through to %py-write.
(def %py-text-form
  (fn (_ ts)
    (if (%py-any-fstring? ts)
      (list (lit python-str-of-x)
        (list (lit %py-fjoin) (pair (lit list) (%py-text-parts ts ()))))
      (list (lit python-str-new) (pair (lit list) (%ps-decode (%py-text-join ts ()) ()))))))

; A DEF'S DOCSTRING is its body's first statement when that statement is a
; string literal and nothing more -- a run of adjacent ones, joined, but no
; f-string among them, which Python does not take as one.  The answer is the
; form that makes the str, or () when the body has none.
(def %py-docstring-form
  (fn (_ body)
    (let ((t (%py-skip-nl body)))
      (if (if (null? t) #f (eq? (%py-label (first t)) (lit tok-string)))
        (let ((r (%py-text-run t ())))
          (match
            ((%py-any-fstring? (first r)) ())
            ((null? (rest r)) (%py-text-form (first r)))
            ((eq? (%py-label (first (rest r))) (lit tok-newline)) (%py-text-form (first r)))
            ((%py-op-is? (first (rest r)) ";") (%py-text-form (first r)))
            (#t ())))
        ()))))

(set! %py-postfix
  (fn (_ toks)
    (def %a (%py-atom toks))
    (def %go
      (fn (self acc more)
        (match
          ((%py-group? (match ((eq? more ()) ()) (#t (first more))) "(")
            (self (%py-call-form acc (%py-group-of (first more)))
                  (rest more)))
          ; Attribute access binds like a call, and yields a VALUE -- the
          ; bound method -- so `f = x.append` works and a following `(` simply
          ; applies it.
          ((%py-op-is? (match ((eq? more ()) ()) (#t (first more))) ".")
            ((fn (_ n)
                (match
                  ((not (eq? (%py-label n) (lit tok-name))) (Err raise (lit syntax) "expected a name after ." ()))
                  (#t (%seq (%py-co-push! 2 (%py-val n))
                  (self (list (lit %py-getattr) acc (%py-val n))
                        (rest (rest more)))))))
              (match ((eq? (rest more) ()) ()) (#t (first (rest more))))))
          ; Subscript binds like a call: left-associative, same level.
          ((%py-group? (match ((eq? more ()) ()) (#t (first more))) "[")
            (self (%py-subscript-form acc (%py-group-of (first more))) (rest more)))
          (#t (pair acc more)))))
    (%go (first %a) (rest %a))))

(python-sweep!)
; --- Groups ------------------------------------------------------------------
;
; A BRACKETED RUN ARRIVES ALREADY NESTED.  python/tokens.x reads it through the
; engine's own reader loop, so it is one token -- (tok-group "[" (tok ...)) --
; whose contents are a complete token list ending exactly where the bracket did.
;
; Everything below is smaller because of that.  There is no closing bracket to
; find, so no "expected , or ] in list literal" scan.  And splitting on commas
; needs NO DEPTH COUNT, because an inner group is a single token at this level:
; the nesting the old scanners had to rediscover is already the layout.

(def %py-super-call?
  (fn (_ toks)
    (match
      ((%py-name-is? (match ((eq? toks ()) ()) (#t (first toks))) "super") (%py-group? (match ((eq? (rest toks) ()) ()) (#t (first (rest toks)))) "("))
      (#t #f))))

(def %py-group?
  (fn (_ t o)
    (match
      ((pair? t) (match ((eq? (first t) (lit tok-group)) (str=? (first (rest t)) o)) (#t #f)))
      (#t #f))))

(def %py-group-of (fn (_ t) (first (rest (rest t)))))
; How the group ENDED: the closing bracket it actually met, or nil for one
; that ran out at EOF.  python/tokens.x records the fact; judging it is here.
(def %py-group-closer (fn (_ t) (first (rest (rest (rest t))))))

(python-sweep!)
; --- A group has to have MET ITS CLOSER --------------------------------------
;
; The reader takes a bracket's contents by recursing, so a group that is never
; closed simply ends at EOF, and one closed by the WRONG bracket ends at the
; first closer, whichever bracket it closes.  Neither is an error to the lexer, which only
; nests -- both are errors here.  This is the half the comment in
; python/tokens.x has always promised: "which the parser reports".
;
; DEPTH FIRST, CONTENTS BEFORE THE GROUP ITSELF.  A group's ending is the last
; thing read of it, so checking its contents first names whichever bracket went
; wrong EARLIEST in the source.  `([1)` is the inner `[` meeting `)` -- not the
; outer `(` running out afterwards -- and that is what CPython says as well.

(def %py-closer-for
  (fn (_ open) (if (str=? open "(") ")" (if (str=? open "[") "]" "}"))))

; ONE WORDING FOR ONE FACT.  A closer that does not answer its opener reads the
; same whether the group came from the token stream or from inside an f-string
; field, so the sentence is written once.
(def %py-mismatch
  (fn (_ open shut)
    (Err raise (lit syntax)
      (Str8 append
        (Str8 append (Str8 append "closing parenthesis '" shut)
          "' does not match opening parenthesis '")
        (Str8 append open "'"))
      ())))

; Nil unless the pair is wrong, so a scanner can drop it into a sequence.
(def %py-pair-ok
  (fn (_ open shut)
    (if (str=? shut (%py-closer-for open)) () (%py-mismatch open shut))))

(def %py-group-ends-ok
  (fn (_ t)
    (let ((open (first (rest t))) (closer (%py-group-closer t)))
      (if (null? closer)
        (Err raise (lit syntax)
          (Str8 append (Str8 append "'" open) "' was never closed") ())
        (%py-pair-ok open closer)))))

; The other direction: a CLOSER WITH NOTHING OPEN.  The group reader eats the
; bracket that ends a group, so a close token that survives into a token list
; got there by having no group to end -- `1)`.  Its text reads like a block's.
(def %py-close-of (fn (_ t) (first (rest t))))

(def %py-groups-ok
  (fn (self toks)
    (match
      ((eq? toks ()) ())
      (#t ((fn (_ t)
              (%seq
          (match
            ((eq? (%py-label t) (lit tok-group))
              (%seq (self (%py-group-of t)) (%py-group-ends-ok t)))
            ((eq? (%py-label t) (lit tok-close))
              (Err raise (lit syntax)
                (Str8 append (Str8 append "unmatched '" (%py-close-of t)) "'") ()))
            ((%py-block? t) (self (%py-block-toks t)))
            (#t ()))
          (self (rest toks))))
            (first toks))))))

; A LAMBDA'S PARAMETER COMMAS ARE NOT SEPARATORS: `(lambda a, b: a)` is one
; lambda, not a tuple.  Both scanners copy a lambda's tokens through its
; colon; its body is a %py-test and stops at a comma on its own.
(def %py-lambda-head
  (fn (self toks acc)
    (if (null? toks) (pair (python-reverse acc) ())
      (if (%py-op-is? (first toks) ":")
        (pair (python-reverse (pair (first toks) acc)) (rest toks))
        (self (rest toks) (pair (first toks) acc))))))
; NOR ARE A COMPREHENSION TARGET'S: `f(x for a, b in y)` is one argument, a
; generator over pairs.  A target holds no `in`, so its first one ends it.
(def %py-for-head
  (fn (self toks acc)
    (if (null? toks) (pair (python-reverse acc) ())
      (if (%py-kw? (first toks) "in")
        (pair (python-reverse (pair (first toks) acc)) (rest toks))
        (self (rest toks) (pair (first toks) acc))))))
(def %py-comma-split
  (fn (self toks cur acc)
    (match
      ((eq? toks ())
        (python-reverse (match ((eq? cur ()) acc) (#t (pair (python-reverse cur) acc)))))
      ; AN EMPTY PART IS ONLY EVER THE LAST ONE.  `[1,]` is a trailing comma
      ; and ends at the arm above; a comma reached with nothing gathered is
      ; `[1,,]` or `[,1]`, which Python refuses in every one of the four
      ; places this splits -- a list, a call, a dict, a parameter list.  It
      ; used to be DROPPED, in silence: eval("[1,,]") answered [1].
      ((%py-op-is? (first toks) ",")
        (match
          ((eq? cur ()) (Err raise (lit syntax) "expected an expression before ','" (first toks)))
          (#t (self (rest toks) () (pair (python-reverse cur) acc)))))
      ((%py-kw? (first toks) "lambda")
        ((fn (_ h)
            (self (rest h) (%py-append (python-reverse (first h)) cur) acc))
          (%py-lambda-head toks ())))
      ((%py-kw? (first toks) "for")
        ((fn (_ h)
            (self (rest h) (%py-append (python-reverse (first h)) cur) acc))
          (%py-for-head toks ())))
      (#t (self (rest toks) (pair (first toks) cur) acc)))))

(def %py-has-comma?
  (fn (self toks)
    (match
      ((null? toks) #f)
      ((%py-op-is? (first toks) ",") #t)
      ((%py-kw? (first toks) "lambda")
        (self (rest (%py-lambda-head toks ()))))
      ((%py-kw? (first toks) "for")
        (self (rest (%py-for-head toks ()))))
      (#t (self (rest toks))))))

; A CONDITIONAL EXPRESSION sits above `or`: `a if c else b`, right-
; associative, the value chosen by %py-truthy like every condition.  This is
; the entry for a full expression; a comprehension's iterable and a for
; loop's stay on %py-or-e, because there `if` opens a clause -- Python's own
; grammar draws the line in the same place.
; `yield`, `yield v`, `yield a, b`, `yield from it`: an expression whose
; value is what send() passes back in.  %py-gen is the enclosing generator
; body's own parameter (see %py-def).
; A yield talks to the generator its function makes, so outside a def or a
; lambda there is none to talk to.
(def %py-yield-expr
  (fn (_ toks)
    (let ((after (rest toks)))
      (match
        ((eq? (first %py-fn-depth) 0)
          (Err raise (lit syntax) "'yield' outside function" ()))
        ((%py-kw? (if (null? after) () (first after)) "from")
          (%seq (if (null? (first %py-in-async)) ()
                  (Err raise (lit syntax) "'yield from' inside async function" ()))
          (let ((r (%py-test (rest after))))
            (pair (list (lit %py-yield-from) (lit %py-gen) (first r)) (rest r)))))
        ((match
           ((null? after) #t)
           ((eq? (%py-label (first after)) (lit tok-newline)) #t)
           ((%py-op-is? (first after) ")") #t)
           ((%py-op-is? (first after) "=") #t)
           (#t (%py-op-is? (first after) ",")))
          (pair (%py-yield-form ()) after))
        (#t
          (let ((r (%py-exprlist after)))
            (pair (%py-yield-form (first r)) (rest r))))))))
; a yield in an `async def` gives its value to the program awaiting the async
; generator, not to the event loop
(def %py-yield-form
  (fn (_ v)
    (list (if (null? (first %py-in-async)) (lit %py-yield) (lit %py-ayield))
      (lit %py-gen) v)))

; lambda params: expr -- the def emission's parameter machinery (defaults
; let-bound once, optionals on a dotted tail, a registered signature) with
; an expression body.  The parameters end at the first top-level colon.
(def %py-lambda-expr
  (fn (_ toks)
    (def split
      (fn (self ts acc)
        (if (null? ts) (Err raise (lit syntax) "expected : after lambda parameters" ())
          (if (%py-op-is? (first ts) ":") (pair (python-reverse acc) (rest ts))
            (self (rest ts) (pair (first ts) acc))))))
    (let ((sp (split (rest toks) ())))
      (def outer-co (first %py-co))
      (def co (%py-co-open))
      (def co-line (first %py-cur-line))
      (%set-first! %py-co co)
      (let ((sig (%py-params-of (first sp)))
            ; a lambda body is a function's, for a yield in it (%py-yield-expr),
            ; and owns its parameters (%py-fn-names)
            (b (let ((ps (%py-param-syms (%py-params-of (first sp)))))
                 (%py-scoped ps
                   (fn (_)
                     (%py-in-fn
                       ; nor is it an async function's, whatever it stands in
                       (fn (_)
                         (%py-async-as ()
                           (fn (_)
                             (%py-fn-names ps () () (fn (_) (%py-plain-test (rest sp)))))))))))))
        (%set-first! %py-co outer-co)
        (def names (first sig))
        (def syms (%py-strs->syms names))
        (def dflts (first (rest sig)))
        (def rest-name (first (rest (rest sig))))
        (def rest-sym (if (null? rest-name) () (%py-name->sym rest-name)))
        ; the **name, which a def's emission binds the same way
        (def kw-name (List ref 3 sig))
        (def kw-sym (if (null? kw-name) () (%py-name->sym kw-name)))
        (def kwonly (List ref 4 sig))
        (def nreq (- (python-length names) (python-length dflts)))
        ; a `:=` in the body binds the lambda's own name, as one in a def body
        ; does; the body's tokens are the ones its parse took
        (def own
          (%py-minus (%py-strs->syms (%py-walrus-names (%py-before (rest sp) (rest b)) ()))
            (%py-param-syms sig)))
        (def inner
          (if (null? own) (first b) (list (lit let) (%py-lets own () ()) (first b))))
        (def body ((%py-fn-prelude "<lambda>" names dflts rest-sym kw-sym kwonly nreq) inner))
        ; what its __code__ holds takes no default, as a def's does not
        (def code-body
          (if (if (null? dflts) (null? (%py-kwo-dflts kwonly ())) #f)
            body
            ((%py-fn-prelude "<lambda>" names () rest-sym kw-sym (%py-kwo-bare kwonly ())
               (python-length names))
              inner)))
        (def sig-form
          (list (lit python-sig!) (list (lit fn) (pair (lit %py-fn) (lit %py-more)) body)
            "<lambda>" (pair (lit list) names) nreq (not (null? rest-sym)) kw-name
            (pair (lit list) (%py-kwo-names kwonly ())) #t (list (lit %py-here))
            ; what its __code__ is made of (python/runtime-str.x)
            (list (lit lit)
              (list (list (lit fn) (pair (lit %py-fn) (lit %py-more)) code-body)
                "<lambda>" names (python-length names) (not (null? rest-sym)) kw-name
                (%py-kwo-names kwonly ()) (%py-co-close co co-line)))))
        (def all-dflts (%py-append dflts (%py-kwo-dflts kwonly ())))
        (pair (if (null? all-dflts) sig-form (list (lit let) (%py-dflt-lets all-dflts 0) sig-form))
          (rest b))))))

(def %py-test
  (fn (self toks)
    (def t (match ((eq? toks ()) ()) (#t (first toks))))
    (match
      ((%py-walrus-at? toks) (%py-walrus toks))
      ((%py-kw? t "lambda") (%py-lambda-expr toks))
      ((%py-kw? t "yield") (%py-yield-expr toks))
      (#t
        ((fn (_ r)
            ((fn (_ nx)
                (match
              ((%py-op-is? nx ":=") (%py-walrus-refusal (first r)))
              ((%py-kw? nx "if")
                ((fn (_ c)
                    (match
                      ((not (%py-kw? (match ((eq? (rest c) ()) ()) (#t (first (rest c)))) "else")) (Err raise (lit syntax) "expected else after a conditional expression" ()))
                      (#t ((fn (_ e)
                              (pair (list (lit if) (list (lit %py-truthy) (first c)) (first r) (first e))
                        (rest e)))
                            (self (rest (rest c)))))))
                  (%py-or-e (rest (rest r)))))
              (#t r)))
              (match ((eq? (rest r) ()) ()) (#t (first (rest r))))))
          (%py-or-e toks))))))

; An assignment expression, `NAME := value`: the value is stored in NAME and
; is the expression's answer.  NAME belongs to the scope the expression is
; in, a comprehension's enclosing one included, since a comprehension binds
; only its for targets; the scans that hoist a scope's names find it there
; (%py-walrus-names).
(def %py-walrus-at?
  (fn (_ toks)
    (match
      ((match ((eq? toks ()) #f) (#t (eq? (%py-label (first toks)) (lit tok-name)))) (%py-op-is? (match ((eq? (rest toks) ()) ()) (#t (first (rest toks)))) ":="))
      (#t #f))))
(def %py-walrus
  (fn (_ toks)
    (def name (%py-val (first toks)))
    (def sym (%py-target-sym name "use assignment expressions with"))
    (if (%py-seen? sym (first %py-comp-iter-syms))
      (Err raise (lit syntax)
        (Str8 append "assignment expression cannot rebind comprehension iteration variable '"
          (Str8 append name "'")) ())
      (let ((v (%py-test (rest (rest toks)))))
        (pair (list (lit %seq) (list (lit set!) sym (first v)) sym) (rest v))))))
; Only a name takes `:=`; the refusal names what stood there instead, in
; CPython's words.
(def %py-walrus-refusal
  (fn (_ form)
    (Err raise (lit syntax)
      (Str8 append "cannot use assignment expressions with "
        (match
          ((not (pair? form)) "literal")
          ((eq? (first form) (lit python-str-new)) "literal")
          ((eq? (first form) (lit %py-index)) "subscript")
          ((eq? (first form) (lit %py-slice)) "subscript")
          ((eq? (first form) (lit %py-getattr)) "attribute")
          ((eq? (first form) (lit %py-call)) "function call")
          ((eq? (first form) (lit %py-apply-any)) "function call")
          ((eq? (first form) (lit %py-kwcall)) "function call")
          ((eq? (first form) (lit %py-kwcall-attr)) "function call")
          ((eq? (first form) (lit %py-mktuple)) "tuple")
          (#t "expression")))
      ())))

(python-sweep!)
; One complete expression from a complete token list -- anything left over is a
; syntax error HERE, where the bracket that bounded it is known.
; A GENERATOR EXPRESSION is a comprehension whose action is a yield, wrapped
; as a generator body: `(x for x in y)` and the bare `f(x for x in y)`.
;
; Its first iterable is opened where the expression stands, when it is made;
; the rest runs in the body.  With an `async for` or an await in that rest it
; is an ASYNC generator, and may be one inside a plain function too.
(def %py-top-for?
  (fn (self toks)
    (match ((eq? toks ()) #f) ((%py-kw? (first toks) "for") #t) (#t (self (rest toks))))))
(def %py-genexp
  (fn (_ elems)
    (let ((outer (first %py-in-async)) (awaits (first %py-awaits)))
      (%set-first! %py-awaits ())
      (let ((got (%py-async-as #t (fn (_) (%py-genexp-parts elems outer)))))
        (let ((cls (rest got)) (async? (first %py-awaits)))
          ; only the first iterable's awaits are the enclosing function's
          (%set-first! %py-awaits (if (%py-clause-awaits? (first cls)) #t awaits))
          (list (lit let) (list (list (lit %py-src0) (%py-clause-src (first cls))))
            (list (if (null? async?) (lit %py-gen-new) (lit %py-agen-new))
              (list (lit fn) (list (lit _) (lit %py-gen))
                (list (lit %py-escape)
                  (list (lit fn) (list (lit _) (lit %py-return))
                    (list (lit %seq)
                      (%py-comp-fold
                        (pair (%py-clause-with-src (first cls) (lit %py-src0)) (rest cls))
                        (list (if (null? async?) (lit %py-yield) (lit %py-ayield))
                          (lit %py-gen) (first got)))
                      ()))))
              "<genexpr>")))))))
; the element's form and the clauses
(def %py-genexp-parts
  (fn (_ elems outer)
    (let ((r (%py-comp-scoped elems (fn (_) (%py-test elems)))))
      (if (not (%py-for-at? (rest r)))
        (Err raise (lit syntax) "expected for in generator expression" ())
        (pair (first r) (%py-comp-clauses (rest r) () outer))))))
; a clause begins here: `for`, or `async for`
(def %py-for-at?
  (fn (_ toks)
    (match
      ((null? toks) #f)
      ((%py-kw? (first toks) "for") #t)
      (#t (%py-async-for-at? toks)))))
(def %py-async-for-at?
  (fn (_ toks)
    (match
      ((not (%py-kw? (first toks) "async")) #f)
      ((null? (rest toks)) #f)
      (#t (%py-kw? (first (rest toks)) "for")))))

(def %py-expr-of
  (fn (_ toks)
    (if (null? toks)
      (Err raise (lit syntax) "expected an expression" ())
    (if (%py-top-for? toks)
      (%py-genexp toks)
      (let ((r (%py-test toks)))
        (if (null? (rest r))
          (first r)
          (Err raise (lit syntax) "unexpected token after an expression" ())))))))

(def %py-exprs-of
  (fn (self parts acc)
    (if (null? parts)
      (python-reverse acc)
      (self (rest parts) (pair (%py-expr-of (first parts)) acc)))))

(def %py-group-exprs
  (fn (_ elems) (%py-exprs-of (%py-comma-split elems () ()) ())))

; A CALL WITH A *spread BECOMES apply: the argument parts are gathered into
; segments -- (list e1 e2) for plain arguments, (python-iter-elems s) for a
; spread -- and %py-splat concatenates them into the one argument list.
; Without a spread the call is the plain form it always was.
(def %py-spread-part?
  (fn (_ part) (if (null? part) #f (%py-op-is? (first part) "*"))))

; A keyword argument is NAME = EXPR as one comma-part.
(def %py-kw-part?
  (fn (_ part)
    (match
      ((null? part) #f)
      ((null? (rest part)) #f)
      ((eq? (%py-label (first part)) (lit tok-name))
        (%py-op-is? (first (rest part)) "="))
      (#t #f))))

; The positional arguments as one form: (list e1 e2) without a spread, or
; (%py-splat ...) when there is one.
(def %py-args-form
  (fn (_ parts)
    (def any-spread
      (fn (self ps)
        (if (null? ps) #f (if (%py-spread-part? (first ps)) #t (self (rest ps))))))
    (if (not (any-spread parts))
      (pair (lit list) (%py-exprs-of parts ()))
      (do
        (def segs
          (fn (self ps run acc)
            (if (null? ps)
              (python-reverse (if (null? run) acc (pair (pair (lit list) (python-reverse run)) acc)))
              (if (%py-spread-part? (first ps))
                (self (rest ps) ()
                  (pair (list (lit python-iter-elems) (%py-expr-of (rest (first ps))))
                    (if (null? run) acc (pair (pair (lit list) (python-reverse run)) acc))))
                (self (rest ps) (pair (%py-expr-of (first ps)) run) acc)))))
        (pair (lit %py-splat) (segs parts () ()))))))

; A CALL WITH KEYWORDS GOES THROUGH %py-kwcall, which needs the callee's
; parameter names; a method call keeps the object and the name apart
; (%py-kwcall-attr) so the method's own signature is reachable without the
; bound closure in between.
; A `**d` ARGUMENT IS A KEYWORD SPREAD: the dict's entries become keyword
; arguments, in the order the dict holds them, alongside any written by name.
(def %py-kwspread-part?
  (fn (_ part) (if (null? part) #f (%py-op-is? (first part) "**"))))

; A BARE dir(), locals() OR vars() IS THE NAMES WHERE IT IS CALLED, which only
; the call's own environment can answer, so the call hands that over
; (python/runtime-flow.x, %py-bare-call) -- and in a class body, whose names
; are the class's rows rather than an environment, those rows.
(def %py-call-form
  (fn (_ f elems)
    (match
      ((if (null? elems) (not (%py-bare-callee? f)) #t) (%py-call-form-args f elems))
      ((null? (first %py-class-level))
        (list (lit %py-bare-call) (list (lit lit) f) (list (lit %py-here))))
      (#t
        (list (lit %py-bare-class) (list (lit lit) f) (lit %py-crows) (list (lit %py-here)))))))
(def %py-bare-callee?
  (fn (_ f)
    (match
      ((eq? f (lit %py-dir)) #t)
      ((eq? f (lit %py-locals)) #t)
      (#t (eq? f (lit %py-vars))))))

(def %py-call-form-args
  (fn (_ f elems)
    (def parts (%py-comma-split elems () ()))
    (def kws
      (fn (self ps)
        (if (null? ps) ()
          (if (%py-kw-part? (first ps))
            (pair (list (lit pair) (%py-val (first (first ps)))
                    (%py-plain-expr-of (rest (rest (first ps)))))
              (self (rest ps)))
            (self (rest ps))))))
    (def spreads
      (fn (self ps)
        (if (null? ps) ()
          (if (%py-kwspread-part? (first ps))
            (pair (%py-expr-of (rest (first ps))) (self (rest ps)))
            (self (rest ps))))))
    (def poss
      (fn (self ps)
        (match
          ((null? ps) ())
          ((%py-kw-part? (first ps)) (self (rest ps)))
          ((%py-kwspread-part? (first ps)) (self (rest ps)))
          (#t (pair (first ps) (self (rest ps)))))))
    ; Python's order: a positional before any keyword, a * before any **
    (def order-ok!
      (fn (self ps seen-kw seen-dstar)
        (match
          ((null? ps) ())
          ((%py-kwspread-part? (first ps)) (self (rest ps) seen-kw #t))
          ((%py-kw-part? (first ps)) (self (rest ps) #t seen-dstar))
          ((%py-spread-part? (first ps))
            (if seen-dstar
              (Err raise (lit syntax)
                "iterable argument unpacking follows keyword argument unpacking" ())
              (self (rest ps) seen-kw seen-dstar)))
          (seen-dstar
            (Err raise (lit syntax)
              "positional argument follows keyword argument unpacking" ()))
          (seen-kw
            (Err raise (lit syntax) "positional argument follows keyword argument" ()))
          (#t (self (rest ps) seen-kw seen-dstar)))))
    (order-ok! parts #f #f)
    (def kw-forms (kws parts))
    (def kw-spreads (spreads parts))
    ; the keyword list, with every spread dict merged onto the written ones
    (def kw-all
      (if (null? kw-spreads)
        (pair (lit list) kw-forms)
        (list (lit %py-kw-spread) (pair (lit list) kw-forms)
          (pair (lit list) kw-spreads))))
    (if (if (null? kw-forms) (null? kw-spreads) #f)
      (let ((a (%py-args-form parts)))
        ; both go through the runtime's call door (%py-call), which applies a
        ; function, a class, a callable object or a bound method, and refuses
        ; anything else; a spread hands its arguments over as one list
        (if (eq? (first a) (lit list))
          (pair (lit %py-call) (pair f (rest a)))
          (list (lit %py-apply-any) f a)))
      (let ((pos (%py-args-form (poss parts))))
        (if (if (pair? f) (eq? (first f) (lit %py-getattr)) #f)
          (list (lit %py-kwcall-attr) (first (rest f)) (first (rest (rest f)))
            pos kw-all)
          (list (lit %py-kwcall) f pos kw-all))))))

; A dict entry: KEY : VALUE, split at the first colon of one comma-part.
(def %py-colon-split
  (fn (self toks acc)
    (if (null? toks)
      (Err raise (lit syntax) "expected : after a dict key" ())
      (if (%py-op-is? (first toks) ":")
        (pair (python-reverse acc) (rest toks))
        (self (rest toks) (pair (first toks) acc))))))

(def %py-entries-of
  (fn (self parts acc)
    (if (null? parts)
      (python-reverse acc)
      (let ((kv (%py-colon-split (first parts) ())))
        (self (rest parts)
          (pair
            (list (lit pair) (%py-plain-expr-of (first kv)) (%py-plain-expr-of (rest kv)))
            acc))))))

(python-sweep!)
; --- Comprehensions ----------------------------------------------------------
;
; A comprehension is a bracket group whose contents contain a top-level `for` --
; and since a nested group is ONE token here, "top-level" is a flat scan, not a
; depth count.
;
; THE VARIABLE IS A let, NOT A HOISTED set!.  Python 3 gives a comprehension
; its own scope: `x = 5` then `[x for x in [9]]` leaves x at 5.  A let binds in
; the frame and vanishes with it, which is exactly that rule -- the hoisting
; the statement-level `for` needs is precisely what this must NOT do.
;
; Each `for` clause becomes the same self-recursive loop the statement emits;
; each `if` clause asks %py-truthy, as every condition now does.  A list
; accumulates through a cell and reverses once at the end.  A dict builds
; through %py-dset, so a duplicate key OVERWRITES -- Python's rule, and it
; falls out of the store function rather than needing a dedup pass.

; A subscript group with a top-level `:` is a SLICE -- flat scan, since a
; nested group is one token, so `d[{'a': 1}]`'s inner colon cannot mislead it.
(def %py-slice-group?
  (fn (self toks)
    (if (null? toks)
      #f
      (if (%py-op-is? (first toks) ":") #t (self (rest toks))))))

; Split on top-level colons into up to three segments, empties kept: `[::2]` is
; (() () (2)).  A fourth segment is a syntax error, as it is in Python.
(def %py-slice-segs ())
(set! %py-slice-segs
  (fn (self toks cur acc)
    (if (null? toks)
      (python-reverse (pair (python-reverse cur) acc))
      (if (%py-op-is? (first toks) ":")
        (if (>= (%py-count acc) 2)
          (Err raise (lit syntax) "too many colons in a subscript" ())
          (self (rest toks) () (pair (python-reverse cur) acc)))
        (self (rest toks) (pair (first toks) cur) acc)))))

; An empty segment is the default, spelled () in the emission; a present one is
; a full expression.
(def %py-slice-part
  (fn (_ seg) (if (null? seg) () (%py-expr-of seg))))

; The three part forms of a slice -- start, stop, step -- whether they go to
; %py-slice with the sequence or into a slice object.
(def %py-slice-args
  (fn (_ elems)
    (let ((segs (%py-slice-segs elems () ())))
      (list
        (%py-slice-part (first segs))
        (%py-slice-part (if (null? (rest segs)) () (first (rest segs))))
        (%py-slice-part
          (if (null? (rest segs)) ()
            (if (null? (rest (rest segs))) ()
              (first (rest (rest segs))))))))))

(def %py-slice-form
  (fn (_ acc elems) (pair (lit %py-slice) (pair acc (%py-slice-args elems)))))

; A SUBSCRIPT IS ONE EXPRESSION OR A TUPLE OF THEM.  With a top-level comma it
; is a tuple -- `d[1, 2]` looks up the key (1, 2), and `d[1,]` the key (1,) --
; and each part of it that has a colon of its own is a slice OBJECT, since only
; a class's __getitem__ or a dict's lookup ever receives one: `a[1:2, 4:5]`
; hands __getitem__ a tuple of two slices.  Without a comma it is the slice a
; sequence walks, or a plain index, as before.
(def %py-subscript-form
  (fn (_ acc elems)
    (match
      ((%py-has-comma? elems)
        (list (lit %py-index) acc
          (pair (lit %py-mktuple)
            (%py-subscript-parts (%py-comma-split elems () ()) ()))))
      ((%py-slice-group? elems) (%py-slice-form acc elems))
      (#t (list (lit %py-index) acc (%py-expr-of elems))))))

(def %py-subscript-parts
  (fn (self parts acc)
    (if (null? parts)
      (python-reverse acc)
      (self (rest parts)
        (pair
          (if (%py-slice-group? (first parts))
            (pair (lit %py-sl-new) (%py-slice-args (first parts)))
            (%py-expr-of (first parts)))
          acc)))))

(def %py-top-colon?
  (fn (self toks)
    (match
      ((null? toks) #f)
      ((%py-kw? (first toks) "lambda")
        (self (rest (%py-lambda-head toks ()))))
      ((%py-op-is? (first toks) ":") #t)
      (#t (self (rest toks))))))

(def %py-comp?
  (fn (self toks)
    (if (null? toks)
      #f
      (if (%py-kw? (first toks) "for") #t (self (rest toks))))))

; ((sym (List ref N %py-unpacked)) ...) for a tuple target's inner let
; Each target of a target list, bound to its place in the unpacked values:
; the first, then the first of the rest, and so on down the list.
(def %py-comp-refs
  (fn (self syms at acc)
    (if (null? syms)
      (python-reverse acc)
      (self (rest syms) (list (lit rest) at)
        (pair (list (first syms) (list (lit first) at)) acc)))))

; A clause's body as a function of one item: a single name is the
; function's parameter, and a target list unpacks the item.  Any other tree
; -- nested, starred -- binds its names to nothing in a let of the body's
; own and assigns the item to the tree there (%py-for-bind).
(def %py-comp-body
  (fn (_ tree inner)
    (let ((syms (%py-flat-syms tree)))
      (match
        ((null? syms)
          (list (lit fn) (list (lit _) (lit %py-item))
            (list (lit let)
              (List map (fn (_ s) (list s ()))
                (%py-syms-of (python-reverse (%py-tree-names tree ())) ()))
              (list (lit %seq) (%py-for-bind tree) inner))))
        ((null? (rest syms))
          (list (lit fn) (list (lit _) (first syms)) inner))
        (#t
          (list (lit fn) (list (lit _) (lit %py-item))
            (list (lit let)
              (list (list (lit %py-unpacked)
                      (list (lit %py-unpack) (lit %py-item) (%py-count syms))))
              (list (lit let) (%py-comp-refs syms (lit %py-unpacked) ()) inner))))))))

; The body runs on each item of the source the iterable opens, read a step
; at a time where the source is one (%py-comp-each).
(def %py-comp-loop
  (fn (_ tree iter inner)
    (list (lit %py-comp-each) iter (%py-comp-body tree inner))))
(def %py-acomp-loop
  (fn (_ tree iter inner)
    (list (lit %py-acomp-each) (lit %py-gen) iter (%py-comp-body tree inner))))

; (for TREE SOURCE-FORM ASYNC? AWAITS?) and (if COND-FORM), in source order.
; AWAITS? is whether the first clause's iterable holds an await, which is the
; enclosing function's: OUTER is what %py-in-async is there.  The first iterable
; is evaluated in the enclosing scope, as in Python, so it is compiled before the
; names the clauses bind are in scope, and every clause after it with them.
(def %py-comp-clauses ())
(set! %py-comp-clauses
  (fn (self toks acc outer)
    (match
      ((null? toks) (python-reverse acc))
      ((%py-for-at? toks)
        (let ((async? (%py-async-for-at? toks)))
          (let ((n (%py-for-target (rest (if async? (rest toks) toks)))))
            (let ((it (if (null? acc) (%py-first-iter (rest n) outer)
                        (pair #f (%py-or-e (rest n))))))
              (if async? (%py-async-comp!) ())
              (let ((left (rest (rest it)))
                    (more (pair (list (lit for) (first n)
                                  (list (if async? (lit %py-aiter) (lit %py-iter-open))
                                    (first (rest it)))
                                  async? (first it))
                            acc)))
                (if (null? acc)
                  (%py-comp-scoped toks (fn (_) (self left more outer)))
                  (self left more outer)))))))
      ((%py-kw? (first toks) "if")
        (let ((c (%py-or-e (rest toks))))
          (self (rest c) (pair (list (lit if) (first c)) acc) outer)))
      (#t
        (Err raise (lit syntax) "unexpected token in comprehension" (first toks))))))

; The first iterable, (AWAITS? FORM . rest), its awaits kept apart.
(def %py-first-iter
  (fn (_ toks outer)
    (let ((seen (first %py-awaits)))
      (%set-first! %py-awaits ())
      (let ((it (%py-async-as outer (fn (_) (%py-or-e toks)))))
        (let ((mine (not (null? (first %py-awaits)))))
          (%seq (%set-first! %py-awaits seen) (pair mine it)))))))
; An `async for` clause awaits, so it needs somewhere to.
(def %py-async-comp!
  (fn (_)
    (if (null? (first %py-in-async))
      (Err raise (lit syntax)
        "asynchronous comprehension outside of an asynchronous function" ())
      (%set-first! %py-awaits #t))))
; the clauses of a list, set or dict comprehension, which runs where it
; stands, so every await in it is the enclosing function's
(def %py-comp-clauses-here
  (fn (_ toks)
    (let ((cls (%py-comp-clauses toks () (first %py-in-async))))
      (%seq (if (%py-clause-awaits? (first cls)) (%set-first! %py-awaits #t) ()) cls))))
(def %py-clause-src (fn (_ c) (first (rest (rest c)))))
(def %py-clause-async? (fn (_ c) (List ref 3 c)))
(def %py-clause-awaits? (fn (_ c) (List ref 4 c)))
(def %py-clause-with-src
  (fn (_ c src) (pair (first c) (pair (first (rest c)) (pair src (rest (rest (rest c))))))))

; First clause outermost: front recursion nests them the way they read.
(def %py-comp-fold ())
(set! %py-comp-fold
  (fn (self clauses inner)
    (if (null? clauses)
      inner
      (let ((c (first clauses)))
        (if (eq? (first c) (lit for))
          ((if (%py-clause-async? c) %py-acomp-loop %py-comp-loop)
            (first (rest c)) (%py-clause-src c)
            (self (rest clauses) inner))
          (list (lit if)
            (list (lit %py-truthy) (first (rest c)))
            (self (rest clauses) inner)
            ()))))))

(def %py-listcomp
  (fn (_ elems)
    (let ((r (%py-comp-scoped elems (fn (_) (%py-test elems)))))
      (if (not (%py-for-at? (rest r)))
        (Err raise (lit syntax) "expected for in comprehension" ())
        (let ((cls (%py-comp-clauses-here (rest r))))
          (list (lit let)
            (list (list (lit %py-acc) (list (lit pair) () ())))
            (list (lit %seq)
              (%py-comp-fold cls
                (list (lit %set-first!) (lit %py-acc)
                  (list (lit pair) (first r)
                    (list (lit first) (lit %py-acc)))))
              (list (lit python-list-new)
                (list (lit List) (lit reverse)
                  (list (lit first) (lit %py-acc)))))))))))

(def %py-setcomp
  (fn (_ elems)
    (let ((r (%py-comp-scoped elems (fn (_) (%py-test elems)))))
      (if (not (%py-for-at? (rest r)))
        (Err raise (lit syntax) "expected for in comprehension" ())
        (let ((cls (%py-comp-clauses-here (rest r))))
          (list (lit let)
            (list (list (lit %py-acc) (list (lit pair) () ())))
            (list (lit %seq)
              (%py-comp-fold cls
                (list (lit %set-first!) (lit %py-acc)
                  (list (lit %py-set-put) (list (lit first) (lit %py-acc)) (first r))))
              (list (lit %py-set-new) #f (list (lit first) (lit %py-acc))))))))))

(def %py-dictcomp
  (fn (_ elems)
    (let ((k (%py-comp-scoped elems (fn (_) (%py-test elems)))))
      (if (not (%py-op-is? (if (null? (rest k)) () (first (rest k))) ":"))
        (Err raise (lit syntax) "expected : in dict comprehension" ())
        (let ((v (%py-comp-scoped elems (fn (_) (%py-test (rest (rest k)))))))
          (if (not (%py-for-at? (rest v)))
            (Err raise (lit syntax) "expected for in comprehension" ())
            (let ((cls (%py-comp-clauses-here (rest v))))
              (list (lit let)
                (list (list (lit %py-acc) (list (lit %py-mkdict))))
                (list (lit %seq)
                  (%py-comp-fold cls
                    (list (lit %py-dset) (lit %py-acc) (first k) (first v)))
                  (lit %py-acc))))))))))

; AN EXPRESSION LIST IS A BARE TUPLE.  `x = 1, 2` and `return 1, 2` need no
; parens in Python, and this is the rule that says so -- one comparison, and if
; a comma follows, everything up to the end of the line becomes a tuple.
(def %py-exprlist-rest ())
(set! %py-exprlist-rest
  (fn (self toks acc)
    (if (if (null? toks) #t
          (if (eq? (%py-label (first toks)) (lit tok-newline)) #t
            (%py-block? (first toks))))
      (pair (python-reverse acc) toks)
      (let ((r (%py-plain-test toks)))
        (if (%py-op-is? (if (null? (rest r)) () (first (rest r))) ",")
          (self (rest (rest r)) (pair (first r) acc))
          (pair (python-reverse (pair (first r) acc)) (rest r)))))))

(def %py-exprlist
  (fn (_ toks)
    (let ((r (%py-plain-test toks)))
      (if (not (%py-op-is? (if (null? (rest r)) () (first (rest r))) ","))
        r
        (let ((m (%py-exprlist-rest (rest (rest r)) (list (first r)))))
          (pair (pair (lit %py-mktuple) (first m)) (rest m)))))))

; Where CPython's grammar takes no bare assignment expression, one is refused:
; an expression list -- a statement, an assignment's value, a return value --
; eval's input, a lambda's body, a default, a keyword argument's value, and
; a dict's key or value.  In brackets it may stand anywhere.
(def %py-no-walrus!
  (fn (_ toks)
    (if (%py-walrus-at? toks) (Err raise (lit syntax) "invalid syntax" ()) ())))
(def %py-plain-test
  (fn (_ toks) (%seq (%py-no-walrus! toks) (%py-test toks))))
(def %py-plain-expr-of
  (fn (_ toks) (%seq (%py-no-walrus! toks) (%py-expr-of toks))))

(python-sweep!)
; Arguments up to the closing paren.  A trailing comma is legal Python and costs
; one branch to accept.

(set! %py-atom
  (fn (_ toks)
    (match ((eq? toks ())
      (Err raise (lit syntax) "unexpected end of input in expression" ()))
      (#t (let ((t (first toks)))
        (match
          ((eq? (%py-label t) (lit tok-number))
            ((fn (_ v)
                (%seq (match ((number? v) (%py-co-push! 1 v)) (#t ()))
                (pair v (rest toks))))
              (%py-num (%py-val t) (%py-tok-number-label t))))
          ; A str LITERAL'S CODE POINTS ARE DECIDED HERE, once, at parse
          ; time: the tokenizer hands over the utf-8 (it cannot reach
          ; python/str.x, which imports it), and the emitted form is the
          ; code point list itself rather than a decode the evaluator would
          ; repeat on every evaluation.
          ((%py-text-tok? t)
            ((fn (_ r)
                (match
                  ((match
                     ((eq? (rest r) ()) #f)
                     (#t (eq? (%py-label (first (rest r))) (lit tok-bytes)))) (%py-mixed-literals))
                  (#t (%seq (%py-co-text! (first r))
                  (pair (%py-text-form (first r)) (rest r))))))
              (%py-text-run toks ())))
          ; THE VALUE IS A BYTE LIST, so it is emitted as one: a (list ...)
          ; form the evaluator builds, not a datum standing where a form
          ; belongs.
          ((eq? (%py-label t) (lit tok-bytes))
            ((fn (_ r)
                (match
                  ((match ((eq? (rest r) ()) #f) (#t (%py-text-tok? (first (rest r))))) (%py-mixed-literals))
                  (#t (pair (list (lit python-bytes-new) (pair (lit list) (first r)))
                  (rest r)))))
              (%py-adjacent (lit tok-bytes) (%py-val t) (rest toks))))
          ((%py-super-call? toks)
            (match
              ; super(type, obj): the arguments go through to the runtime
              ((not (eq? (%py-group-of (first (rest toks))) ()))
                (pair (pair (lit %py-super-args) (%py-group-exprs (%py-group-of (first (rest toks)))))
                  (rest (rest toks))))
              ((eq? (first %py-current-class) ())
                (Err raise (lit syntax) "super() outside a class" ()))
              ((eq? (first %py-current-self) ())
                (Err raise (lit syntax) "super() outside a method" ()))
              (#t
                (pair
                  (list (lit %py-super)
                    (first %py-current-class) (first %py-current-self))
                  (rest (rest toks))))))
          ((eq? (%py-label t) (lit tok-name))
            (pair (%py-name-read (%py-val t)) (rest toks)))
          ((%py-group? t "{")
            ((fn (_ g)
                (match
                  ((%py-comp? g) (pair (match ((%py-top-colon? g) (%py-dictcomp g)) (#t (%py-setcomp g))) (rest toks)))
                  ((match ((eq? g ()) #t) (#t (%py-top-colon? g))) (pair
                    (pair (lit %py-mkdict) (%py-entries-of (%py-comma-split g () ()) ()))
                    (rest toks)))
                  (#t (pair (pair (lit %py-mkset) (%py-group-exprs g)) (rest toks)))))
              (%py-group-of t)))
          ((%py-group? t "[")
            (match
              ((%py-comp? (%py-group-of t)) (pair (%py-listcomp (%py-group-of t)) (rest toks)))
              (#t (pair
                (pair (lit %py-mklist) (%py-group-exprs (%py-group-of t)))
                (rest toks)))))
          ((%py-group? t "(")
            ((fn (_ elems)
                (match
                  ((eq? elems ()) (pair (list (lit %py-mktuple)) (rest toks)))
                  ((%py-has-comma? elems) (pair
                    (pair (lit %py-mktuple) (%py-group-exprs elems))
                    (rest toks)))
                  (#t (pair (%py-expr-of elems) (rest toks)))))
              (%py-group-of t)))
          ; `...` -- three `.` operators where a primary belongs.  The
          ; tokenizer pairs nothing on `.` and a pair rule there would have
          ; to be told apart from `1.` and `.5` first; here a `.` cannot
          ; mean attribute access, so the three read unambiguously.
          ((%py-ellipsis? toks) (pair (lit %py-Ellipsis) (rest (rest (rest toks)))))
          (#t (Err raise (lit syntax) "unexpected token in expression" t))))))))

(def %py-ellipsis?
  (fn (_ toks)
    (if (%py-op-is? (if (null? toks) () (first toks)) ".")
      (let ((r (rest toks)))
        (if (%py-op-is? (if (null? r) () (first r)) ".")
          (%py-op-is? (if (null? (rest r)) () (first (rest r))) ".")
          #f))
      #f)))

(python-sweep!)
; --- f-strings ---------------------------------------------------------------
;
; AN f-STRING IS A JOIN OF PARTS, expanded at parse time: literal text between
; fields, and for each {expr!conv:spec} a (%py-fmtfield EXPR "conv" SPEC)
; form whose EXPR is the field's source re-tokenized and parsed right here,
; and whose SPEC is a plain string or -- when it holds fields of its own, the
; nested-replacement case -- another expansion.  {{ and }} are literal braces.
(def %py-fs-code (fn (_ s i) (char->int (Str8 ref i s))))

(def %py-fs-open?  (fn (_ c) (if (= c 40) #t (if (= c 91) #t (= c 123)))))
(def %py-fs-shut?  (fn (_ c) (if (= c 41) #t (if (= c 93) #t (= c 125)))))
(def %py-fs-quote? (fn (_ c) (if (= c 39) #t (= c 34))))

; Past the string literal whose opening quote is at i - 1.  A backslash takes
; the next character with it; an unterminated literal runs to the end, where
; the scanner below turns it into "expecting '}'" like any other short field.
(def %py-fs-string-end
  (fn (self s i q)
    (if (>= i (Str8 length s))
      i
      (let ((c (%py-fs-code s i)))
        (if (= c 92) (self s (+ i 2) q)
          (if (= c q) (+ i 1) (self s (+ i 1) q)))))))

; The index of the } that closes the field opened at i (which is just past
; the {), counting nested braces.  THE str.format TEMPLATE SCANNER: a field
; there is a name and a format spec, not an expression, so braces are all it
; has to count.  python/runtime.x is the other caller.
(def %py-fs-close
  (fn (self s i depth)
    (if (>= i (Str8 length s))
      (Err raise (lit syntax) "f-string: expecting '}'" ())
      (let ((c (%py-fs-code s i)))
        (if (= c 123) (self s (+ i 1) (+ depth 1))
          (if (= c 125)
            (if (= depth 0) i (self s (+ i 1) (- depth 1)))
            (self s (+ i 1) depth)))))))

; AN f-STRING IN A FIELD (Python 3.12, PEP 701) may use the field's own
; quote, f"a{f"b{x}c"}d", so its end is not the next quote: its fields are
; skipped whole, each by %py-fs-expr-close, as the tokenizer's body does
; (python/tokens.x, %py-fb-step).  Is the quote at i an f-string's -- f or F
; before it, or r or R after one?
(def %py-fs-f-quote?
  (fn (_ s i)
    (def f? (fn (_ c) (if (= c 102) #t (= c 70))))
    (def at (fn (_ j) (if (< j 0) 0 (%py-fs-code s j))))
    (match
      ((f? (at (- i 1))) #t)
      ((if (= (at (- i 1)) 114) #t (= (at (- i 1)) 82)) (f? (at (- i 2))))
      (#t #f))))
(def %py-fs-fstring-end ())

; The same question for an F-STRING field, whose contents are an EXPRESSION --
; and that is the whole difference.  Answers the index of the closing }, given
; the brackets still open (innermost first, as their own text).
;
; A COUNTER WOULD NOT DO.  `}` is both a bracket and the thing that ends a
; field, and which one it is depends on what is open: in `f"{ {1:2} }"` it
; closes the dict, in `f"{(1}"` it is a closer that answers the wrong opener --
; the error CPython reports there, and one a depth count cannot tell from the
; end of a field.  Holding the openers themselves is what separates the two.
;
; AND IT HAS TO KNOW STRINGS, or the brackets inside one would be counted:
; `f"{'('}"` is a perfectly good field whose text is a parenthesis.  That is
; exactly what str.format must NOT do -- a quote there is a fill character or
; part of a key -- which is why these are two scanners and not one with a flag.
(def %py-fs-expr-close
  (fn (self s i open)
    (if (>= i (Str8 length s))
      (Err raise (lit syntax) "f-string: expecting '}'" ())
      (let ((c (%py-fs-code s i)))
        (match
          ((%py-fs-quote? c)
            (self s
              (if (%py-fs-f-quote? s i)
                (%py-fs-fstring-end s (+ i 1) c)
                (%py-fs-string-end s (+ i 1) c))
              open))
          ((%py-fs-open? c) (self s (+ i 1) (pair (Str8 sub i 1 s) open)))
          ((%py-fs-shut? c)
            (let ((shut (Str8 sub i 1 s)))
              (if (null? open)
                ; Nothing open: a `}` is the end of the field, and any other
                ; closer got here with nothing to close.
                (if (= c 125)
                  i
                  (Err raise (lit syntax)
                    (Str8 append (Str8 append "f-string: unmatched '" shut) "'")
                    ()))
                (%seq (%py-pair-ok (first open) shut)
                      (self s (+ i 1) (rest open))))))
          (#t (self s (+ i 1) open)))))))

; Past the f-string whose opening quote q is at i - 1: `{{` is text, a `{`
; opens a field that runs to its own `}`.
(set! %py-fs-fstring-end
  (fn (self s i q)
    (if (>= i (Str8 length s))
      i
      (let ((c (%py-fs-code s i)))
        (match
          ((= c 92) (self s (+ i 2) q))
          ((= c q) (+ i 1))
          ((= c 123)
            (if (if (< (+ i 1) (Str8 length s)) (= (%py-fs-code s (+ i 1)) 123) #f)
              (self s (+ i 2) q)
              (self s (+ (%py-fs-expr-close s (+ i 1) ()) 1) q)))
          (#t (self s (+ i 1) q)))))))

; The first ! or : at nesting depth zero inside a field, or nil.
;
; SHARED WITH str.format, so it counts characters and nothing more.  A quote is
; an ordinary character in a format template -- the fill in `{0:'>5}`, part of
; the key in `{a[it's]}` -- so this must NOT read string literals the way the
; f-string expression scanner does.
; `:` opens a format spec; `!` opens a conversion, but only when `=` does not
; follow -- {a!=b} is a comparison, not a conversion of `a`.  One rule, read by
; both scanners below.
(def %py-fs-marker?
  (fn (_ s i c)
    (if (= c 58) #t
      (if (= c 33)
        (if (< (+ i 1) (Str8 length s)) (not (= (%py-fs-code s (+ i 1)) 61)) #t)
        #f))))

(def %py-fs-split
  (fn (self s i depth)
    (if (>= i (Str8 length s))
      ()
      (let ((c (%py-fs-code s i)))
        (match
          ((%py-fs-open? c) (self s (+ i 1) (+ depth 1)))
          ((%py-fs-shut? c) (self s (+ i 1) (- depth 1)))
          ((if (= depth 0) (%py-fs-marker? s i c) #f) i)
          (#t (self s (+ i 1) depth)))))))

; The same question for an F-STRING field, where what precedes the marker is an
; EXPRESSION and a quote opens a string: `f"{'a:b'}"` is one string with a
; colon in it, not a value with a format spec.  `f"{'a:b':>8}"` is both, and
; only a scanner that steps over the literal finds the second colon.
;
; str.format keeps %py-fs-split above for the reason it keeps its own closer
; scanner: a quote in a template is an ordinary character -- the fill in
; `{0:'>5}`, part of the key in `{a[it's]}`.
(def %py-fs-expr-split
  (fn (self s i depth)
    (if (>= i (Str8 length s))
      ()
      (let ((c (%py-fs-code s i)))
        (match
          ((%py-fs-quote? c) (self s (%py-fs-string-end s (+ i 1) c) depth))
          ((%py-fs-open? c) (self s (+ i 1) (+ depth 1)))
          ((%py-fs-shut? c) (self s (+ i 1) (- depth 1)))
          ((if (= depth 0) (%py-fs-marker? s i c) #f) i)
          (#t (self s (+ i 1) depth)))))))

; {x=} DEBUG FIELDS: an expression ending in `=` (not ==, !=, <=, >=) prints
; its own text, `=` and any whitespace included, before its value -- and that
; value is the repr unless a conversion or a spec says otherwise.  The index
; of that `=`, or nil.
(def %py-fs-debug-at
  (fn (_ s)
    (def last-non-ws
      (fn (self i)
        (if (< i 0) ()
          (let ((c (%py-fs-code s i)))
            (if (if (= c 32) #t (if (= c 9) #t (= c 10))) (self (- i 1)) i)))))
    (let ((i (last-non-ws (- (Str8 length s) 1))))
      (match
        ((null? i) ())
        ((not (= (%py-fs-code s i) 61)) ())
        ((= i 0) ())
        (#t
          (let ((p (%py-fs-code s (- i 1))))
            (if (match
                  ((= p 61) #t)
                  ((= p 33) #t)
                  ((= p 60) #t)
                  (#t (= p 62))) () i)))))))

; A field holds an expression LIST: {x, y} is a tuple.
; A FIELD IS A THIRD DOOR.  An f-string's field is lexed on its own and goes
; straight to %py-exprlist, so it reaches neither python-parse nor
; python-parse-expr -- and `f"{(1}"` used to come out as "1".  The field's text
; stops at the `}`, so an unclosed bracket inside one runs out at the end of
; the FIELD: this says "'(' was never closed" where CPython, which keeps
; reading, calls the `}` a mismatched closer.  Both are SyntaxError.
(def %py-fs-expr-of
  (fn (_ toks)
    (%py-groups-ok toks)
    (let ((r (%py-exprlist toks)))
      (if (null? (rest r))
        (first r)
        (Err raise (lit syntax) "f-string: unexpected token after an expression" ())))))

(def %py-fstring-field
  (fn (_ field)
    (def n (Str8 length field))
    (def at (%py-fs-expr-split field 0 0))
    (def expr-s0 (if (null? at) field (Str8 sub 0 at field)))
    (def dbg (%py-fs-debug-at expr-s0))
    (def expr-s (if (null? dbg) expr-s0 (Str8 sub 0 dbg expr-s0)))
    (def tail (if (null? at) "" (Str8 sub at (- n at) field)))
    ; !conv comes first if present, then :spec
    (def conv0
      (if (if (> (Str8 length tail) 1) (= (%py-fs-code tail 0) 33) #f)
        (Str8 sub 1 1 tail)
        ""))
    (def after-conv
      (if (Str8 =? conv0 "") tail (Str8 sub 2 (- (Str8 length tail) 2) tail)))
    (def spec
      (if (if (> (Str8 length after-conv) 0) (= (%py-fs-code after-conv 0) 58) #f)
        (Str8 sub 1 (- (Str8 length after-conv) 1) after-conv)
        ""))
    (def conv
      (if (if (Str8 =? conv0 "") (if (null? dbg) #f (Str8 =? spec "")) #f) "r" conv0))
    (if (= (Str8 length (Str8 trim expr-s)) 0)
      (Err raise (lit syntax) "f-string: empty expression not allowed" ())
      (let ((form (list (lit %py-fmtfield)
                    (%py-fs-expr-of (python-tokenize expr-s))
                    conv
                    (if (null? (Str8 index-of "{" spec)) spec (%py-fstring-form spec)))))
        (if (null? dbg)
          form
          (list (lit %py-fjoin) (list (lit list) expr-s0 form)))))))

; The PARTS of an f-string body: a run of literal text as itself, a field as
; the form that renders it.  The accumulator is `text` and NOT `lit`, which is
; the name of the form two lines below it -- as `lit` it shadowed that form, so
; this function's own refusal read `(<the text so far> syntax ...)` and a single
; '}' died as "object: no such method syntax".
(def %py-fstring-parts
  (fn (_ s)
    (def n (Str8 length s))
    (def go
      (fn (self i text acc)
        (def flush (fn (_) (if (Str8 =? text "") acc (pair text acc))))
        (if (>= i n)
          (python-reverse (flush))
          (let ((c (%py-fs-code s i)))
            (if (= c 123)
              (if (if (< (+ i 1) n) (= (%py-fs-code s (+ i 1)) 123) #f)
                (self (+ i 2) (Str8 append text "{") acc)
                (let ((close (%py-fs-expr-close s (+ i 1) ())))
                  (self (+ close 1) ""
                    (pair (%py-fstring-field (Str8 sub (+ i 1) (- close (+ i 1)) s))
                      (flush)))))
              (if (= c 125)
                (if (if (< (+ i 1) n) (= (%py-fs-code s (+ i 1)) 125) #f)
                  (self (+ i 2) (Str8 append text "}") acc)
                  (Err raise (lit syntax) "f-string: single '}' is not allowed" ()))
                (self (+ i 1) (Str8 append text (Str8 sub i 1 s)) acc)))))))
    (go 0 "" ())))

(def %py-fstring-form
  (fn (_ s) (list (lit %py-fjoin) (pair (lit list) (%py-fstring-parts s)))))

(python-sweep!)
; A Python name becomes an x symbol, EXCEPT the builtins that have a runtime
; function -- `print` is the only one so far.  A name table rather than a
; rewrite in the parser, so the list is one place.
(def python-builtins
  (list (list "print" (lit %py-print))
        (list "True"  #t)
        (list "False" #f)
        (list "None"  ())
        ; True, since no program here is run with -O
        (list "__debug__" #t)
        (list "len"   (lit %py-len))
        (list "range" (lit %py-cls-range))
        (list "slice" (lit %py-cls-slice))
        ; str and list are now the CLASS OBJECTS -- calling one still converts,
        ; through the %ctor entry, and `type(x) == str` is an identity compare.
        (list "str"     (lit %py-cls-str))
        (list "repr"    (lit %py-repr-builtin))
        (list "list"    (lit %py-cls-list))
        (list "hasattr" (lit %py-hasattr))
        (list "object"  (lit python-cls-object))
        ; the three that make a decorated def mean something
        (list "bytes"        (lit %py-cls-bytes))
        (list "staticmethod" (lit %py-cls-staticmethod))
        (list "classmethod"  (lit %py-cls-classmethod))
        (list "property"     (lit %py-cls-property))
        (list "type"    (lit %py-cls-type))
        (list "int"     (lit %py-cls-int))
        (list "float"   (lit %py-cls-float))
        (list "bool"    (lit %py-cls-bool))
        (list "dict"    (lit python-cls-dict))
        (list "tuple"   (lit python-cls-tuple))
        (list "isinstance" (lit %py-isinstance))
        (list "pow"       (lit %py-pow3))
        (list "abs"       (lit %py-abs))
        (list "round"     (lit %py-round))
        (list "min"       (lit %py-min))
        (list "max"       (lit %py-max))
        (list "bytearray" (lit %py-cls-bytearray))
        (list "memoryview" (lit python-cls-memoryview))
        (list "complex"   (lit %py-cls-complex))
        (list "hash"      (lit %py-hash))
        (list "NotImplemented" (lit %py-NotImplemented))
        (list "Ellipsis"       (lit %py-Ellipsis))
        (list "eval"           (lit %py-eval))
        (list "exec"           (lit %py-exec))
        (list "compile"        (lit %py-compile))
        (list "dir"            (lit %py-dir))
        (list "globals"        (lit %py-globals))
        (list "locals"         (lit %py-locals))
        (list "vars"           (lit %py-vars))
        (list "chr"       (lit %py-chr))
        (list "ord"       (lit %py-ord))
        (list "StopIteration"  (lit %py-exc-StopIteration))
        (list "StopAsyncIteration" (lit %py-exc-StopAsyncIteration))
        (list "GeneratorExit"  (lit %py-exc-GeneratorExit))
        (list "next"           (lit %py-next))
        (list "aiter"          (lit %py-builtin-aiter))
        (list "anext"          (lit %py-builtin-anext))
        (list "sum"            (lit %py-builtin-sum))
        (list "map"            (lit %py-cls-map))
        (list "zip"            (lit %py-cls-zip))
        (list "all"            (lit %py-all))
        (list "any"            (lit %py-any))
        (list "sorted"         (lit %py-sorted))
        (list "iter"           (lit %py-iter))
        (list "set"            (lit %py-cls-set))
        (list "frozenset"      (lit %py-cls-frozenset))
        (list "bin"            (lit %py-bin))
        (list "hex"            (lit %py-hex))
        (list "oct"            (lit %py-oct))
        (list "divmod"         (lit %py-divmod))
        (list "callable"       (lit %py-callable))
        (list "__import__"     (lit %py-import-call))
        (list "__build_class__" (lit %py-build-class))
        (list "id"             (lit %py-id))
        (list "getattr"        (lit %py-getattr3))
        (list "setattr"        (lit %py-setattr3))
        (list "delattr"        (lit %py-delattr))
        (list "issubclass"     (lit %py-issubclass))
        (list "enumerate"      (lit %py-cls-enumerate))
        (list "filter"         (lit %py-cls-filter))
        (list "reversed"       (lit %py-cls-reversed))
        (list "SystemExit"     (lit python-exc-SystemExit))
        ; The builtin exceptions are ordinary names bound to ordinary class
        ; values, so `except ValueError` and `except MyError` take one path.
        (list "BaseException"     (lit %py-exc-BaseException))
        (list "Exception"         (lit %py-exc-Exception))
        (list "ImportError"       (lit %py-exc-ImportError))
        (list "ModuleNotFoundError" (lit %py-exc-ModuleNotFoundError))
        (list "OSError"           (lit python-exc-OSError))
        (list "FileNotFoundError" (lit python-exc-FileNotFoundError))
        (list "PermissionError"   (lit python-exc-PermissionError))
        (list "FileExistsError"   (lit python-exc-FileExistsError))
        (list "IsADirectoryError" (lit python-exc-IsADirectoryError))
        (list "NotADirectoryError" (lit python-exc-NotADirectoryError))
        (list "open"              (lit python-open))
        (list "IOError"           (lit python-exc-OSError))
        (list "EOFError"          (lit %py-exc-EOFError))
        (list "KeyboardInterrupt" (lit %py-exc-KeyboardInterrupt))
        (list "IndentationError"  (lit %py-exc-IndentationError))
        (list "UnicodeError"      (lit %py-exc-UnicodeError))
        (list "UnicodeDecodeError" (lit %py-exc-UnicodeDecodeError))
        (list "UnicodeEncodeError" (lit %py-exc-UnicodeEncodeError))
        (list "MemoryError"       (lit %py-exc-MemoryError))
        (list "OverflowError"     (lit %py-exc-OverflowError))
        (list "NotImplementedError" (lit %py-exc-NotImplementedError))
        (list "StopAsyncIteration"  (lit %py-exc-StopAsyncIteration))
        (list "ArithmeticError"   (lit %py-exc-ArithmeticError))
        (list "LookupError"       (lit %py-exc-LookupError))
        (list "ZeroDivisionError" (lit %py-exc-ZeroDivisionError))
        (list "IndexError"        (lit %py-exc-IndexError))
        (list "KeyError"          (lit %py-exc-KeyError))
        (list "AttributeError"    (lit %py-exc-AttributeError))
        (list "NameError"         (lit %py-exc-NameError))
        (list "UnboundLocalError" (lit %py-exc-UnboundLocalError))
        (list "TypeError"         (lit %py-exc-TypeError))
        (list "ValueError"        (lit python-exc-ValueError))
        (list "AssertionError"    (lit %py-exc-AssertionError))
        (list "RuntimeError"      (lit %py-exc-RuntimeError))
        (list "SyntaxError"       (lit %py-exc-SyntaxError))
        (list "ascii"             (lit %py-ascii-builtin))
        (list "format"            (lit %py-format-builtin))))

; PYTHON'S NAMESPACE IS NOT x's, AND KEEPING THEM APART IS NOT TIDINESS.
;
; A Python name used to become the x symbol of the same spelling, so any name
; this bundle does not define resolved to whatever x happens to have bound.
; `int` is bound in x. `print(int(False))` therefore did not raise NameError --
; it CALLED x's int with arguments it never expected, and the interpreter died.
; In a spec batch that kills every case after it too: all 34 of basics/int
; reported "no result" because the first one crashed.
;
; So every Python identifier is prefixed. A Python identifier is [A-Za-z0-9_],
; so a `-` in the symbol cannot collide with one -- and an undefined name now
; fails as `Unbound SYMBOL 'py-int`, which is a diagnosable error in ONE case
; rather than a crash that takes the file.
;
; Builtins are the exception, and they are an explicit list rather than a
; fallthrough: a name is a builtin because it appears here, never because x
; happened to have it.
; ZERO-ARGUMENT `super()` IS LEXICAL.  It means the class whose body the call is
; written in, and the object bound to the enclosing method's FIRST parameter --
; neither of which any run-time value can tell you, which is why CPython gives
; methods a `__class__` cell instead of deriving it from self.  So the parser
; carries both, and both are saved and restored rather than assigned, so a class
; nested in a method or a def nested in a method does not leak its neighbour's.
(def %py-current-class (pair () ()))
(def %py-current-self (pair () ()))
; WHAT A CLASS WRITTEN HERE IS QUALIFIED BY, as text: nothing at a module's
; top, `Outer.` in the body of class Outer, `f.<locals>.` in the body of def
; f.  It is the path of class and def statements around the one being
; compiled, which only the parser sees, so the class statement binds
; __qualname__ from it (%py-class-of).  Saved and restored like the two above.
(def %py-qual-prefix (pair "" ()))

; `async def` makes a COROUTINE, which here is a generator whose body need
; not yield; the flag says so to the def about to be parsed, and the def
; clears it before parsing its own body so a plain def nested inside an
; async one is still a plain def.  %py-in-async is what `async for` and
; `async with` require, and what makes either a SyntaxError outside one; in an
; async GENERATOR, an `async def` with a yield, it is `agen`, and `return`
; takes no value there.
(def %py-async-def (pair () ()))
(def %py-in-async (pair () ()))
; run THUNK with %py-in-async as ON
(def %py-async-as
  (fn (_ on thunk)
    (let ((outer (first %py-in-async)))
      (%set-first! %py-in-async on)
      (let ((r (guard (e (%seq (%set-first! %py-in-async outer) (error e))) (thunk))))
        (%seq (%set-first! %py-in-async outer) r)))))
; Set by an await, and by an `async for` in a comprehension: a generator
; expression holding one is an async generator (%py-genexp).
(def %py-awaits (pair () ()))

; `async def` is a def that makes a coroutine.  Every place that reads a def
; -- a statement, a decorated one, a method, a decorated method -- reads this
; one too, so the `async` is taken off here and the flag left for %py-def.
(def %py-async-strip
  (fn (_ toks)
    (if (if (%py-kw? (if (null? toks) () (first toks)) "async")
          (%py-kw? (if (null? (rest toks)) () (first (rest toks))) "def")
          #f)
      (%seq (%set-first! %py-async-def #t) (rest toks))
      toks)))

; THE NAMES A `del` MENTIONS, collected before the body is walked.  A name
; cannot be unbound here -- the engine defines a global and never removes one
; -- so a deleted name is REBOUND to %py-deleted and every read of that name
; is compiled to a check.  Only the names a del names pay for it, and a
; program that says `del` at all cannot parse at all today, so nothing that
; works now can be changed by this.
(def %py-del-names (pair () ()))

(def %py-del-member?
  (fn (self s names)
    (match
      ((eq? names ()) #f)
      ((str=? s (first names)) #t)
      (#t (self s (rest names))))))

; Every name a `del` line unbinds, for the read check above: the names of its
; target list (%py-target-names).  A body is a nested token, so the walk
; descends into every block -- including a def's, whose `del` is exactly the
; one whose reads have to carry the check.
(def %py-del-targets
  (fn (self toks acc)
    (match ((eq? toks ())
      (python-reverse acc))
      (#t (let ((t (first toks)))
        (match
          ((%py-block? t)
            (self (rest toks) (%py-append (python-reverse (self (%py-block-toks t) ())) acc)))
          ((%py-kw? t "del")
            ((fn (_ sp)
                (self (rest sp) (%py-target-names (first sp) acc)))
              (%py-line-of (rest toks) ())))
          ; `except X as NAME`: the handler unbinds NAME when it ends
          ((%py-kw? t "except")
            (self (rest toks) (%py-except-as-name (rest toks) acc)))
          (#t (self (rest toks) acc))))))))

(python-sweep!)
; the name an except clause binds with `as`, onto acc, from the tokens after
; the keyword to the end of its line
(def %py-except-as-name
  (fn (self ts acc)
    (match
      ((null? ts) acc)
      ((eq? (%py-label (first ts)) (lit tok-newline)) acc)
      ((%py-block? (first ts)) acc)
      ((%py-kw? (first ts) "as")
        (if (if (null? (rest ts)) #f (eq? (%py-label (first (rest ts))) (lit tok-name)))
          (pair (%py-val (first (rest ts))) acc)
          acc))
      (#t (self (rest ts) acc)))))

; THE NAMES A PROGRAM MENTIONS AND NEVER BINDS, collected before the body is
; walked.  Each is bound at the start to %py-deleted, as a deleted name is, so a
; read of one is the same check.
(def %py-undef-names (pair () ()))

; The names the def, lambda or comprehension being compiled binds for itself,
; as symbols.  A read of one of these finds that binding and never the module's
; %py-deleted, so it stays a bare symbol.
(def %py-scope-syms (pair () ()))

; The def being compiled, for the reads that may find one of its names
; unbound, as symbols: the names it owns -- its parameters and the names its
; body binds -- and the names the defs around it own (%py-free-names).  A
; lambda owns its parameters.  A class body owns none: what it reads of the def
; around it is free to it, as to a def nested there.  Both nil outside a def.
(def %py-own-names (pair () ()))
(def %py-free-names (pair () ()))
; Those of them bound for certain where the compile has reached: the
; parameters; a for loop's names, in its body; what a statement binds, for the
; statements after it in its block; and in a nested def or lambda, what was
; bound where it is written, as only `del` unbinds a name.
(def %py-bound-now (pair () ()))
; THE NAMES THE MODULE ASSIGNS, as symbols.  Each starts unbound, as
; %py-deleted, as CPython's does: `"x" in globals()` is False and a read is a
; NameError until the first assignment runs.  A read of one is a check where
; it is not bound for certain (%py-bound-now) and the bare symbol where it is.
(def %py-module-names (pair () ()))

; How many def bodies the compile is inside: `return` is a statement only
; inside one.  The count comes back down however the compile ends.
(def %py-fn-depth (pair 0 ()))
; A def or lambda body is a scope of its own: the comprehensions around it do
; not constrain its `:=` (%py-comp-iter-syms), and the class body around it
; does not lend it its names (%py-class-level); both come back after.
(def %py-in-fn
  (fn (_ thunk)
    (def up! (fn (_ k) (%set-first! %py-fn-depth (+ (first %py-fn-depth) k))))
    (def comps (first %py-comp-iter-syms))
    (def names (first %py-class-level))
    (def back!
      (fn (_)
        (%seq (%seq (up! (- 0 1)) (%set-first! %py-comp-iter-syms comps))
          (%set-first! %py-class-level names))))
    (%seq (%seq (up! 1) (%set-first! %py-comp-iter-syms ()))
      (%seq (%set-first! %py-class-level ())
        (let ((r (guard (e (%seq (back!) (error e))) (thunk))))
          (%seq (back!) r))))))

; Compile with syms added to the local names, and take them off again however
; the compile ends.
(def %py-scoped
  (fn (_ syms thunk)
    (let ((outer (first %py-scope-syms)))
      (%seq (%set-first! %py-scope-syms (%py-append syms outer))
        (let ((r (guard (e (%seq (%set-first! %py-scope-syms outer) (error e))) (thunk))))
          (%seq (%set-first! %py-scope-syms outer) r))))))

; Compile with the def's names set to own, free and bound, and set back however
; the compile ends.
(def %py-names-as
  (fn (_ own free bound thunk)
    (def o (first %py-own-names))
    (def f (first %py-free-names))
    (def b (first %py-bound-now))
    (def back!
      (fn (_)
        (%seq (%seq (%set-first! %py-own-names o) (%set-first! %py-free-names f))
          (%set-first! %py-bound-now b))))
    (%seq (%seq (%set-first! %py-own-names own) (%set-first! %py-free-names free))
      (%seq (%set-first! %py-bound-now bound)
        (let ((r (guard (e (%seq (back!) (error e))) (thunk))))
          (%seq (back!) r))))))

; A def or lambda body: params are bound from its start, and its body binds
; locals; globals are the names it declares global.  What the defs around it
; own is free to it, and what was bound where it is written stays bound, less
; the names it binds or declares global itself.
(def %py-fn-names
  (fn (_ params locals globals thunk)
    (def own (%py-append params locals))
    (def mine (%py-append own globals))
    (%py-names-as own
      (%py-minus (%py-append (first %py-own-names) (first %py-free-names)) mine)
      (%py-append params (%py-minus (first %py-bound-now) mine))
      thunk)))

; Compile with syms bound for certain too, and set back after: what a block
; binds is bound for certain only inside it.
(def %py-bound-in
  (fn (_ syms thunk)
    (%py-names-as (first %py-own-names) (first %py-free-names) (%py-bound-plus syms)
      thunk)))
; syms bound for certain from here to the end of the block
(def %py-bound!
  (fn (_ syms) (%set-first! %py-bound-now (%py-bound-plus syms))))
; the names bound for certain with syms added; only a def's names and the
; module's are read through the check, so only they are kept, once each
(def %py-bound-plus
  (fn (self syms)
    (match
      ((null? syms) (first %py-bound-now))
      ((%py-seen? (first syms) (first %py-bound-now)) (self (rest syms)))
      ((match
         ((%py-seen? (first syms) (first %py-own-names)) #t)
         ((%py-seen? (first syms) (first %py-free-names)) #t)
         (#t (%py-seen? (first syms) (first %py-module-names))))
        (pair (first syms) (self (rest syms))))
      (#t (self (rest syms))))))

; The names a parameter list binds, as symbols: the positional ones, *rest,
; **kw and the keyword-only ones.
(def %py-param-syms
  (fn (_ sig)
    (let ((rest-name (List ref 2 sig)) (kw-name (List ref 3 sig)))
      (%py-append (%py-strs->syms (first sig))
        (%py-append (if (null? rest-name) () (list (%py-name->sym rest-name)))
          (%py-append (if (null? kw-name) () (list (%py-name->sym kw-name)))
            (%py-strs->syms (%py-kwo-names (List ref 4 sig) ()))))))))

; The names a comprehension's for clauses bind, as symbols.
(def %py-comp-targets
  (fn (self toks acc)
    (match
      ((null? toks) acc)
      ((%py-kw? (first toks) "for")
        (let ((n (%py-for-names (rest toks) ())))
          (self (rest n) (%py-append (%py-syms-of (first n) ()) acc))))
      (#t (self (rest toks) acc)))))

; Compile part of a comprehension with the names its for clauses bind in scope,
; and bound for certain there.  They are its iteration names too, which a `:=`
; inside it, or inside a comprehension nested in it, may not rebind
; (%py-walrus).
(def %py-comp-iter-syms (pair () ()))
(def %py-comp-scoped
  (fn (_ elems thunk)
    (def syms (%py-comp-targets elems ()))
    (def outer (first %py-comp-iter-syms))
    (%set-first! %py-comp-iter-syms (%py-append syms outer))
    (def r
      (guard (e (%seq (%set-first! %py-comp-iter-syms outer) (error e)))
        (%py-scoped syms (fn (_) (%py-bound-in syms thunk)))))
    (%seq (%set-first! %py-comp-iter-syms outer) r)))

; A read of a def's name where it may be unbound (%py-own-names), of a
; deleted-name candidate, of a name the program never binds and no enclosing
; scope binds either, or of a module's name where it may be unbound
; (%py-module-names), goes through a check; every other name is the bare
; symbol it always was.
; The names the class body being compiled binds at its own level, as text
; (%py-class-level-names), or nil: outside a class body, and inside a def or
; lambda written in one (%py-in-fn), whose body does not see them.  A read of
; one in the body's own expressions tries the class being built first, then
; the scope around the class, as CPython's class namespace does.
(def %py-class-level (pair () ()))
; A name the class binds is not read from a def around the class: before
; the body binds it, a read of it is the module's name, as CPython's
; LOAD_NAME is (%py-global-read).
(def %py-name-read
  (fn (_ s)
    (%py-co-name! s)
    (match
      ((%py-str-seen? s (first %py-class-level)) (list (lit %py-cread) (lit %py-crows) s
        (list (lit fn) (list (lit _))
          (match
            ((eq? (first %py-fn-depth) 0) (%py-name-read-outer s))
            (#t (list (lit %py-global-read) s (list (lit lit) (%py-name->sym s))
              (list (lit %py-here))))))))
      (#t (%py-name-read-outer s)))))
(def %py-name-read-outer
  (fn (_ s)
    ((fn (_ sym)
        (match
        ((%py-seen? sym (first %py-own-names)) (%py-def-read s sym (lit %py-local-live)))
        ((%py-seen? sym (first %py-free-names)) (%py-def-read s sym (lit %py-free-live)))
        ((match
           ((%py-del-member? s (first %py-del-names)) #t)
           ((%py-del-member? s (first %py-undef-names)) (not (%py-seen? sym (first %py-scope-syms))))
           (#t #f))
          (list (lit %py-name-live) s sym))
        ((match
           ((not (%py-seen? sym (first %py-module-names))) #f)
           ((%py-seen? sym (first %py-scope-syms)) #f)
           (#t (not (%py-seen? sym (first %py-bound-now)))))
          (list (lit %py-name-live) s sym))
        (#t sym)))
      (%py-name->sym s))))

; A def's name is read bare where it is bound for certain, and through check
; -- %py-local-live or %py-free-live -- everywhere else; a `del` of it
; anywhere leaves it bound for certain nowhere.
(def %py-def-read
  (fn (_ s sym check)
    (if (if (%py-del-member? s (first %py-del-names)) #f
          (%py-seen? sym (first %py-bound-now)))
      sym
      (list check s sym))))

; Is form a name read through a check (%py-name-read-outer)?
(def %py-checked-read?
  (fn (_ form)
    (match
      ((eq? (first form) (lit %py-name-live)) #t)
      ((eq? (first form) (lit %py-local-live)) #t)
      (#t (eq? (first form) (lit %py-free-live))))))
; the name a read form stands for, bare or through a check, as a list of its
; symbol; nil for any other form
(def %py-read-syms
  (fn (_ form)
    (match
      ((symbol? form) (list form))
      ((if (pair? form) (%py-checked-read? form) #f) (list (List ref 2 form)))
      (#t ()))))

; THE BUILTINS ARE FOUND BY THEIR FIRST BYTE.  Every name the parser turns
; into a symbol is first asked whether it is a builtin, and the table has
; over a hundred rows: walked whole for each name, that was 3.4M evaluations
; for the 3,880 names of a 923-line module, the largest single cost of its
; parse.  The index is the same rows under the byte each name starts with,
; in the table's order, so the first of two rows for a name still wins.
(def %py-bi-add
  (fn (self idx c row)
    (match
      ((eq? idx ()) (list (list c row)))
      ((int= (first (first idx)) c)
        (pair (pair c (%py-append (rest (first idx)) (list row))) (rest idx)))
      (#t (pair (first idx) (self (rest idx) c row))))))
(def %py-bi-build
  (fn (self rows idx)
    (match
      ((eq? rows ()) idx)
      (#t (self (rest rows)
            (%py-bi-add idx (char->int (str-byte-ref (first (first rows)) 0)) (first rows)))))))
(def %py-builtins-index (%py-bi-build python-builtins ()))
(def %py-bi-bucket
  (fn (self idx c)
    (match
      ((eq? idx ()) ())
      ((int= (first (first idx)) c) (rest (first idx)))
      (#t (self (rest idx) c)))))
(def %py-bi-scan
  (fn (self rows s)
    (match
      ((eq? rows ()) ())
      ((str=? s (first (first rows))) (first rows))
      (#t (self (rest rows) s)))))
; the builtins row for the name S, or ()
(def %py-builtin-row
  (fn (_ s)
    (match
      ((int= (str-byte-len s) 0) ())
      (#t (%py-bi-scan (%py-bi-bucket %py-builtins-index (char->int (str-byte-ref s 0))) s)))))

(def %py-name->sym
  (fn (_ s)
    ((fn (_ row)
       (match
         ((eq? row ()) (str->sym (str-append "py-" s)))
         (#t (first (rest row)))))
     (%py-builtin-row s))))

; The way back, for a module's names (python/runtime-flow.x): a py- symbol is
; the name after the prefix, and a builtin's own symbol the builtin's name.  A
; symbol that is neither is not a Python name, and answers ().
(def %py-sym->name
  (fn (_ sym)
    (def s (symbol->str sym))
    (def %look
      (fn (self rows)
        (match
          ((null? rows) ())
          ((eq? (first (rest (first rows))) sym) (first (first rows)))
          (#t (self (rest rows))))))
    (if (Str8 starts? "py-" s)
      (Str8 sub 3 (- (Str8 length s) 3) s)
      (%look python-builtins))))

(python-sweep!)
; BOTH parser doors check the brackets, because `eval` comes in through this
; one and never touches python-parse below.
(def python-parse-expr
  (fn (_ toks)
    (%py-groups-ok toks)
    (def r (%py-plain-test toks))
    ; an eval's `:=` names have no hoist behind them, so they are declared
    ; here, as a program's own are (%py-decls: only a name not yet bound)
    (def names (%py-walrus-names toks ()))
    (if (null? names)
      r
      (pair (pair (lit do) (%py-append (%py-decls (%py-strs->syms names) ()) (list (first r))))
        (rest r)))))

(python-sweep!)
; --- Statements --------------------------------------------------------------
;
; A Python statement is not an expression, and the structure it compiles to says so:
;
;   x = e            (def x e)
;   if c: B          (if c B ())
;   if c: B else: C  (if c B C)
;   while c: B       ((fn (self) (if c (%seq B (self)) ())))
;   def f(a): B      (def f (fn (_ a) B))
;
; WHILE IS RECURSION, because x has no loop construct -- `if`, `let`, `when`,
; `unless`, `cond` and `case` are the whole of the control vocabulary.  The
; self-call sits in TAIL position, so x's TCO makes it a loop rather than a
; stack that grows with the iteration count.  Written any other way it would
; blow the stack on the first program that counts to a thousand, and x has no
; depth limit on non-tail calls to catch it (x-lang#56).

; A body is a chain of %seq, because %seq takes two.  One statement is itself.
; NOT %py-seq-of: that name is the runtime's, for the elements of a sequence,
; and a second def of it here won the global and left the runtime's unreachable.
(def %py-body-seq
  (fn (self forms)
    (if (null? forms)
      ()
      (if (null? (rest forms))
        (first forms)
        (list (lit %seq) (first forms) (self (rest forms)))))))

(def %py-skip-nl
  (fn (self toks)
    (match
      ((eq? toks ()) toks)
      ((eq? (%py-label (first toks)) (lit tok-newline)) (self (rest toks)))
      (#t toks))))

(def %py-stmts ())
(def %py-stmt ())

; `: BLOCK` -- the suite after a compound header.  The block arrives from the
; reader ALREADY NESTED, as (tok-block (tok ...)), so there is no INDENT to
; check for and no DEDENT to scan to: the block's contents are a complete token
; list that ends where the block ended.
; The contents of the block that follows a header, for the scans that need to
; look inside one.
; The body tokens of a compound header: the nested block, or -- when the
; body is written on the header line, as `def g(): yield 1` -- the rest of
; that line.  Walking past a one-line body to the next block in the program
; read a NEIGHBOUR's body as this def's, which is what hid a yield from the
; generator test: the def compiled as a plain function and calling it ran a
; yield with no generator to talk to.
(def %py-block-contents
  (fn (self toks)
    (match
      ((null? toks) ())
      ((%py-block? (first toks)) (first (rest (first toks))))
      ((%py-op-is? (first toks) ":")
        (let ((nx (if (null? (rest toks)) () (first (rest toks)))))
          (if (if (null? nx) #f
                (if (eq? (%py-label nx) (lit tok-newline)) #f (not (%py-block? nx))))
            (first (%py-line-of (rest toks) ()))
            (self (rest toks)))))
      (#t (self (rest toks))))))

(def %py-block? (fn (_ t) (match ((pair? t) (eq? (first t) (lit tok-block))) (#t #f))))
(def %py-block-toks (fn (_ t) (first (rest t))))

(def %py-block
  (fn (_ toks)
    (if (not (%py-op-is? (if (null? toks) () (first toks)) ":"))
      (Err raise (lit syntax) "expected : after a compound statement header" ())
      ; A SIMPLE STATEMENT ON THE HEADER LINE -- `for x in y: print(x)` --
      ; is the block: its tokens up to the newline, parsed as statements.
      (if (if (null? (rest toks)) #f
            (if (eq? (%py-label (first (rest toks))) (lit tok-newline)) #f
              (not (%py-block? (first (rest toks))))))
        (let ((sp (%py-line-of (rest toks) ())))
          (pair
            (%py-body-seq (%py-block-stmts (%py-semi->nl (first sp))))
            (rest sp)))
      (let ((t (%py-skip-nl (rest toks))))
        (if (not (%py-block? (if (null? t) () (first t))))
          (Err raise (lit indent) "expected an indented block" ())
          (let ((blk (first t)))
            (%py-block-line! (%py-nth-or blk 2 ()))
            (let ((body (%py-body-seq (%py-block-stmts (%py-semi->nl (%py-block-toks blk))))))
              (%py-block-line! (%py-nth-or blk 3 ()))
              (pair body (rest t))))))))))
; a block's line, or the line after it, when the block records one
(def %py-block-line!
  (fn (_ l) (if (number? l) (%set-first! %py-cur-line l) ())))

; A block's statements, compiled; what they bind is bound for certain only
; inside it (%py-bound-in).  What was bound for certain at its end is left in
; %py-block-bound for an if to join with its other branches, or %py-leaves
; when the block ends in a return, raise, break or continue and so never
; reaches what follows it.
(def %py-block-bound (pair () ()))
(def %py-leaves (list (lit %py-leaves)))
(def %py-block-stmts
  (fn (_ toks)
    (first
      (%py-bound-in ()
        (fn (_)
          (let ((r (%py-stmts toks ())))
            (%set-first! %py-block-bound
              (if (%py-leaves? (first r)) %py-leaves (first %py-bound-now)))
            r))))))
(def %py-leaves?
  (fn (self forms)
    (match
      ((null? forms) #f)
      ((not (null? (rest forms))) (self (rest forms)))
      ((not (pair? (first forms))) #f)
      (#t
        (let ((h (first (first forms))))
          (match
            ((eq? h (lit %py-return)) #t)
            ((eq? h (lit %py-break)) #t)
            ((eq? h (lit %py-continue)) #t)
            ((eq? h (lit %py-raise-any)) #t)
            ((eq? h (lit %py-raise-from)) #t)
            (#t (eq? h (lit %py-reraise)))))))))

; What is bound for certain where two branches meet: what both bound, or what
; one bound when the other leaves.
(def %py-bound-join
  (fn (_ a b)
    (match
      ((same? a %py-leaves) b)
      ((same? b %py-leaves) a)
      (#t (%py-keep a b)))))
; the members of a that are in b
(def %py-keep
  (fn (self a b)
    (match
      ((eq? a ()) ())
      ((%py-seen? (first a) b) (pair (first a) (self (rest a) b)))
      (#t (self (rest a) b)))))

; (line-tokens . rest-from-the-newline)
(def %py-line-of
  (fn (self toks acc)
    (if (if (null? toks) #t
          (if (eq? (%py-label (first toks)) (lit tok-newline)) (not (%py-semi-nl? (first toks))) #f))
      (pair (python-reverse acc) toks)
      (self (rest toks) (pair (first toks) acc)))))

; Statements until the token list runs out.  A block IS its token list now, so
; running out is the only end there is.
; `a = 1; b = 2`: a top-level ; is a statement boundary, so it becomes the
; newline token the statement parser already stops at.  Shallow on
; purpose: a block's contents are their own list and get their own pass.
(def %py-semi-nl?
  (fn (_ t) (if (null? (rest t)) #f (eq? (first (rest t)) (lit semi)))))
(def %py-semi->nl
  (fn (self toks)
    (match ((eq? toks ()) ())
      ; MARKED: (tok-newline semi), so a header line's one-line body --
      ; `for x in y: a; b` -- still runs to the real newline
      (#t (pair (match
              ((%py-op-is? (first toks) ";") (list (lit tok-newline) (lit semi)))
              (#t (first toks)))
        (self (rest toks)))))))

(python-sweep!)
; --- variable annotations ------------------------------------------------------
; `x: int = 1` is the assignment `x = 1`, and `x: int` alone binds nothing --
; but in a function it makes x the function's own, unbound until assigned, so
; a read is the UnboundLocalError CPython's is.  In a class body an annotated
; NAME is also kept: the statement is preceded by (tok-kw "%annotate") NAME
; ANN..., which the class body compiles to a row of its __annotations__
; (python/runtime-flow.x, %py-ann-put!), so the class has the dict, in the
; order its body wrote them.  The annotation is evaluated there and then,
; where CPython 3.14 defers it until it is read.
; Elsewhere the annotation is not kept.  The rewrite is on the tokens, ahead of
; every scan that reads them, so each sees the plain assignment.  A bare
; annotation in a function becomes (tok-kw "%local") NAME, a statement no
; source can spell, which binds NAME as an assignment target does and
; compiles to nothing (%py-stmt); anywhere else it becomes `pass`.  A bare
; annotation of an attribute or a subscript does not evaluate the target,
; where CPython's evaluates the object.
; %py-ann-cls: whether the statements being rewritten are a class body's
; own; a def in one starts a scope that is not.
(def %py-ann-cls (pair #f ()))
; TOKS, a class body, rewritten with its annotations kept
(def %py-ann-class-body
  (fn (_ toks)
    (let ((cls0 (first %py-ann-cls)))
      (%set-first! %py-ann-cls #t)
      (let ((body (%py-annotations toks #f)))
        (%set-first! %py-ann-cls cls0)
        body))))
; TOKS, a function body, rewritten: no annotation in it is a class's
(def %py-ann-fn-body
  (fn (_ toks)
    (let ((cls0 (first %py-ann-cls)))
      (%set-first! %py-ann-cls #f)
      (let ((body (%py-annotations toks #t)))
        (%set-first! %py-ann-cls cls0)
        body))))
; `%annotate NAME ANN...`, ended by the newline a `;` becomes: a statement
; no source can spell, which a class body compiles to the row it keeps
; (%py-class-methods-of)
(def %py-ann-keep
  (fn (_ name ann)
    (pair (list (lit tok-kw) "%annotate")
      (pair (list (lit tok-name) name)
        (%py-append ann (list (list (lit tok-newline) (lit semi))))))))
(def %py-annotations
  (fn (self toks in-fn)
    (if (null? toks)
      ()
      (let ((st (%py-ann-stmt toks ())))
        (%py-append (%py-ann-rewrite (python-reverse (first st)) in-fn)
          (self (rest st) in-fn))))))
; (STATEMENT-REVERSED . REST): the tokens up to and with a newline, a `;` or
; the block a header ends with
(def %py-ann-stmt
  (fn (self toks acc)
    (match
      ((eq? toks ()) (pair acc ()))
      ((match
         ((eq? (%py-label (first toks)) (lit tok-newline)) #t)
         ((%py-op-is? (first toks) ";") #t)
         (#t (%py-block? (first toks))))
        (pair (pair (first toks) acc) (rest toks)))
      (#t (self (rest toks) (pair (first toks) acc))))))
(def %py-ann-end?
  (fn (_ t)
    (if (eq? (%py-label t) (lit tok-newline)) #t (%py-op-is? t ";"))))
(def %py-ann-rewrite
  (fn (_ st in-fn)
    (let ((last (if (null? st) () (List ref (- (python-length st) 1) st))))
      (match
        ((null? st) st)
        ; a header: its block is a scope of its own when the header is a def
        ; or a class, and the rest of the header is not read
        ((%py-block? last)
          (%py-append (python-take (- (python-length st) 1) st)
            (list (pair (lit tok-block) (pair
                    (match
                      ((%py-kw? (first st) "def") (%py-ann-fn-body (%py-block-toks last)))
                      ((if (%py-kw? (first st) "async")
                         (%py-kw? (if (null? (rest st)) () (first (rest st))) "def") #f)
                        (%py-ann-fn-body (%py-block-toks last)))
                      ((%py-kw? (first st) "class") (%py-ann-class-body (%py-block-toks last)))
                      (#t (%py-annotations (%py-block-toks last) in-fn)))
                    ; the block's line and the next, as the reader recorded them
                    (rest (rest last)))))))
        ; a header whose suite is on its line -- `if d: q: int = 9` -- has the
        ; suite rewritten past the header's own colon
        ((%py-ann-inline-header? (first st))
          (let ((hd (%py-ann-header st 0 ())))
            (if (null? hd)
              st
              (%py-append (first hd)
                (match
                  ((%py-kw? (first st) "def") (%py-ann-fn-body (rest hd)))
                  ((%py-kw? (first st) "class") (%py-ann-class-body (rest hd)))
                  (#t (%py-ann-rewrite (rest hd) in-fn)))))))
        ((not (eq? (%py-label (first st)) (lit tok-name))) st)
        (#t
          (let ((sp (%py-ann-split st ())))
            (if (null? sp)
              st
              (let ((target (first sp)) (after (rest sp)))
                (let ((v (%py-ann-value after)))
                  (%py-append
                    ; a class body's NAME: kept
                    (if (if (first %py-ann-cls) (null? (rest target)) #f)
                      (%py-ann-keep (%py-val (first target))
                        (python-take
                          (- (python-length after)
                            (if (null? v) (if (%py-ann-end? last) 1 0) (python-length v)))
                          after))
                      ())
                  (match
                    ((not (null? v)) (%py-append target v))
                    (#t
                      (pair
                        (if (if in-fn (null? (rest target)) #f)
                          (list (lit tok-kw) "%local")
                          (list (lit tok-kw) "pass"))
                        (%py-append (if (if in-fn (null? (rest target)) #f) target ())
                          (if (%py-ann-end? last) (list last) ())))))))))))))))
(def %py-ann-inline-header?
  (fn (_ t)
    (if (not (eq? (%py-label t) (lit tok-kw)))
      #f
      (%py-str-seen? (%py-val t)
        (list "if" "elif" "else" "while" "for" "with" "try" "except" "finally"
          "def" "class")))))
; (HEADER-WITH-ITS-COLON . SUITE): ST split at the header's colon, which is
; the first `:` past any lambda's own; () without one.  PENDING counts the
; lambdas whose colon is still to come.
(def %py-ann-header
  (fn (self st pending acc)
    (match
      ((null? st) ())
      ((%py-kw? (first st) "lambda") (self (rest st) (+ pending 1) (pair (first st) acc)))
      ((if (%py-op-is? (first st) ":") (= pending 0) #f)
        (pair (python-reverse (pair (first st) acc)) (rest st)))
      ((%py-op-is? (first st) ":") (self (rest st) (- pending 1) (pair (first st) acc)))
      (#t (self (rest st) pending (pair (first st) acc))))))
; (TARGET . AFTER-THE-COLON) when ST is `target : ...` with a target that is a
; name and what may follow one -- attributes, subscripts -- else ()
(def %py-ann-split
  (fn (self st acc)
    (match
      ((null? st) ())
      ((%py-op-is? (first st) ":") (if (null? acc) () (pair (python-reverse acc) (rest st))))
      ((match
         ((eq? (%py-label (first st)) (lit tok-name)) #t)
         ((%py-op-is? (first st) ".") #t)
         ((%py-group? (first st) "[") (not (null? acc)))
         ((%py-group? (first st) "(") (not (null? acc)))
         (#t #f))
        (self (rest st) (pair (first st) acc)))
      (#t ()))))
; the `= VALUE...` an annotation is followed by, from its `=` on, or ()
(def %py-ann-value
  (fn (self toks)
    (match
      ((null? toks) ())
      ((%py-op-is? (first toks) "=") toks)
      (#t (self (rest toks))))))

; THE LINE EACH STATEMENT IS ON, for a traceback: the line the newline before
; it opened, or, where no newline precedes it -- the first statement of a
; block, or the one after a block, whose newline the block's end took -- the
; one the block recorded (tokens.x, mk-tok-block), kept here as the parse
; reaches it.  Each statement is preceded by the form that sets its frame's
; line (python/runtime-flow.x, %py-ln); one on the same line as the statement
; before it, after a `;`, sets nothing new and is not preceded.
(def %py-cur-line (pair 1 ()))
(def %py-nl-line
  (fn (self toks line)
    (if (null? toks) line
      (if (eq? (%py-label (first toks)) (lit tok-newline))
        (let ((l (if (null? (rest (first toks))) () (first (rest (first toks))))))
          (self (rest toks) (if (number? l) l line)))
        line))))
(def %py-stmts-from
  (fn (self toks acc prev)
    (let ((t (%py-skip-nl toks)))
      (if (null? t)
        (pair (python-reverse acc) t)
        (let ((line (%py-nl-line toks (first %py-cur-line))))
          (python-gc-ticks! 64)
          (%set-first! %py-cur-line line)
          (if (eq? line prev) () (%py-co-push! 0 line))
          (let ((r (%py-stmt t)))
            (self (rest r)
              (if (eq? line prev)
                (pair (first r) acc)
                (pair (first r) (pair (list (lit %set-first!) (lit %py-ln) line) acc)))
              line)))))))
(set! %py-stmts (fn (_ toks acc) (%py-stmts-from toks acc ())))

(python-sweep!)
; --- import ------------------------------------------------------------------
;
; `import a`, `import a as b`, `from a import x, y`, `from a import x as z`
; and `from a import *`.  A DOTTED name is read whole and handed to the
; importer (python/runtime-flow.x, %py-import), which answers
; ModuleNotFoundError for a name it cannot find -- which is what lets a program
; whose import fails take its own fallback path, the way the corpus writes a
; probe.
(def %py-dotted-name
  (fn (self toks acc)
    (if (null? toks)
      (pair acc toks)
      (if (%py-op-is? (first toks) ".")
        (if (null? (rest toks))
          (pair acc toks)
          (self (rest (rest toks))
            (Str8 append acc (Str8 append "." (%py-val (first (rest toks)))))))
        (pair acc toks)))))

(def %py-import-name
  (fn (_ toks)
    (if (not (eq? (%py-label (if (null? toks) () (first toks))) (lit tok-name)))
      (Err raise (lit syntax) "expected a module name after import" ())
      (%py-dotted-name (rest toks) (%py-val (first toks))))))

; The module a `from` names: `a.b`, or a relative name -- dots, then a dotted
; name or none (`.`, `..a`) -- which __import__ resolves against the package of
; the module the statement is in, given the dots as its level (%py-rel-split).
(def %py-from-name
  (fn (_ toks)
    (if (%py-op-is? (if (null? toks) () (first toks)) ".")
      (%py-from-dots (rest toks) ".")
      (%py-import-name toks))))
(def %py-from-dots
  (fn (self toks dots)
    (let ((t (if (null? toks) () (first toks))))
      (match
        ((%py-op-is? t ".") (self (rest toks) (Str8 append dots ".")))
        ((eq? (%py-label t) (lit tok-name))
          (let ((r (%py-import-name toks)))
            (pair (Str8 append dots (first r)) (rest r))))
        (#t (pair dots toks))))))

; the name a module is bound under: `import a.b` binds `a`, `as` renames.
; Str8 index-of answers NIL when the substring is absent, not -1.
(def %py-import-head
  (fn (_ name)
    (let ((i (Str8 index-of "." name)))
      (if (null? i) name (Str8 sub 0 i name)))))

; `from a import x, y as z` -- each name bound, `as` renaming it
; `from a import *` binds the names the module's __all__ lists, or without one
; every name it has that does not begin with an underscore -- a module's own
; names, and the attributes of anything else the program's table holds.  The
; parser cannot know them, so this reads them at run time and defines each in
; the module the statement is in -- only a module's top level may say it --
; found from the environment it runs in, which is why it is an operative; at
; the prompt, that environment.  It lives in this file because turning a
; Python name into a symbol is the parser's own reader.
(def %py-import-star
  (op (module) e
    (let ((ns (%py-ns-around e)))
      (%py-star-bind! (if (null? ns) e (first (first ns))) (eval module e)))))

(def %py-star-bind!
  (fn (_ env m)
    (let ((all (%py-star-all m)))
      (if (same? all %py-mod-missing)
        (%py-star-rows! env (%py-star-rows m))
        (%py-star-names! env m (python-iter-elems all))))))

; The module's __all__, or %py-mod-missing when reading it raises
; AttributeError, as a module's own __getattr__ may for it.
(def %py-star-all
  (fn (_ m)
    (guard (e (if (%py-exc-match e %py-exc-AttributeError) %py-mod-missing (error e)))
      (%py-getattr m "__all__"))))

; Each name __all__ lists, which must be a str, bound to the module's value.
(def %py-star-names!
  (fn (self env m names)
    (if (null? names)
      ()
      (if (not (python-str-is (first names)))
        (Err raise (lit type)
          (Str8 append "Item in __all__ must be str, not "
            (python-class-name (python-type-of (first names)))) ())
        (let ((k (python-text->x (first names))))
          (%py-env-def! env (%py-name->sym k) (%py-getattr m k))
          (self env m (rest names)))))))

; Without __all__, the names as ("name" . value) rows: a module's own, an
; instance's attributes, a class's own rows.  Anything else has none to give.
(def %py-star-rows
  (fn (_ m)
    (match
      ((%py-mod-is m) (%py-mod-rows m))
      ((python-obj-is m) (%py-star-x-rows (%py-attr-entries (python-obj-attrs m))))
      ((%py-class-is m) (%py-star-x-rows (%py-class-rows m)))
      (#t
        (Err raise (lit import) "from-import-* object has no __dict__ and no __all__" ())))))
(def %py-star-x-rows
  (fn (self entries)
    (if (null? entries)
      ()
      (pair (pair (python-text->x (first (first entries))) (rest (first entries)))
        (self (rest entries))))))

(def %py-star-rows!
  (fn (self env rows)
    (if (null? rows)
      ()
      (do
        (if (Str8 =? (Str8 sub 0 1 (first (first rows))) "_")
          ()
          (%py-env-def! env (%py-name->sym (first (first rows))) (rest (first rows))))
        (self env (rest rows))))))

; `import a, b as c` -- a comma-separated list, each binding its own name
(def %py-import-list
  (fn (self toks acc)
    (let ((r (%py-import-name toks)))
      (let ((name (first r)) (after (rest r)))
        (let ((bound
                (if (%py-kw? (if (null? after) () (first after)) "as")
                  (let ((n (if (null? (rest after)) () (first (rest after)))))
                    (if (not (eq? (%py-label n) (lit tok-name)))
                      (Err raise (lit syntax) "expected a name after as" ())
                      (list (%py-name->sym (%py-val n)) (rest (rest after))
                        (list (lit %py-imp-leaf) (%py-imp-form name () 0) name))))
                  ; `import a.b` binds the head name to the head package the
                  ; call answers, as Python does; with `as` the name is the
                  ; named module's
                  (list (%py-name->sym (%py-import-head name)) after (%py-imp-form name () 0)))))
          ; assigned, as a def's name is (%py-stmt-binds)
          (%py-bound! (list (first bound)))
          (let ((acc2 (pair (list (lit set!) (first bound) (first (rest (rest bound)))) acc))
                (rest-toks (first (rest bound))))
            (if (%py-op-is? (if (null? rest-toks) () (first rest-toks)) ",")
              (self (rest rest-toks) acc2)
              (pair (pair (lit do) (python-reverse acc2)) rest-toks))))))))

; `from X import a, b as c`: one call of __import__ asking for the names, then
; each (ATTR SYM) read off what it answered and bound (python/runtime-flow.x,
; %py-from-bind).  REL is (NAME . LEVEL), the module's name split from its dots.
(def %py-from-imports
  (fn (self rel toks specs)
    (match
      ((if (null? toks) #t (eq? (%py-label (first toks)) (lit tok-newline)))
        (pair (%py-from-bind-form rel (python-reverse specs)) toks))
      ((%py-op-is? (first toks) ",") (self rel (rest toks) specs))
      ((not (eq? (%py-label (first toks)) (lit tok-name)))
        (Err raise (lit syntax) "expected a name after import" ()))
      (#t
        (let ((attr (%py-val (first toks))))
          (if (%py-kw? (if (null? (rest toks)) () (first (rest toks))) "as")
            (let ((n (if (null? (rest (rest toks))) () (first (rest (rest toks))))))
              (if (not (eq? (%py-label n) (lit tok-name)))
                (Err raise (lit syntax) "expected a name after as" ())
                (self rel (rest (rest (rest toks)))
                  (pair (list attr (%py-name->sym (%py-val n))) specs))))
            (self rel (rest toks) (pair (list attr (%py-name->sym attr)) specs))))))))
(def %py-from-bind-form
  (fn (_ rel specs)
    ; the names are bound for the statements after this one
    (%py-bound! (%py-spec-syms specs))
    (pair (lit %py-from-bind)
      (pair (%py-imp-form (first rel) (%py-spec-attrs specs) (rest rel)) specs))))
(def %py-spec-attrs
  (fn (self specs) (if (null? specs) () (pair (first (first specs)) (self (rest specs))))))
(def %py-spec-syms
  (fn (self specs) (if (null? specs) () (pair (first (rest (first specs))) (self (rest specs))))))

; The call an import statement makes: whichever __import__ the program's
; builtins hold, with the name, the names asked for (() for None), the level,
; and the namespace of the module the statement is in.
(def %py-imp-form
  (fn (_ name names level)
    (list (lit %py-imp) (lit %py-import-call) name (list (lit lit) names) level
      (list (lit %py-ns-here)))))

; A `from` module name split into (NAME . LEVEL): `..a` is ("a" . 2), `.` is
; ("" . 1), and an absolute name is itself at level 0.
(def %py-rel-split
  (fn (self name level)
    (if (if (> (Str8 length name) 0) (Str8 =? (Str8 sub 0 1 name) ".") #f)
      (self (Str8 sub 1 (- (Str8 length name) 1) name) (+ level 1))
      (pair name level))))

(python-sweep!)
; --- with --------------------------------------------------------------------
;
; `with EXPR as NAME:` binds what __enter__ answers and runs the body inside a
; guard, so an exception reaches __exit__ and a normal finish reaches it too.
; The body is emitted INLINE rather than as a closure: `break`, `continue` and
; `return` are lexical here, and wrapping the body in a lambda would put them
; out of reach of the loop or function they belong to.
;
; Several items NEST, left to right, which is what `with A() as a, B() as b:`
; means -- and it is why B's __exit__ runs before A's.
; The enter and the two exits, as the forms to emit.  `async with` is the
; same machinery awaiting the same three calls, so it passes its own trio
; rather than growing a second copy of the wind-stack handling below.
(def %py-with-enter
  (fn (_ async?)
    (if async?
      (list (lit %py-aenter) (lit %py-gen) (lit %py-mgr))
      (list (lit %py-enter) (lit %py-mgr)))))
(def %py-with-ok
  (fn (_ async?)
    (if async?
      (list (lit %py-awith-normal) (lit %py-gen) (lit %py-mgr))
      (list (lit %py-with-normal) (lit %py-mgr)))))
(def %py-with-raised
  (fn (_ async?)
    (if async?
      (list (lit %py-awith-exc) (lit %py-gen) (lit %py-mgr) (lit %py-we)
        (%py-frame-name-now) (%py-parse-file-now))
      (list (lit %py-with-exc) (lit %py-mgr) (lit %py-we)
        (%py-frame-name-now) (%py-parse-file-now)))))

(def %py-with-body ())
(def %py-with-body-of ())
(set! %py-with-body (fn (_ items body) (%py-with-body-of items body #f)))
(set! %py-with-body-of
  (fn (self items body async?)
    (if (null? items)
      body
      (let ((it (first items)))
        (let ((mgr (first it)) (name (rest it)))
          (list (lit let) (list (list (lit %py-mgr) mgr))
            ; `as NAME` stores to the name its scope holds, as an assignment
            ; does, so it is still bound after the with
            (list (lit %seq)
              (if (null? name)
                (%py-with-enter async?)
                (list (lit set!) name (%py-with-enter async?)))
              ; a cell, so the normal exit is taken only when the body ran to
              ; the end: a handler that swallowed an exception has already
              ; called __exit__ and must not call it twice
              (list (lit let) (list (list (lit %py-wok) (list (lit pair) #f ())))
                ; AN ESCAPE OUT OF THE BODY IS A NORMAL EXIT, and Python calls
                ; __exit__(None, None, None) on the way past.  The wind entry
                ; is what a `return`, `break` or `continue` finds and runs
                ; (python/runtime.x, "Unwinding on the way out"); the two paths
                ; that leave here on their own feet drop it first.  Nested
                ; items push outermost first, so the unwind calls the inner
                ; __exit__ before the outer one -- the order `with A(), B():`
                ; already has.
                (list (lit let) (list (list (lit %py-ww)
                                            (list (lit %py-wind-push!)
                                              (list (lit fn) (list (lit _))
                                                (%py-with-ok async?)))))
                  (list (lit %seq)
                    (list (lit guard)
                      (list (lit %py-we)
                        (list (lit %seq) (list (lit %py-wind-drop!) (lit %py-ww))
                          (%py-with-raised async?)))
                      (list (lit %seq)
                        (self (rest items) body async?)
                        (list (lit %set-first!) (lit %py-wok) #t)))
                    (list (lit %seq) (list (lit %py-wind-drop!) (lit %py-ww))
                      (list (lit if) (list (lit first) (lit %py-wok))
                        (%py-with-ok async?)
                        ()))))))))))))

; ITEM, ITEM, ... : each is an expression with an optional `as NAME`
(def %py-with-items
  (fn (self toks acc)
    (let ((e (%py-test toks)))
      (let ((after (rest e)))
        (if (%py-kw? (if (null? after) () (first after)) "as")
          (let ((n (if (null? (rest after)) () (first (rest after)))))
            (if (not (eq? (%py-label n) (lit tok-name)))
              (Err raise (lit syntax) "expected a name after as" ())
              (let ((acc2 (pair (pair (first e) (%py-name->sym (%py-val n))) acc))
                    (more (rest (rest after))))
                (if (%py-op-is? (if (null? more) () (first more)) ",")
                  (self (rest more) acc2)
                  (pair (python-reverse acc2) more)))))
          (let ((acc2 (pair (pair (first e) ()) acc)))
            (if (%py-op-is? (if (null? after) () (first after)) ",")
              (self (rest after) acc2)
              (pair (python-reverse acc2) after))))))))

; The body after the items, compiled with the names they bind with `as` bound
; for certain in it.
(def %py-with-block
  (fn (_ items)
    (def names
      (fn (self its)
        (match
          ((null? its) ())
          ((null? (rest (first its))) (self (rest its)))
          (#t (pair (rest (first its)) (self (rest its)))))))
    (%py-bound-in (names (first items)) (fn (_) (%py-block (rest items))))))

(set! %py-stmt
  (fn (_ toks)
    (let ((t (first toks)))
      ; if / while / def are decided by the leading NAME.  They are keywords to
      ; the parser and plain names to the tokenizer, which is where that
      ; distinction belongs.
      (match
        ; a compound header takes its block with it (%py-block), so a block
        ; that reaches here was indented with nothing to open it
        ((%py-block? t) (Err raise (lit indent) "unexpected indent" ()))
        ((%py-kw? t "class") (%py-class-stmt (rest toks)))
        ; a declaration compiles to nothing: %py-def reads them off the body
        ((if (%py-kw? t "nonlocal") (eq? (first %py-fn-depth) 0) #f)
          (Err raise (lit syntax)
            "nonlocal declaration not allowed at module level" ()))
        ((if (%py-kw? t "global") #t (%py-kw? t "nonlocal"))
          (let ((sp (%py-line-of (rest toks) ()))) (pair () (rest sp))))
        ((%py-kw? t "with")
          (let ((items (%py-with-items (rest toks) ())))
            (let ((blk (%py-with-block items)))
              (pair (%py-with-body (first items) (first blk)) (rest blk)))))
        ((%py-kw? t "import") (%py-import-list (rest toks) ()))
        ((%py-kw? t "from")
          (let ((r (%py-from-name (rest toks))))
            (let ((rel (%py-rel-split (first r) 0)) (after (rest r)))
              (if (not (%py-kw? (if (null? after) () (first after)) "import"))
                (Err raise (lit syntax) "expected import after a from" ())
                (let ((what (rest after)))
                  (match
                    ((not (%py-op-is? (if (null? what) () (first what)) "*"))
                      (%py-from-imports rel what ()))
                    ; `from a import *` binds every public name the module
                    ; has, which only a module's own names can take
                    ((if (eq? (first %py-fn-depth) 0)
                        (null? (first %py-current-class))
                        #f)
                      (pair (list (lit %py-import-star)
                              (%py-imp-form (first rel) (list "*") (rest rel)))
                        (rest what)))
                    (#t (Err raise (lit syntax)
                          "import * only allowed at module level" ()))))))))
        ; `del` takes a target list: names, subscripts, slices, attributes,
        ; and ( ) or [ ] of them (%py-delete)
        ((%py-kw? t "del")
          (let ((sp (%py-line-of (rest toks) ())))
            (if (null? (first sp))
              (Err raise (lit syntax) "invalid syntax" ())
              (pair (%py-delete (%py-target-tree (first sp))) (rest sp)))))
        ((%py-kw? t "try") (%py-try (rest toks)))
        ((%py-kw? t "raise") (%py-raise-stmt (rest toks)))
        ((%py-kw? t "assert") (%py-assert-stmt (rest toks)))
        ; THE CONDITION IS PYTHON'S TRUTH, NOT x's.  `if []:` must not run its
        ; body: an empty list is falsy in Python and a PY-LIST instance is a
        ; non-nil value to x, so the bare value in an x `if` was silently wrong.
        ; bool() stated the rule once in %py-truthy; conditions now ask it.
        ((%py-kw? t "if")
          (let ((r (%py-if-chain (rest toks))))
            ; what each branch that falls through binds is bound after it
            (if (same? (first %py-block-bound) %py-leaves) ()
              (%set-first! %py-bound-now (first %py-block-bound)))
            r))
        ; `async def`, `async for`, `async with` -- the last two only inside
        ; an async def, which is what makes either a SyntaxError elsewhere
        ((%py-kw? t "async")
          (let ((nx (if (null? (rest toks)) () (first (rest toks)))))
            (match
              ((%py-kw? nx "def") (%py-def (rest (%py-async-strip toks))))
              ((null? (first %py-in-async))
                (Err raise (lit syntax)
                  (if (%py-kw? nx "with") "'async with' outside async function"
                    "'async for' outside async function") ()))
              ((%py-kw? nx "for") (%py-async-for (rest (rest toks))))
              ((%py-kw? nx "with") (%py-async-with (rest (rest toks))))
              (#t (Err raise (lit syntax) "expected def, for or with after async" ())))))
        ((%py-kw? t "for") (%py-for (rest toks)))
        ((%py-kw? t "while")
          (let ((c (%py-test (rest toks))))
            (let ((b (%py-block (rest c))))
              (let ((e (%py-loop-else (rest b))))
                (pair
                  (%py-loop-tail
                    (list
                      (list (lit fn) (list (lit self))
                        (list (lit if) (list (lit %py-truthy) (first c))
                          (list (lit %seq) (list (lit python-gc-tick!))
                            (list (lit %seq) (%py-wrap-escape (first b) (lit %py-continue))
                              (list (lit self))))
                          ())))
                    (first e))
                  (rest e))))))
        ; `@d def f` is (def f (d FN)) and `@d class C` is (set! C (d CLASS)):
        ; the decorators wrap the value the statement binds
        ((%py-op-is? t "@")
          (let ((ds (%py-decos-of toks ())))
            (let ((t2 (%py-async-strip (rest ds))))
              (let ((r (match
                         ((%py-kw? (if (null? t2) () (first t2)) "def")
                           (%py-def (rest t2)))
                         ((%py-kw? (if (null? t2) () (first t2)) "class")
                           (%py-class-stmt (rest t2)))
                         (#t (Err raise (lit syntax)
                               "a decorator must be followed by a def or a class"
                               ())))))
                (pair
                  (list (first (first r)) (first (rest (first r)))
                    (%py-wrap-decos (first ds) (first (rest (rest (first r))))))
                  (rest r))))))
        ((%py-kw? t "def") (%py-def (rest toks)))
        ((%py-kw? t "return")
          (if (eq? (first %py-fn-depth) 0)
            (Err raise (lit syntax) "'return' outside function" ())
            (let ((nxt (if (null? (rest toks)) () (first (rest toks)))))
              (if (if (null? nxt) #t
                    (if (eq? (%py-label nxt) (lit tok-newline)) #t
                      (%py-block? nxt)))
                (pair (list (lit %py-return) ()) (rest toks))
                (%seq (if (eq? (first %py-in-async) (lit agen))
                        (Err raise (lit syntax) "'return' with value in async generator" ())
                        ())
                (let ((r (%py-exprlist (rest toks))))
                  (pair (list (lit %py-return) (first r)) (rest r))))))))
        ((%py-kw? t "pass") (pair () (rest toks)))
        ; a bare annotation's name in a function (%py-annotations)
        ((%py-kw? t "%local") (pair () (rest (rest toks))))
        ; a class body's annotation, met outside the body's own statements
        ((%py-kw? t "%annotate") (pair () (rest (%py-exprlist (rest (rest toks))))))
        ((%py-kw? t "break")
          (%seq (%set-first! %py-escapes (int+ (first %py-escapes) 1))
            (pair (list (lit %py-break) ()) (rest toks))))
        ((%py-kw? t "continue")
          (%seq (%set-first! %py-escapes (int+ (first %py-escapes) 1))
            (pair (list (lit %py-continue) ()) (rest toks))))
        ; a target list and an `=` (%py-assign-stmt): `x = v`, `a, b = v`,
        ; `(a, *b) = v`, `x[i] = y = v`
        ((not (null? (%py-assign-split toks))) (%py-assign-stmt toks))
        ; A statement can BEGIN with a unary operator (`~x`, `-x` as an
        ; expression statement); the postfix-target probe below would
        ; refuse the op token, so these go straight to the expression
        ; parser.
        ((if (%py-op-is? t "-") #t
                    (if (%py-op-is? t "+") #t (%py-op-is? t "~")))
          (%py-echoed (%py-exprlist toks)))
        ; A KEYWORD THAT BEGINS AN EXPRESSION -- yield, not, lambda, await
        ; -- begins an expression STATEMENT when no arm above claimed it.
        ; The postfix-target probe below has no arm for a keyword token
        ; (it used to see these as names and tolerate them by accident),
        ; so they go straight to the expression parser, which owns them.
        ((eq? (%py-label t) (lit tok-kw)) (%py-echoed (%py-exprlist toks)))
        ; ASSIGNMENT IS DECIDED BY WHAT FOLLOWS A TARGET, not by the
        ; structure of the first token.  Parse a postfix expression -- a
        ; name, a subscript, an attribute, a call -- and then look.
        ; If it is not an assignment the tokens are re-parsed from the
        ; start as an expression list (`a, b` alone is a tuple), which
        ; costs a second pass over one statement and keeps the two cases
        ; from having to agree about precedence.
        (#t
          (let ((tgt (%py-postfix toks)))
            (let ((nxt (if (null? (rest tgt)) () (first (rest tgt)))))
              (if (%py-op-is? nxt "=")
                (let ((r (%py-exprlist (rest (rest tgt)))))
                  (pair (%py-store (first tgt) (first r)) (rest r)))
                (let ((aug (%py-op-sym nxt %py-aug-ops)))
                  (if (null? aug)
                    (%py-echoed (%py-exprlist toks))
                    ; `t op= v` is `t = t op v`, and v is an expression
                    ; list: `t += 1, 2` adds a tuple.  The target is
                    ; evaluated twice for a subscript, which is wrong for an
                    ; expression with side effects and right for every
                    ; case this handles today.
                    (let ((r (%py-exprlist (rest (rest tgt)))))
                      ; a name is bound for the statements after this one
                      (%py-bound! (%py-read-syms (first tgt)))
                      (pair
                        (%py-store (first tgt)
                          (list aug (first tgt) (first r)))
                        (rest r)))))))))))))

(python-sweep!)
; `else:` after an if.  `elif` is `else: if ...`, which is what Python's own
; grammar says it is, so it needs no separate layout.
; A store depends on the target's STRUCTURE: a name is a set!, a subscript is an
; item assignment. Anything else is not assignable, and saying so here is better
; than emitting a form that fails obscurely at run time.
; `for NAME in ITER: BODY` walks the iterable's elements, binding NAME each
; time. Recursion in tail position, the same technique `while` uses and for the same
; reason: there is no loop construct, and a non-tail call has no depth limit
; behind it.
;
; The item variable is a plain assignment, so it lives in whatever scope the
; hoist put it in -- which is Python's rule too: a for target outlives its loop.
; `for a, b in pairs:` unpacks each item -- the same rule as `a, b = x` applied
; once per iteration, so the target is an assignment's target tree
; (%py-target-tree), nested and starred ones too: `for (a, b), *c in rows`.
; A target holds no `in`, so its first one ends it.
(def %py-for-target-toks
  (fn (self toks acc)
    (match
      ((null? toks) (Err raise (lit syntax) "expected in after a for target" ()))
      ((%py-kw? (first toks) "in")
        (if (null? acc)
          (Err raise (lit syntax) "expected a target after for" ())
          (pair (python-reverse acc) (rest toks))))
      (#t (self (rest toks) (pair (first toks) acc))))))
; (TREE . TOKENS-AFTER-IN)
(def %py-for-target
  (fn (_ toks)
    (let ((h (%py-for-target-toks toks ())))
      (pair (%py-target-tree (first h)) (rest h)))))
(def %py-for-tree (fn (_ toks) (first (%py-for-target toks))))
; The names a target tree binds, in source order: a subscript or attribute
; target binds none.
(def %py-tree-names
  (fn (self node acc)
    (match
      ((eq? (first node) (lit name)) (pair (first (rest node)) acc))
      ((eq? (first node) (lit star)) (self (first (rest node)) acc))
      ((eq? (first node) (lit seq)) (%py-trees-names (first (rest node)) acc))
      (#t acc))))
(def %py-trees-names
  (fn (self nodes acc)
    (if (null? nodes) acc (self (rest nodes) (%py-tree-names (first nodes) acc)))))
; (NAMES . TOKENS-AFTER-IN), the names as text
(def %py-for-names
  (fn (_ toks acc)
    (let ((t (%py-for-target toks)))
      (pair (python-reverse (%py-tree-names (first t) ())) (rest t)))))
; What may follow `for`: a name, a bracketed target, or a starred one.
(def %py-for-start?
  (fn (_ t)
    (match
      ((null? t) #f)
      ((eq? (%py-label t) (lit tok-name)) #t)
      ((%py-group? t "(") #t)
      ((%py-group? t "[") #t)
      ((%py-op-is? t "*") #t)
      (#t #f))))

(def %py-syms-of
  (fn (self names acc)
    (if (null? names)
      (python-reverse acc)
      (self (rest names) (pair (%py-target-sym (first names) "assign to") acc)))))

; A name or a flat list of names binds as it always has; any other tree --
; nested, starred, a subscript -- is the assignment it reads as.
(def %py-for-bind
  (fn (_ tree)
    (let ((syms (%py-flat-syms tree)))
      (match
        ((null? syms) (%py-assign tree (lit %py-item)))
        ((null? (rest syms)) (list (lit set!) (first syms) (lit %py-item)))
        (#t
          (list (lit let)
            (list (list (lit %py-unpacked)
                    (list (lit %py-unpack) (lit %py-item) (%py-count syms))))
            (pair (lit do) (%py-unpack-sets syms 0 ()))))))))
; The symbols of a name, or of a seq of nothing but names, else nil.
(def %py-flat-syms
  (fn (_ tree)
    (match
      ((eq? (first tree) (lit name))
        (list (%py-target-sym (first (rest tree)) "assign to")))
      ((not (eq? (first tree) (lit seq))) ())
      ((%py-all-names? (first (rest tree)))
        (%py-syms-of (python-reverse (%py-trees-names (first (rest tree)) ())) ()))
      (#t ()))))
(def %py-all-names?
  (fn (self nodes)
    (match
      ((null? nodes) #t)
      ((eq? (first (first nodes)) (lit name)) (self (rest nodes)))
      (#t #f))))

(python-sweep!)
; --- break and continue ------------------------------------------------------
;
; Both are ESCAPES -- the technique `return` already uses: the loop binds a
; continuation, the statement invokes it.  `break` needs one per LOOP,
; `continue` one per ITERATION, and a stack copy per iteration is not a price
; an ordinary loop should pay, so a loop binds only what its body reaches for.
;
; The question is asked of the COMPILED body rather than of the tokens, and
; that is what makes nesting come out right: by the time an outer loop asks,
; an inner loop has already bound its own %py-break, so an occurrence still
; FREE here is one that belongs to THIS loop.  The same reading decides the
; error case -- a `break` still free in a whole function body is outside every
; loop, which is a SyntaxError before anything runs.

(def %py-sym-in?
  (fn (self syms sym)
    (match
      ((pair? syms)
        (match ((eq? (first syms) sym) #t) (#t (self (rest syms) sym))))
      (#t #f))))

; A form that BINDS the name -- the only `fn` this ever meets with the name in
; its parameters is a nested loop's own wrapper, and that is precisely the
; occurrence this loop must not claim.
(def %py-shadows?
  (fn (_ form sym)
    (match
      ((eq? (first form) (lit fn))
        (match ((pair? (rest form)) (%py-sym-in? (first (rest form)) sym)) (#t #f)))
      (#t #f))))

(def %py-free-ref?
  (fn (self form sym)
    (match
      ((pair? form)
        (match
          ((%py-shadows? form sym) #f)
          ((self (first form) sym) #t)
          (#t (self (rest form) sym))))
      (#t (eq? form sym)))))

; A BODY WITH NO BREAK OR CONTINUE IN IT IS NOT WALKED TO FIND ONE.  Every
; loop asks this of its body and every def and module of the whole of
; theirs, a walk of the compiled forms each time: 231,000 steps for a
; 923-line module, nearly all of them over bodies that say neither word.
; %py-escapes counts the `break` and `continue` statements compiled so far
; in the def being compiled -- the module's, outside any -- and a def starts
; its own count at zero and hands the outer one back when it closes.  The
; count only grows inside a scope, so zero means no form of this scope can
; hold one, and anything else falls through to the walk as before.
(def %py-escapes (pair 0 ()))
(def %py-escape-free?
  (fn (_ form sym)
    (match
      ((int= (first %py-escapes) 0) #f)
      (#t (%py-free-ref? form sym)))))

; %py-escape, not the raw call/cc: an escape must run the cleanup it is about
; to jump over (python/runtime.x, "Unwinding on the way out").
(def %py-wrap-escape
  (fn (_ form sym)
    (if (%py-escape-free? form sym)
      (list (lit %py-escape) (list (lit fn) (list (lit _) sym) form))
      form)))

; A scope boundary: every loop inside has had its turn, so anything left is
; outside one.  CPython words the two cases differently; so does this.
(def %py-check-escapes
  (fn (_ body)
    (if (%py-escape-free? body (lit %py-break))
      (Err raise (lit syntax) "'break' outside loop" ())
      (if (%py-escape-free? body (lit %py-continue))
        (Err raise (lit syntax) "'continue' not properly in loop" ())
        body))))

; `for ... else:` / `while ... else:` -- the clause that runs when the loop RAN
; OUT.  Not %py-else: that one also takes `elif`, which Python does not allow
; after a loop and which is left to be the syntax error it is.
(def %py-loop-else
  (fn (_ toks)
    (let ((t (%py-skip-nl toks)))
      (if (null? t)
        (pair () t)
        (if (%py-kw? (first t) "else")
          (let ((b (%py-block (rest t))))
            (pair (first b) (rest b)))
          (pair () t))))))

; THE ELSE IS GUARDED ON WHICH WAY THE LOOP LEFT, and it sits OUTSIDE the
; escape the loop binds.  Both halves are the semantics:
;
;   outside, because a `break` written in an else belongs to the ENCLOSING
;   loop -- `for i: (for j: pass else: break)` breaks the OUTER one -- so the
;   else must not be inside this loop's binding, which also leaves a break
;   with no loop around it free for %py-check-escapes to refuse;
;
;   guarded, because the escape answers what it was passed when `break` jumped
;   -- () -- and the body's own value when the loop ran out.  That value is 1
;   here, chosen for nothing but being something () is not.
;
; %py-escape, not the raw call/cc: this binds a `break` like any other loop
; does, so it owes the same unwinding (python/runtime.x, "Unwinding on the way
; out").  The raw one skips the `finally` of the iteration that breaks, which
; is the whole of what %py-escape exists to stop.  It answers exactly what
; call/cc answers, so the guard above reads the same either way.
;
; A loop with no `break` in it always runs its else, and pays no continuation
; to find that out.
(def %py-loop-tail
  (fn (_ loop els)
    (match
      ((null? els) (%py-wrap-escape loop (lit %py-break)))
      ((not (%py-escape-free? loop (lit %py-break))) (list (lit %seq) loop els))
      (#t
        (list (lit if)
          (list (lit null?)
            (list (lit %py-escape)
              (list (lit fn) (list (lit _) (lit %py-break))
                (list (lit %seq) loop 1))))
          ()
          els)))))

; `async for x in A:` -- __aiter__ once, then each __anext__ awaited until it
; raises StopAsyncIteration.  The loop is the one `for` uses, with the pull
; replaced by that await.
(def %py-async-for
  (fn (_ toks)
    (if (not (%py-for-start? (if (null? toks) () (first toks))))
      (Err raise (lit syntax) "expected a name after async for" ())
      (let ((n (%py-for-names toks ())))
        (let ((syms (%py-syms-of (first n) ())))
          (let ((it (%py-exprlist (rest n))))
            (let ((b (%py-bound-in syms (fn (_) (%py-block (rest it))))))
              (let ((e (%py-loop-else (rest b))))
                (pair
                  (%py-loop-tail
                    (list
                      (list (lit fn) (list (lit self) (lit %py-ait))
                        (list (lit let)
                          (list (list (lit %py-item)
                                  (list (lit %py-async-pull) (lit %py-gen) (lit %py-ait))))
                          (list (lit if) (list (lit same?) (lit %py-item) (lit %py-gen-done))
                            ()
                            (list (lit %seq)
                              (%py-for-bind (%py-for-tree toks))
                              (list (lit %seq) (%py-wrap-escape (first b) (lit %py-continue))
                                (list (lit self) (lit %py-ait)))))))
                      (list (lit %py-aiter) (first it)))
                    (first e))
                  (rest e))))))))))

; `async with` is the same machinery `with` uses, awaiting the two methods.
(def %py-async-with
  (fn (_ toks)
    (let ((items (%py-with-items toks ())))
      (let ((blk (%py-with-block items)))
        (pair (%py-with-body-of (first items) (first blk) #t) (rest blk))))))

(def %py-for
  (fn (_ toks)
    (if (not (%py-for-start? (if (null? toks) () (first toks))))
      (Err raise (lit syntax) "expected a name after for" ())
      (let ((n (%py-for-names toks ())))
        (let ((syms (%py-syms-of (first n) ())))
          (let ((it (%py-exprlist (rest n))))
            ; the loop's names are bound for certain in its body
            (let ((b (%py-bound-in syms (fn (_) (%py-block (rest it))))))
              ; THE LOOP PULLS ONE ITEM AT A TIME from %py-iter-open's source:
              ; a generator yields lazily (its prints interleave with the
              ; body's), anything else is its materialized element list.
              (let ((e (%py-loop-else (rest b))))
                (pair
                  (%py-loop-tail
                    (list
                      (list (lit fn) (list (lit self) (lit %py-src))
                        (list (lit let) (list (list (lit %py-item) (list (lit %py-iter-pull!) (lit %py-src))))
                          (list (lit if) (list (lit same?) (lit %py-item) (lit %py-gen-done))
                            ()
                            (list (lit %seq)
                              (%py-for-bind (%py-for-tree toks))
                              (list (lit %seq) (%py-wrap-escape (first b) (lit %py-continue))
                                (list (lit self) (lit %py-src)))))))
                      (list (lit %py-iter-open) (first it)))
                    (first e))
                  (rest e))))))))))

(python-sweep!)
; --- try / except / finally --------------------------------------------------
;
; `try` compiles to x's `guard`, which binds the raised value and runs a handler
; -- and `(error e)` inside that handler re-raises it.  So the except clauses
; become an if-chain over %py-exc-match, and the fallthrough is a re-raise:
; an exception no clause names must keep travelling, not be swallowed.
;
; %py-exc is the guard's variable.  It cannot collide with a Python name
; because every Python name is emitted with a `py-` prefix.

; A clause carries its own MATCH EXPRESSION rather than a name, which is what
; lets `except X`, `except (A, B)` and bare `except` share one chain builder.
(def %py-except-tail
  (fn (_ matcher toks)
    (if (%py-kw? (if (null? toks) () (first toks)) "as")
      (let ((v (if (null? (rest toks)) () (first (rest toks)))))
        (if (not (eq? (%py-label v) (lit tok-name)))
          (Err raise (lit syntax) "expected a name after as" ())
          (let ((b (%py-block (rest (rest toks)))))
            (pair (list matcher (%py-val v) (first b)) (rest b)))))
      (let ((b (%py-block toks)))
        (pair (list matcher () (first b)) (rest b))))))

; The names inside a group, commas ignored -- shared by `except (A, B)` and a
; def's parameter list, which are the same layout once the bracket is a group.
; `*rest` IS THE LAST PARAMETER: its name joins the list like any other (so
; the locals hoist skips it) and the def reads the cell to build a dotted
; parameter list.  `**kw` is refused by name until keyword arguments exist.
(def %py-rest-param (pair () ()))

(def %py-group-names
  (fn (self toks acc)
    (if (null? toks)
      (python-reverse acc)
      (let ((t (first toks)))
        (match
          ((%py-op-is? t ",") (self (rest toks) acc))
          ((%py-op-is? t "**")
            (let ((n (if (null? (rest toks)) () (first (rest toks)))))
              (if (not (eq? (%py-label n) (lit tok-name)))
                (Err raise (lit syntax) "expected a name after **" t)
                (self (rest (rest toks)) (pair (%py-name->sym (%py-val n)) acc)))))
          ((%py-op-is? t "*")
            (let ((n (if (null? (rest toks)) () (first (rest toks)))))
              (if (not (eq? (%py-label n) (lit tok-name)))
                (Err raise (lit syntax) "expected a name after *" t)
                (do
                  (%set-first! %py-rest-param (%py-name->sym (%py-val n)))
                  (self (rest (rest toks)) (pair (%py-name->sym (%py-val n)) acc))))))
          ((eq? (%py-label t) (lit tok-name))
            (self (rest toks) (pair (%py-name->sym (%py-val t)) acc)))
          (#t (Err raise (lit syntax) "expected a name" t)))))))

; (a b . rest) -- the parameter list with the rest name as the dotted tail.
(def %py-dotted-params
  (fn (self names rest-sym)
    (if (null? names)
      rest-sym
      (if (if (null? (rest names)) (eq? (first names) rest-sym) #f)
        rest-sym
        (pair (first names) (self (rest names) rest-sym))))))

(python-sweep!)
; --- Parameters with defaults and a *rest ------------------------------------
; (names defaults rest-name): names are strings in declaration order, required
; first; defaults is ((sym . EXPR) ...) for the optional tail; rest-name is the
; *name string or nil.
; (names defaults rest-name kw-name kwonly): names are strings in declaration
; order, required first; defaults is ((sym . EXPR) ...) for the optional tail;
; rest-name is the *name string or nil; kw-name is the **name or nil; kwonly is
; ((name . EXPR-or-nil) ...) for the parameters after a bare `*` or a `*rest`,
; which a call can only pass by keyword.
;
; An annotation (`x: int`, `-> dict` on the def) is parsed and dropped; it has
; no effect on a call in Python either.
(def %py-params-of
  (fn (_ toks)
    (def go
      (fn (self parts names dflts rest-name kw-name kwonly kw?)
        (if (null? parts)
          (%py-params-done (python-reverse names) (python-reverse dflts) rest-name kw-name
            (python-reverse kwonly) kw?)
          (let ((p (first parts)))
            (let ((t (first p)))
              (match
                ((not (null? kw-name))
                  (Err raise (lit syntax)
                    "arguments cannot follow var-keyword argument" t))
                ; a second star: CPython names a *name, and not a bare *
                ((if kw? (%py-op-is? t "*") #f)
                  (Err raise (lit syntax)
                    (if (null? (rest p))
                      "invalid syntax"
                      "* argument may appear only once")
                    t))
                ((%py-op-is? t "**")
                  (let ((n (if (null? (rest p)) () (first (rest p)))))
                    (if (not (eq? (%py-label n) (lit tok-name)))
                      (Err raise (lit syntax) "expected a name after **" t)
                      (self (rest parts) names dflts rest-name (%py-val n) kwonly kw?))))
                ((%py-op-is? t "*")
                  (if (null? (rest p))
                    (self (rest parts) names dflts rest-name kw-name kwonly #t)
                    (let ((n (first (rest p))))
                      (if (not (eq? (%py-label n) (lit tok-name)))
                        (Err raise (lit syntax) "expected a name after *" t)
                        (self (rest parts) names dflts (%py-val n) kw-name kwonly #t)))))
                ((not (eq? (%py-label t) (lit tok-name)))
                  (Err raise (lit syntax) "expected a parameter name" t))
                (kw?
                  (self (rest parts) names dflts rest-name kw-name
                    (pair (pair (%py-val t) (%py-param-default (rest p) t)) kwonly) kw?))
                (#t
                  (let ((d (%py-param-default (rest p) t)))
                    (if (null? d)
                      (if (null? dflts)
                        (self (rest parts) (pair (%py-val t) names) dflts rest-name kw-name kwonly kw?)
                        (Err raise (lit syntax)
                          "parameter without a default follows parameter with a default"
                          t))
                      (self (rest parts) (pair (%py-val t) names)
                        (pair (pair (%py-name->sym (%py-val t)) (first d)) dflts)
                        rest-name kw-name kwonly kw?))))))))))
    (go (%py-comma-split toks () ()) () () () () () #f)))

; The parsed list, once CPython's rules for its whole signature hold: a bare `*`
; has a keyword-only parameter after it, and no name appears twice.
(def %py-params-done
  (fn (_ names dflts rest-name kw-name kwonly star?)
    (%seq
      (if (if star? (if (null? rest-name) (null? kwonly) #f) #f)
        (Err raise (lit syntax) "named arguments must follow bare *" ())
        (%py-no-duplicate-param (%py-param-strs names rest-name kw-name kwonly)))
      (list names dflts rest-name kw-name kwonly))))
; every name a parameter list binds, as text
(def %py-param-strs
  (fn (_ names rest-name kw-name kwonly)
    (%py-append names
      (%py-append (if (null? rest-name) () (list rest-name))
        (%py-append (if (null? kw-name) () (list kw-name))
          (%py-kwo-names kwonly ()))))))
(def %py-no-duplicate-param
  (fn (self ns)
    (match
      ((null? ns) ())
      ((%py-str-seen? (first ns) (rest ns))
        (Err raise (lit syntax)
          (Str8 append "duplicate argument '"
            (Str8 append (first ns) "' in function definition"))
          ()))
      (#t (self (rest ns))))))

; The default after a parameter name as a one-element list, or nil when there
; is none -- a list, because a default of None is the form () and would
; otherwise read as no default.  An annotation sits between the name and any
; `=` and holds no `=` of its own at this level, so it ends at the first one.
(def %py-param-default
  (fn (_ toks t)
    (match
      ((null? toks) ())
      ((%py-op-is? (first toks) "=") (list (%py-plain-expr-of (rest toks))))
      ((%py-op-is? (first toks) ":") (%py-param-default (%py-skip-to-eq (rest toks)) t))
      (#t (Err raise (lit syntax) "expected , or = after a parameter name" t)))))
(def %py-skip-to-eq
  (fn (self toks)
    (if (null? toks) ()
      (if (%py-op-is? (first toks) "=") toks (self (rest toks))))))

; A DEFAULT IS EVALUATED ONCE, AT def TIME, into a let around the fn --
; Python's rule, and the one the mutable-default idiom depends on.  The fn
; takes the required parameters fixed and everything after them as a dotted
; %py-more tail, which a prelude unpacks: each optional through python-opt (a
; missing or python-dflt slot takes the default), the rest as a tuple of what is
; left.  A keyword call (python/runtime.x %py-kwcall) arranges its arguments
; into that same positional signature, so the callee never sees a keyword.
; The names the defaults are bound to, positional and keyword-only together.
; 32 covers the standard library's widest signatures (TextWrapper takes 12).
(def %py-dflt-syms
  (list (lit %py-d0) (lit %py-d1) (lit %py-d2) (lit %py-d3)
        (lit %py-d4) (lit %py-d5) (lit %py-d6) (lit %py-d7)
        (lit %py-d8) (lit %py-d9) (lit %py-d10) (lit %py-d11)
        (lit %py-d12) (lit %py-d13) (lit %py-d14) (lit %py-d15)
        (lit %py-d16) (lit %py-d17) (lit %py-d18) (lit %py-d19)
        (lit %py-d20) (lit %py-d21) (lit %py-d22) (lit %py-d23)
        (lit %py-d24) (lit %py-d25) (lit %py-d26) (lit %py-d27)
        (lit %py-d28) (lit %py-d29) (lit %py-d30) (lit %py-d31)))
(def %py-dflt-sym
  (fn (_ i)
    (if (>= i 32)
      (Err raise (lit syntax) "at most 32 default parameters are supported" ())
      (List ref i %py-dflt-syms))))
(def %py-dflt-lets
  (fn (self dflts i)
    (if (null? dflts) ()
      (pair (list (%py-dflt-sym i) (rest (first dflts)))
        (self (rest dflts) (+ i 1))))))

; The kw-only entries that carry a default, as (sym . EXPR) rows like dflts;
; they take the %py-dN symbols after the positional defaults.
(def %py-kwo-dflts
  (fn (self kwonly acc)
    (if (null? kwonly) (python-reverse acc)
      (self (rest kwonly)
        (if (null? (rest (first kwonly))) acc
          (pair (pair (%py-name->sym (first (first kwonly))) (first (rest (first kwonly)))) acc))))))
; the kw-only entries with no default among them
(def %py-kwo-bare
  (fn (self kwonly acc)
    (if (null? kwonly) (python-reverse acc)
      (self (rest kwonly) (pair (list (first (first kwonly))) acc)))))
(def %py-kwo-names
  (fn (self kwonly acc)
    (if (null? kwonly) (python-reverse acc)
      (self (rest kwonly) (pair (first (first kwonly)) acc)))))
; the kw-only names a call must supply: the entries without a default
(def %py-kwo-required
  (fn (self kwonly acc)
    (if (null? kwonly) (python-reverse acc)
      (self (rest kwonly)
        (if (null? (rest (first kwonly))) (pair (first (first kwonly)) acc) acc)))))

; `-> EXPR` between a def's parameter list and its colon is dropped.  The
; annotation is an expression, so the first `:` at this level ends it.
(def %py-skip-annotation
  (fn (self toks)
    (if (if (null? toks) #f (%py-op-is? (first toks) "->"))
      (%py-skip-to-colon (rest toks))
      toks)))
(def %py-skip-to-colon
  (fn (self toks)
    (if (null? toks) ()
      (if (%py-op-is? (first toks) ":") toks (self (rest toks))))))

; The prelude a def or a lambda binds its parameters with, as a function of
; the innermost form.  The arguments are the %py-more list.  Keyword-only
; names and **kwargs are read from the box at its end first; the box is then
; dropped and the positional names bind from what is left.  A missing required
; name and an extra positional argument are TypeErrors raised here, because x
; binds a missing fixed parameter to nil and ignores an extra argument.
(def %py-fn-prelude
  (fn (_ fname names dflts rest-sym kw-sym kwonly nreq)
    (def kwo-req (%py-kwo-required kwonly ()))
    (def kwo-lets (%py-kwo-lets kwonly (python-length dflts) ()))
    (def req-lets (%py-req-lets names 0 nreq ()))
    (def opt-lets (%py-opt-lets dflts nreq 0 rest-sym))
    (def checks
      (fn (_ inner)
        (list (lit %seq)
          (list (lit %py-need!) fname (lit %py-more) (pair (lit list) (python-take nreq names)))
          (if (null? rest-sym)
            (list (lit %seq)
              (list (lit %py-arity!) fname (lit %py-more) nreq (python-length dflts))
              inner)
            inner))))
    (def positional
      (fn (_ inner) (list (lit let) (%py-append req-lets opt-lets) inner)))
    (def unboxed
      (fn (_ inner)
        (if (if (null? kw-sym) (null? kwonly) #f)
          inner
          (list (lit let)
            (list (list (lit %py-more) (list (lit %py-args-strip-kw) (lit %py-more))))
            inner))))
    (def with-kw
      (fn (_ inner)
        (if (null? kw-sym)
          inner
          (list (lit let)
            (list (list kw-sym
                    (list (lit %py-kwargs-minus) (list (lit %py-kwargs-of) (lit %py-more))
                      (pair (lit list) (%py-kwo-names kwonly ())))))
            inner))))
    (def with-kwo
      (fn (_ inner)
        (if (null? kwonly)
          inner
          (list (lit %seq)
            (list (lit %py-kw-req!) fname (lit %py-more) (pair (lit list) kwo-req))
            (list (lit let) kwo-lets inner)))))
    (fn (_ inner) (checks (with-kwo (with-kw (unboxed (positional inner))))))))

; (p0 (List ref 0 %py-more)) ... for the required names
(def %py-req-lets
  (fn (self names i n acc)
    (if (>= i n) (python-reverse acc)
      (self (rest names) (+ i 1) n
        (pair (list (%py-name->sym (first names)) (list (lit List) (lit ref) i (lit %py-more))) acc)))))
; (b (%py-kwonly %py-more "b" DEFAULT)) for each kw-only name; a required one
; has been checked already, so its default is never read.
(def %py-kwo-lets
  (fn (self kwonly i acc)
    (if (null? kwonly) (python-reverse acc)
      (let ((e (first kwonly)))
        (if (null? (rest e))
          (self (rest kwonly) i
            (pair (list (%py-name->sym (first e)) (list (lit %py-kwonly) (lit %py-more) (first e) ())) acc))
          (self (rest kwonly) (+ i 1)
            (pair (list (%py-name->sym (first e))
                    (list (lit %py-kwonly) (lit %py-more) (first e) (%py-dflt-sym i)))
              acc)))))))
; i is the argument's position in the tail; j is the default's index among
; the defaults, which names its %py-dN symbol.
(def %py-opt-lets
  (fn (self dflts i j rest-sym)
    (if (null? dflts)
      (if (null? rest-sym) ()
        (list (list rest-sym
                (list (lit python-tuple-of-list) (list (lit python-drop) (lit %py-more) i)))))
      (pair (list (first (first dflts)) (list (lit python-opt) (lit %py-more) i (%py-dflt-sym j)))
        (self (rest dflts) (+ i 1) (+ j 1) rest-sym)))))
(def %py-strs->syms
  (fn (self names)
    (if (null? names) () (pair (%py-name->sym (first names)) (self (rest names))))))

(python-sweep!)
(def %py-except-clause
  (fn (_ toks)
    ; positioned just after the `except` keyword
    (if (%py-op-is? (if (null? toks) () (first toks)) ":")
      ; a bare `except:` catches everything
      (let ((b (%py-block toks)))
        (pair (list () () (first b)) (rest b)))
      ; `except EXPR:` -- an exception class, or a tuple of them, decided when
      ; an exception arrives (%py-exc-match); anything else is Python's
      ; TypeError then
      (let ((e (%py-test toks)))
        (%py-except-tail
          (list (lit %py-exc-match) (lit %py-exc) (first e))
          (rest e))))))

(def %py-except-clauses ())
(set! %py-except-clauses
  (fn (self toks acc)
    (let ((t (%py-skip-nl toks)))
      (if (not (%py-kw? (if (null? t) () (first t)) "except"))
        (pair (python-reverse acc) t)
        (let ((r (%py-except-clause (rest t))))
          (self (rest r) (pair (first r) acc)))))))

; An except clause's handler runs as the exception being handled, with its
; traceback taken where it was caught (python/runtime-flow.x, %py-handling):
; the frame it is in is the one being parsed.
(def %py-frame-name (pair () ()))
(def %py-parse-file (pair () ()))

; WHAT A FUNCTION'S __code__ TELLS OF ITS BODY, gathered while the body
; parses: the line of each statement, the literals it names and the names it
; reads that are not its own -- for co_lines(), co_consts and co_names
; (python/runtime-flow.x, %py-code-attr).  Nil outside a def or lambda; a
; nested one gathers its own, and the outer one's resumes after it.
(def %py-co (pair () ()))
(def %py-co-open (fn (_) (list (pair () ()) (pair () ()) (pair () ()))))
(def %py-co-push!
  (fn (_ k v)
    ((fn (_ c)
        (match
          ((eq? c ()) ())
          (#t ((fn (_ cell) (%set-first! cell (pair v (first cell)))) (List ref k c)))))
      (first %py-co))))
; A str literal's value, for co_consts; an f-string is no constant
(def %py-co-text!
  (fn (_ ts)
    (if (if (null? (first %py-co)) #t (%py-any-fstring? ts)) ()
      (%py-co-push! 1 (python-str-new (%ps-decode (%py-text-join ts ()) ()))))))
; A name read in a def body that is none of its own nor of the defs around
; it: a global or a builtin, as co_names lists them
(def %py-co-name!
  (fn (_ s)
    (match
      ((match ((eq? (first %py-co) ()) #t) (#t (eq? (first %py-fn-depth) 0))) ())
      (#t ((fn (_ sym)
              (match
                ((match
                   ((%py-seen? sym (first %py-scope-syms)) #t)
                   (#t (%py-seen? sym (first %py-free-names)))) ())
                (#t (%py-co-push! 2 s))))
            (%py-name->sym s))))))
; The record's tail: (FIRSTLINE LINES CONSTS NAMES), each list in order, the
; consts and names once each
(def %py-co-close
  (fn (_ c line)
    (list line (python-reverse (first (List ref 0 c)))
      (%py-co-once (python-reverse (first (List ref 1 c))) () %py-co-same?)
      (%py-co-once (python-reverse (first (List ref 2 c))) () (fn (_ a b) (Str8 =? a b))))))
(def %py-co-has?
  (fn (self l v same?)
    (match ((eq? l ()) #f) ((same? (first l) v) #t) (#t (self (rest l) v same?)))))
(def %py-co-once
  (fn (self l acc same?)
    (if (null? l) (python-reverse acc)
      (self (rest l) (if (%py-co-has? acc (first l) same?) acc (pair (first l) acc)) same?))))
; 1 and 1.0 are two constants, as 1 and True are: the same type, and equal
(def %py-co-same?
  (fn (_ a b)
    (if (eq? (python-type-of a) (python-type-of b)) (%py-truthy (python-eq a b)) #f)))
(def %py-frame-name-now
  (fn (_) (if (null? (first %py-frame-name)) "<module>" (first %py-frame-name))))
(def %py-parse-file-now
  (fn (_) (if (null? (first %py-parse-file)) "<string>" (first %py-parse-file))))
; Parse SRC as the file FILE, for the traceback's entries.
(def python-parse-as
  (fn (_ file src)
    (let ((was (first %py-parse-file)))
      (%seq (%set-first! %py-parse-file file)
        (let ((r (guard (e (%seq (%set-first! %py-parse-file was) (error e))) (python-parse src))))
          (%seq (%set-first! %py-parse-file was) r))))))
(def %py-handling-form
  (fn (_ chain)
    (list (lit %py-handling) (lit %py-exc) (%py-frame-name-now) (%py-parse-file-now)
      (list (lit fn) (list (lit _)) chain))))
(def %py-except-chain ())
(set! %py-except-chain
  (fn (self clauses)
    (if (null? clauses)
      ; NOTHING MATCHED, SO RE-RAISE.  A guard catches everything x can raise;
      ; without this an `except ValueError` would also swallow a KeyError.
      (list (lit error) (lit %py-exc))
      (let ((c (first clauses)))
        (let ((matcher (first c))
              (var (first (rest c)))
              (body (first (rest (rest c)))))
          (let ((handler
                  (if (null? var)
                    body
                    ; `as NAME` binds the exception for the handler, and unbinds
                    ; it after -- however the handler is left, as Python does.
                    ; What it binds is an instance: an error this runtime
                    ; raised by label becomes one of the class it names, so
                    ; e.args reads as it would in Python.
                    (let ((sym (%py-name->sym var)))
                      (list (lit %seq)
                        (list (lit set!) sym (list (lit %py-exc-instance-now) (lit %py-exc)))
                        (%py-finally-form body
                          (list (lit set!) sym (lit %py-deleted)) #f))))))
            (if (null? matcher)
              handler
              (list (lit if) matcher handler (self (rest clauses))))))))))

; (BODY) for a finally clause, () for none: `finally: pass` has an empty body
; and is still a finally
(def %py-finally
  (fn (_ toks)
    (let ((t (%py-skip-nl toks)))
      (if (%py-kw? (if (null? t) () (first t)) "finally")
        (let ((b (%py-block (rest t))))
          (pair (list (first b)) (rest b)))
        (pair () t)))))

; try ... except ... else: the else body runs only when the try body
; finished without raising -- a flag the guarded body sets last.
(def %py-try-else
  (fn (_ toks)
    (let ((t (%py-skip-nl toks)))
      (if (%py-kw? (if (null? t) () (first t)) "else")
        (let ((b (%py-block (rest t))))
          (pair (first b) (rest b)))
        (pair () t)))))

; A bare `except:` catches everything, so a clause after it could never run:
; answers (clauses . rest) as %py-except-clauses gave it, or refuses.
(def %py-default-except-last
  (fn (_ r)
    (def check
      (fn (self cs)
        (match
          ((null? cs) ())
          ((null? (rest cs)) ())
          ((null? (first (first cs)))
            (Err raise (lit syntax) "default 'except:' must be last" ()))
          (#t (self (rest cs))))))
    (%seq (check (first r)) r)))

(def %py-try
  (fn (_ toks)
    ; positioned just after the `try` keyword
    (let ((b (%py-block toks)))
      (let ((cs (%py-default-except-last (%py-except-clauses (rest b) ()))))
       (let ((e (%py-try-else (rest cs))))
        (let ((f (%py-finally (rest e))))
          (if (if (null? (first cs)) (null? (first f)) #f)
            (Err raise (lit syntax) "try needs an except or a finally" ())
            (let ((guarded
                    (if (null? (first cs))
                      (first b)
                      (if (null? (first e))
                        (list (lit guard)
                          (list (lit %py-exc) (%py-handling-form (%py-except-chain (first cs))))
                          (first b))
                        (list (lit let) (list (list (lit %py-ok) (list (lit pair) #f ())))
                          (list (lit %seq)
                            (list (lit guard)
                              (list (lit %py-exc) (%py-handling-form (%py-except-chain (first cs))))
                              (list (lit %seq) (first b)
                                (list (lit %set-first!) (lit %py-ok) #t)))
                            (list (lit if) (list (lit first) (lit %py-ok)) (first e) ())))))))
              (pair
                (if (null? (first f)) guarded
                  (%py-finally-form guarded (first (first f)) #t))
                (rest f))))))))))

; A body with a finally.  The finally body is emitted once, as a thunk, and
; reached three ways: after the body when it finished, from a handler that
; then re-raises, and -- for a `return`, `break` or `continue` out of the
; body -- from the wind stack, which %py-escape walks before it jumps
; (python/runtime.x, "Unwinding on the way out").  The first two drop the
; entry before running the thunk, and a handler that re-raises does not
; leave the entry stranded.  The thunk runs at most once (%py-fin-done): a
; finally that raises, after the body or during a `return`, raises inside
; the guard around the body, and the handler must pass that exception on
; without running the finally a second time.  A try's finally and an except
; clause's `as` unbinding are both this pattern.
; Only a try's finally, where TELLS? is true, runs the program's code, and runs
; it with the exception passing through as the one being handled
; (python/runtime-flow.x, %py-passing).
(def %py-finally-form
  (fn (_ body fin tells?)
    (list (lit let) (list (list (lit %py-fin-done) (list (lit pair) #f ())))
     (list (lit let)
      (list (list (lit %py-fin-th)
        (list (lit fn) (list (lit _))
          (list (lit if) (list (lit first) (lit %py-fin-done)) ()
            (list (lit %seq) (list (lit %set-first!) (lit %py-fin-done) #t) fin)))))
      (list (lit let)
        (list (list (lit %py-fin-w) (list (lit %py-wind-push!) (lit %py-fin-th))))
        (list (lit guard)
          (list (lit %py-fin)
            (list (lit %seq) (list (lit %py-wind-drop!) (lit %py-fin-w))
              (if tells?
                (list (lit %py-passing) (lit %py-fin) (%py-frame-name-now) (%py-parse-file-now)
                  (list (lit fn) (list (lit _)) (list (lit %seq) (list (lit %py-fin-th)) #f)))
                (list (lit %seq) (list (lit %py-fin-th))
                  (list (lit error) (lit %py-fin))))))
          (list (lit %seq) body
            (list (lit %seq) (list (lit %py-wind-drop!) (lit %py-fin-w))
              (list (lit %py-fin-th))))))))))

; `assert EXPR` and `assert EXPR, MSG`: an AssertionError, with the message,
; when the expression is not true.
(def %py-assert-stmt
  (fn (_ toks)
    (let ((c (%py-test toks)))
      (let ((m (if (%py-op-is? (if (null? (rest c)) () (first (rest c))) ",")
                 (%py-test (rest (rest c)))
                 (pair () (rest c)))))
        (pair
          (list (lit if) (list (lit %py-truthy) (first c))
            ()
            (list (lit python-raise)
              (if (null? (first m))
                (list (lit %py-exc-AssertionError))
                (list (lit %py-exc-AssertionError) (first m)))))
          (rest m))))))

(def %py-raise-stmt
  (fn (_ toks)
    ; positioned just after the `raise` keyword
    (if (if (null? toks) #t (eq? (%py-label (first toks)) (lit tok-newline)))
      ; a bare `raise` raises again what the enclosing except caught, and is
      ; a RuntimeError outside one
      (pair (list (lit %py-reraise) (lit %py-exc)) toks)
      ; `raise EXPR`, and `raise EXPR from CAUSE`: an exception class
      ; instantiates, an instance of one (from `except X as e`, or
      ; `raise X(...)`) raises as itself, and anything else is Python's
      ; TypeError -- %py-raise-any and %py-raise-from decide, as the first
      ; does for a generator's throw().  A name is read as any name is, so an
      ; undefined one is NameError.
      (let ((e (%py-test toks)))
        (if (%py-kw? (if (null? (rest e)) () (first (rest e))) "from")
          (let ((c (%py-test (rest (rest e)))))
            (pair (list (lit %py-raise-from) (first e) (first c)) (rest c)))
          (pair (list (lit %py-raise-any) (first e)) (rest e)))))))

(python-sweep!)
; --- decorators --------------------------------------------------------------
;
; `@deco` before a def is a CALL: Python's rule is f = deco(f), applied bottom
; up, so @a @b def f leaves a(b(f)).  Nothing here needs to know which
; decorator it is -- staticmethod, classmethod and property are ordinary
; builtins that answer descriptors, and a user-written decorator is a function
; like any other.

(def %py-decos-of ())
(set! %py-decos-of
  ; answers (DECORATOR-EXPRS . TOKENS-AFTER), source order, at the def
  (fn (self toks acc)
    (let ((t (%py-skip-nl toks)))
      (if (if (null? t) #f (%py-op-is? (first t) "@"))
        (let ((d (%py-exprlist (rest t))))
          (self (rest d) (pair (first d) acc)))
        (pair (python-reverse acc) t)))))

(def %py-wrap-decos ())
(set! %py-wrap-decos
  ; (a b) over F is (a (b F)) -- the decorator nearest the def runs first
  (fn (self ds f)
    (if (null? ds) f (list (lit %py-call) (first ds) (self (rest ds) f)))))

(python-sweep!)
; --- class -------------------------------------------------------------------
;
; A class body runs in order into its namespace, %py-crows (%py-crow-put!):
; a `def` binds its function under the method's NAME STRING, since Python
; looks methods up by name at call time and the symbol is only how x would
; have bound it; a decorated def binds deco(fn); `NAME = value` binds the
; value; a nested `class` binds its class as a def binds its function; and a
; bare expression -- a docstring, a print -- is evaluated for
; its effect.  Those are the statements a class body takes here.  The body's
; own expressions read what it has bound so far (%py-class-level).

(def %py-class-methods-of ())
(set! %py-class-methods-of
  (fn (self toks acc)
    (let ((t (%py-async-strip (%py-skip-nl toks))))
      (match
        ((null? t) (pair (python-reverse acc) t))
        ; A DECORATED METHOD OR CLASS is the same entry with a call around its
        ; value: the decorators are collected, the def or class is parsed as it
        ; always was, and what is bound is deco(value) rather than value.
        ((%py-op-is? (first t) "@")
          (let ((ds (%py-decos-of t ())))
            (let ((t2 (%py-async-strip (rest ds))))
              (if (if (%py-kw? (if (null? t2) () (first t2)) "def") #f
                    (not (%py-kw? (if (null? t2) () (first t2)) "class")))
                (Err raise (lit syntax) "a decorator must be followed by a def or a class" ())
                (let ((r (%py-class-entry-of t2)))
                  (self (rest r)
                    (pair
                      (%py-class-bind (first (first r))
                        (%py-wrap-decos (first ds) (rest (first r))))
                      acc)))))))
        ((%py-kw? (first t) "pass") (self (rest t) acc))
        ; an annotated NAME (%py-annotations): its annotation, kept
        ((%py-kw? (first t) "%annotate")
          (let ((v (%py-exprlist (rest (rest t)))))
            (self (rest v)
              (pair (list (lit %py-ann-put!) (lit %py-crows) (%py-val (first (rest t))) (first v))
                acc))))
        ; a name the body declares nonlocal is the enclosing function's, and
        ; what the body binds to it goes there (%py-class-bind); the
        ; declaration itself compiles to nothing
        ((%py-kw? (first t) "nonlocal")
          (self (rest (%py-line-of (rest t) ())) acc))
        ((if (%py-kw? (first t) "def") #f (not (%py-kw? (first t) "class")))
          (if (if (eq? (%py-label (first t)) (lit tok-name))
                (%py-op-is? (if (null? (rest t)) () (first (rest t))) "=")
                #f)
            (let ((v (%py-exprlist (rest (rest t)))))
              (self (rest v) (pair (%py-class-bind (%py-val (first t)) (first v)) acc)))
            (let ((v (%py-exprlist t)))
              (self (rest v) (pair (first v) acc)))))
        (#t
          (let ((r (%py-class-entry-of t)))
            (self (rest r) (pair (%py-class-bind (first (first r)) (rest (first r))) acc))))))))

; A `def` or a `class` in a class body, T at its keyword: ((NAME . VALUE) .
; rest), the name as text and the form its statement would bind to it -- a
; nested class is a row of the namespace as a method is.
(def %py-class-entry-of
  (fn (_ t)
    (let ((nm (if (null? (rest t)) () (first (rest t))))
          (def? (%py-kw? (first t) "def")))
      (if (not (eq? (%py-label nm) (lit tok-name)))
        (Err raise (lit syntax)
          (if def? "expected a method name after def" "expected a class name after class") ())
        (let ((r (if def? (%py-def (rest t)) (%py-class-stmt (rest t)))))
          (pair (pair (%py-val nm) (first (rest (rest (first r))))) (rest r)))))))

(def %py-crow-form
  (fn (_ name form) (list (lit %py-crow-put!) (lit %py-crows) name form)))

; The names the class body being compiled declares nonlocal, as text.
(def %py-class-nonlocals (pair () ()))
; What a class body binds NAME to: a row of its namespace, or, for a name it
; declares nonlocal, the enclosing function's variable.
(def %py-class-bind
  (fn (_ name form)
    (if (%py-str-seen? name (first %py-class-nonlocals))
      (list (lit set!) (%py-name->sym name) form)
      (%py-crow-form name form))))
; The names a class body declares nonlocal at its own level, as text.
(def %py-class-nonlocal-names
  (fn (self toks acc)
    (match
      ((null? toks) acc)
      ((%py-kw? (first toks) "nonlocal")
        (let ((sp (%py-line-of (rest toks) ())))
          (self (rest sp) (%py-line-names (first sp) acc))))
      (#t (self (rest toks) acc)))))
; the names on a `nonlocal a, b` line, onto ACC
(def %py-line-names
  (fn (self toks acc)
    (match
      ((null? toks) acc)
      ((eq? (%py-label (first toks)) (lit tok-name))
        (self (rest toks) (pair (%py-val (first toks)) acc)))
      (#t (self (rest toks) acc)))))
; the strings of XS that are not in YS
(def %py-strs-minus
  (fn (self xs ys)
    (match
      ((null? xs) ())
      ((%py-str-seen? (first xs) ys) (self (rest xs) ys))
      (#t (pair (first xs) (self (rest xs) ys))))))

; The names a class body binds at its own level, as text: each `def NAME` and
; `class NAME`, decorated or not, and each `NAME =`.  A def's or a nested
; class's body is its own and skipped.
(def %py-class-level-names
  (fn (self toks acc)
    (match
      ((null? toks) acc)
      ((if (%py-kw? (first toks) "def") #t (%py-kw? (first toks) "class"))
        (let ((n (if (null? (rest toks)) () (first (rest toks)))))
          (self (%py-skip-def (rest toks) 0)
            (if (eq? (%py-label n) (lit tok-name)) (pair (%py-val n) acc) acc))))
      ((if (eq? (%py-label (first toks)) (lit tok-name))
           (%py-op-is? (if (null? (rest toks)) () (first (rest toks))) "=")
           #f)
        (self (rest toks) (pair (%py-val (first toks)) acc)))
      (#t (self (rest toks) acc)))))

; A class body's statements, compiled with its own names readable (%py-cread)
; and set back however the compile ends -- __module__ and __qualname__ among
; those names, since every body starts with them bound (%py-class-of).  What they read of a def
; around them is free to them (%py-own-names).  A name the body declares
; nonlocal is not one of its own.
(def %py-class-body-of
  (fn (_ toks)
    (def outer (first %py-class-level))
    (def outer-nl (first %py-class-nonlocals))
    (def nl (%py-class-nonlocal-names toks ()))
    (%set-first! %py-class-nonlocals nl)
    (%set-first! %py-class-level (%py-strs-minus (%py-class-level-names toks (list "__module__" "__qualname__")) nl))
    (def r (guard (e (%seq (%set-first! %py-class-level outer)
                       (%seq (%set-first! %py-class-nonlocals outer-nl) (error e))))
             (%py-names-as () (%py-append (first %py-own-names) (first %py-free-names))
               (first %py-bound-now)
               (fn (_) (%py-class-methods-of toks ())))))
    (%seq (%set-first! %py-class-level outer)
      (%seq (%set-first! %py-class-nonlocals outer-nl) (first r)))))

(def %py-class-block
  (fn (_ toks)
    (if (not (%py-op-is? (if (null? toks) () (first toks)) ":"))
      (Err raise (lit syntax) "expected : after a class header" ())
      ; `class A: pass` on the header line is a body too
      (if (if (null? (rest toks)) #f
            (if (eq? (%py-label (first (rest toks))) (lit tok-newline)) #f
              (not (%py-block? (first (rest toks))))))
        (let ((sp (%py-line-of (rest toks) ())))
          (pair (%py-class-body-of (first sp)) (rest sp)))
      (let ((t (%py-skip-nl (rest toks))))
        (if (not (%py-block? (if (null? t) () (first t))))
          (Err raise (lit syntax) "expected an indented class body" ())
          (pair (%py-class-body-of (%py-block-toks (first t))) (rest t))))))))

; The body of every class header, whatever spelled its base: bind the current
; class (so `super()` inside a method knows where it stands), parse the block,
; and emit the one (set! NAME ...) of what __build_class__ answers for it
; (python/runtime-flow.x, %py-class-build): the bases and the header's
; keywords, evaluated first, and the body as a function of them, which fills
; the namespace as it runs and hands it to %py-class-finish, where the
; metaclass makes the class.
(def %py-class-of
  (fn (_ n toks base kws)
    (let ((outer (first %py-current-class))
          (outer-qual (first %py-qual-prefix))
          (qual (Str8 append (first %py-qual-prefix) (%py-val n))))
      (%set-first! %py-current-class (%py-name->sym (%py-val n)))
      (%set-first! %py-qual-prefix (Str8 append qual "."))
      (let ((r (%py-class-block toks)))
        (%set-first! %py-current-class outer)
        (%set-first! %py-qual-prefix outer-qual)
        ; the name is bound for the statements after this one
        (%py-bound! (list (%py-name->sym (%py-val n))))
        (pair
          (list (lit set!) (%py-name->sym (%py-val n))
            (list (lit %py-class-build) (lit %py-build-class) (%py-val n) base kws
              (list (lit fn) (list (lit _) (lit %py-bases) (lit %py-ckws))
                ; THE BODY STARTS WITH __module__ AND __qualname__ BOUND, as
                ; CPython's does: the __name__ of the module the statement
                ; runs in, and the path of class and def statements down to
                ; this one.  The body may read or rebind either.  The prompt
                ; names no module: __main__.  The rows are newest first.
                (list (lit let)
                  (list (list (lit %py-crows)
                    (list (lit pair)
                      (list (lit list)
                        (list (lit pair) "__qualname__" (list (lit python-str-of-x) qual))
                        (list (lit pair) "__module__"
                          (list (lit guard) (list (lit _) (list (lit python-str-of-x) "__main__"))
                            (lit py-__name__))))
                      ())))
                  (list (lit %seq)
                    (pair (lit do) (%py-append (first r) (list ())))
                    (list (lit %py-class-finish) (%py-val n) (lit %py-bases)
                      (list (lit python-reverse) (list (lit first) (lit %py-crows)))
                      (lit %py-ckws)))))))
          (rest r))))))

(def %py-class-stmt
  (fn (_ toks)
    ; positioned just after the `class` keyword
    (let ((n (if (null? toks) () (first toks))))
      (if (not (eq? (%py-label n) (lit tok-name)))
        (Err raise (lit syntax) "expected a class name after class" ())
        (let ((after (rest toks)))
          (if (%py-group? (if (null? after) () (first after)) "(")
            ; EVERY base, as expressions: `class Sub(A, B)` is ordinary Python,
            ; and reading the group the way a call's arguments are read means a
            ; base can be any expression -- which is what Python says too.  One
            ; that turns out not to be a class is caught at %py-mkclass, where
            ; the message can say so.
            ;
            ; `class C():` IS `class C:` -- empty parens are legal Python and
            ; the corpus writes them; the base is object either way, filled in
            ; when the class is made (python/runtime-flow.x, %py-class-build),
            ; since __build_class__ is given the bases as written.
            ;
            ; NAME=VALUE in the header is a keyword -- metaclass=, or one for
            ; __init_subclass__ -- and `**d` spreads a dict of them, as in a
            ; call; the rest are the bases.
            (let ((parts (%py-comma-split (%py-group-of (first after)) () ())))
              (%py-class-of n (rest after)
                (pair (lit list) (%py-class-base-exprs parts))
                (%py-class-kw-form parts)))
            (%py-class-of n after (list (lit list)) (list (lit list)))))))))

(def %py-class-base-exprs
  (fn (self parts)
    (match
      ((null? parts) ())
      ((%py-kw-part? (first parts)) (self (rest parts)))
      ((%py-kwspread-part? (first parts)) (self (rest parts)))
      (#t (pair (%py-expr-of (first parts)) (self (rest parts)))))))
; the header's keywords as one form: (list (pair "name" value) ...), with any
; `**d` merged on as a call merges it
(def %py-class-kw-form
  (fn (_ parts)
    (def kws
      (fn (self ps)
        (match
          ((null? ps) ())
          ((%py-kw-part? (first ps))
            (pair (list (lit pair) (%py-val (first (first ps)))
                    (%py-plain-expr-of (rest (rest (first ps)))))
              (self (rest ps))))
          (#t (self (rest ps))))))
    (def spreads
      (fn (self ps)
        (match
          ((null? ps) ())
          ((%py-kwspread-part? (first ps))
            (pair (%py-expr-of (rest (first ps))) (self (rest ps))))
          (#t (self (rest ps))))))
    (let ((ks (kws parts)) (ss (spreads parts)))
      (if (null? ss)
        (pair (lit list) ks)
        (list (lit %py-kw-spread) (pair (lit list) ks) (pair (lit list) ss))))))

(python-sweep!)
; --- assignment targets ------------------------------------------------------
;
; What stands before an `=`: a name, a subscript, an attribute, or a list of
; targets -- `a, b`, `(a, (b, c))`, `[x, *rest]` -- read from the tokens, since
; `*rest` is not an expression.  A statement is an assignment when its tokens
; begin with a target list and an `=`; `a = b = v` has two, and the value's own
; tokens are the expression parser's.  The same reader serves `del`, and the
; scans that hoist the names a target list binds.

; what the skips below answer when the tokens do not begin with a target
(def %py-no-target (list (lit %py-no-target)))

(def %py-postfix-next?
  (fn (_ ts)
    (if (null? ts) #f
      (match
        ((%py-group? (first ts) "[") #t)
        ((%py-group? (first ts) "(") #t)
        (#t (%py-op-is? (first ts) "."))))))
; past `.NAME`, `[...]` and `(...)`
(def %py-postfix-skip
  (fn (self ts)
    (match
      ((eq? ts ()) ts)
      ((%py-group? (first ts) "[") (self (rest ts)))
      ((%py-group? (first ts) "(") (self (rest ts)))
      ((match
         ((%py-op-is? (first ts) ".") (match ((eq? (rest ts) ()) #f) (#t (eq? (%py-label (first (rest ts))) (lit tok-name)))))
         (#t #f))
        (self (rest (rest ts))))
      (#t ts))))

; The tokens after one target at the head of ts: `*` and a target, a name and
; its postfixes, a ( ) or [ ] of targets, or a group with postfixes after it.
(def %py-target-skip
  (fn (self ts)
    (match
      ((eq? ts ()) %py-no-target)
      (#t ((fn (_ t)
              (match
          ((%py-op-is? t "*") (self (rest ts)))
          ((eq? (%py-label t) (lit tok-name)) (%py-postfix-skip (rest ts)))
          ((match ((%py-group? t "(") #t) (#t (%py-group? t "[")))
            (match
              ((%py-postfix-next? (rest ts)) (%py-postfix-skip (rest ts)))
              ((%py-targets-exact? (%py-group-of t)) (rest ts))
              (#t %py-no-target)))
          (#t %py-no-target)))
            (first ts))))))
; past a target list: targets between commas, and a trailing comma
(def %py-targets-skip
  (fn (self ts)
    ((fn (_ r)
        (match
        ((same? r %py-no-target) r)
        ((%py-op-is? (match ((eq? r ()) ()) (#t (first r))) ",")
          (match ((%py-target-start? (rest r)) (self (rest r))) (#t (rest r))))
        (#t r)))
      (%py-target-skip ts))))
(def %py-target-start?
  (fn (_ ts)
    (if (null? ts) #f
      (match
        ((%py-op-is? (first ts) "*") #t)
        ((eq? (%py-label (first ts)) (lit tok-name)) #t)
        ((%py-group? (first ts) "(") #t)
        (#t (%py-group? (first ts) "["))))))
; the whole of ts is a target list, or nothing
(def %py-targets-exact?
  (fn (_ ts)
    (if (null? ts) #t
      (let ((r (%py-targets-skip ts)))
        (if (same? r %py-no-target) #f (null? r))))))

; (target-tokens . tokens-after-the-=) when toks begin `target-list =`, else ()
(def %py-assign-split
  (fn (_ toks)
    ((fn (_ r)
        (match
          ((match
             ((same? r %py-no-target) #f)
             (#t (%py-op-is? (match ((eq? r ()) ()) (#t (first r))) "="))) (pair (%py-before toks r) (rest r)))
          (#t ())))
      (%py-targets-skip toks))))
; the tokens of toks ahead of its tail r
(def %py-before
  (fn (self toks r)
    (match ((same? toks r) ()) (#t (pair (first toks) (self (rest toks) r))))))

; The names a target list binds, from its tokens, onto acc: a name standing
; alone, in any ( ) or [ ] of targets, starred or not.  A name with a postfix
; after it is subscripted, called or has an attribute taken, and binds nothing.
(def %py-target-names
  (fn (self ts acc)
    (if (null? ts) acc
      (let ((t (first ts)))
        (match
          ((eq? (%py-label t) (lit tok-name))
            (if (%py-postfix-next? (rest ts))
              (self (%py-postfix-skip (rest ts)) acc)
              (self (rest ts) (pair (%py-val t) acc))))
          ((if (%py-group? t "(") #t (%py-group? t "["))
            (if (%py-postfix-next? (rest ts))
              (self (%py-postfix-skip (rest ts)) acc)
              (self (rest ts) (self (%py-group-of t) acc))))
          (#t (self (rest ts) acc)))))))

; A target list's tree, from its tokens: (name "x"), (one FORM) for a
; subscript, slice or attribute, (seq NODES) for a list of targets, and
; (star NODE).  A top-level comma, a ( ) holding one, and any [ ] make a seq;
; `(a)` is the target a.
(def %py-target-tree
  (fn (_ toks)
    (if (%py-has-comma? toks)
      (list (lit seq) (%py-target-nodes (%py-comma-split toks () ())))
      (%py-target-node toks))))
(def %py-target-nodes
  (fn (self parts)
    (if (null? parts) () (pair (%py-target-node (first parts)) (self (rest parts))))))
; An assignment's tokens were read as a target list before they get here; a
; `del` line's were not, so `del *` and `del a b` are refused here.
(def %py-target-node
  (fn (self ts)
    (if (null? ts) (Err raise (lit syntax) "invalid syntax" ())
      (let ((t (first ts)))
        (match
          ((%py-op-is? t "*") (list (lit star) (self (rest ts))))
          ((if (null? (rest ts)) (eq? (%py-label t) (lit tok-name)) #f)
            (list (lit name) (%py-val t)))
          ((if (null? (rest ts)) (%py-group? t "(") #f)
            (let ((es (%py-group-of t)))
              (if (if (null? es) #t (%py-has-comma? es))
                (list (lit seq) (%py-target-nodes (%py-comma-split es () ())))
                (self es))))
          ((if (null? (rest ts)) (%py-group? t "[") #f)
            (list (lit seq)
              (%py-target-nodes (%py-comma-split (%py-group-of t) () ()))))
          (#t
            (let ((r (%py-postfix ts)))
              (if (null? (rest r))
                (list (lit one) (first r))
                (Err raise (lit syntax) "invalid syntax" ())))))))))

; The symbol a target name binds.  True, False, None and __debug__ read as
; values (python-builtins), and a value cannot be bound or deleted.
(def %py-target-sym
  (fn (_ s verb)
    (let ((sym (%py-name->sym s)))
      (if (symbol? sym) sym
        (Err raise (lit syntax)
          (Str8 append "cannot " (Str8 append verb (Str8 append " " s))) ())))))

; The form that stores v into a target tree.  A seq unpacks v once and stores
; each element in turn, a star taking a list of what the others leave.
(def %py-assign
  (fn (self node v)
    (match
      ((eq? (first node) (lit name))
        (list (lit set!) (%py-target-sym (first (rest node)) "assign to") v))
      ((eq? (first node) (lit one)) (%py-store (first (rest node)) v))
      ((eq? (first node) (lit star))
        (Err raise (lit syntax)
          "starred assignment target must be in a list or tuple" ()))
      (#t
        (let ((nodes (first (rest node))))
          (let ((n (%py-count nodes)) (k (%py-star-at nodes 0 ())))
            (list (lit let)
              (list (list (lit %py-unpacked)
                      (if (null? k)
                        (list (lit %py-unpack) v n)
                        (list (lit %py-unpack-star) v k (- n (+ k 1))))))
              (pair (lit do) (%py-assign-elems nodes 0 ())))))))))
; the position of the one starred node, or (); two are refused
(def %py-star-at
  (fn (self nodes i k)
    (match
      ((null? nodes) k)
      ((not (eq? (first (first nodes)) (lit star))) (self (rest nodes) (+ i 1) k))
      ((null? k) (self (rest nodes) (+ i 1) i))
      (#t (Err raise (lit syntax) "multiple starred expressions in assignment" ())))))
(def %py-assign-elems
  (fn (self nodes i acc)
    (if (null? nodes)
      (if (null? acc) (list ()) (python-reverse acc))
      (self (rest nodes) (+ i 1)
        (pair
          (%py-assign (%py-unstar (first nodes))
            (list (lit List) (lit ref) i (lit %py-unpacked)))
          acc)))))
; a starred node's target; any other node is its own
(def %py-unstar
  (fn (_ node) (if (eq? (first node) (lit star)) (first (rest node)) node)))

; `t = v`, `t1 = t2 = v`: the value once, then each target left to right
(def %py-assign-stmt
  (fn (_ toks)
    (def targets
      (fn (self ts acc)
        (let ((s (%py-assign-split ts)))
          (if (null? s)
            (pair (python-reverse acc) ts)
            (self (rest s) (pair (%py-target-tree (first s)) acc))))))
    (let ((tv (targets toks ())))
      (let ((v (%py-exprlist (rest tv))))
        ; the names are bound for the statements after this one
        (%py-bound! (%py-trees-syms (first tv) ()))
        (pair
          (if (null? (rest (first tv)))
            (%py-assign (first (first tv)) (first v))
            (list (lit let) (list (list (lit %py-assigned) (first v)))
              (pair (lit do) (%py-assign-each (first tv)))))
          (rest v))))))
(def %py-assign-each
  (fn (self nodes)
    (if (null? nodes) ()
      (pair (%py-assign (first nodes) (lit %py-assigned)) (self (rest nodes))))))
; The names a list of target trees binds, as symbols, onto acc.  A star's
; target is the one node after the label.
(def %py-trees-syms
  (fn (self nodes acc)
    (if (null? nodes) acc
      (let ((node (first nodes)))
        (self (rest nodes)
          (match
            ((eq? (first node) (lit name)) (pair (%py-name->sym (first (rest node))) acc))
            ((eq? (first node) (lit star)) (self (rest node) acc))
            ((eq? (first node) (lit seq)) (self (first (rest node)) acc))
            (#t acc)))))))

; `del` takes a target list too: each name unbound, each subscript, slice and
; attribute deleted from, and a seq's targets one by one.
(def %py-delete
  (fn (self node)
    (match
      ; the name is read first, so deleting one that is already gone is the
      ; error reading it is; a set! still, which the REPL does not echo
      ((eq? (first node) (lit name))
        (let ((s (first (rest node))))
          (let ((sym (%py-target-sym s "delete")))
            (list (lit set!) sym
              (list (lit %seq) (%py-name-read-outer s) (lit %py-deleted))))))
      ((eq? (first node) (lit star))
        (Err raise (lit syntax) "cannot delete starred" ()))
      ((eq? (first node) (lit seq))
        (pair (lit do) (pair () (%py-delete-each (first (rest node))))))
      (#t (%py-del-form (first (rest node)))))))
(def %py-delete-each
  (fn (self nodes)
    (if (null? nodes) () (pair (%py-delete (first nodes)) (self (rest nodes))))))
(def %py-del-form
  (fn (_ tgt)
    (match
      ((not (pair? tgt)) (Err raise (lit syntax) "cannot delete this target" ()))
      ((eq? (first tgt) (lit %py-index)) (pair (lit %py-delindex) (rest tgt)))
      ((eq? (first tgt) (lit %py-slice)) (pair (lit %py-delslice) (rest tgt)))
      ; `del obj.attr`: the attribute node carries exactly %py-delattr's two
      ; arguments
      ((eq? (first tgt) (lit %py-getattr)) (pair (lit %py-delattr) (rest tgt)))
      (#t (Err raise (lit syntax) "cannot delete this target" ())))))

(python-sweep!)
(def %py-unpack-sets
  (fn (self syms i acc)
    (if (null? syms)
      (python-reverse acc)
      (self (rest syms) (+ i 1)
        (pair
          (list (lit set!) (first syms)
            (list (lit List) (lit ref) i (lit %py-unpacked)))
          acc)))))

(def %py-store
  (fn (_ target value)
    (if (pair? target)
      (match
        ((eq? (first target) (lit %py-index))
          (list (lit %py-setindex) (first (rest target))
                (first (rest (rest target))) value))
        ; `self.x = 1` is how a Python object gets its fields at all, so an
        ; attribute is an assignable target exactly as a subscript is.
        ((eq? (first target) (lit %py-getattr))
          (list (lit %py-setattr) (first (rest target))
                (first (rest (rest target))) value))
        ; `l[1:3] = xs` replaces that span, and may change the length
        ((eq? (first target) (lit %py-slice))
          (pair (lit %py-setslice) (%py-append (rest target) (list value))))
        ; a name that may be unbound reads through a check
        ; (%py-name-read-outer); assigning to it binds the name the check was
        ; wrapped around
        ((%py-checked-read? target)
          (list (lit set!) (List ref 2 target) value))
        (#t (Err raise (lit syntax) "cannot assign to this target" ())))
      ; a name, or a literal the expression parser answered as itself:
      ; `1 = 2` would be (set! 1 2), which the engine does not survive
      (if (symbol? target)
        (list (lit set!) target value)
        (Err raise (lit syntax) "cannot assign to literal" ())))))

(def %py-else
  (fn (_ toks)
    (let ((t (%py-skip-nl toks)))
      (match
        ((%py-kw? (if (null? t) () (first t)) "else")
          (let ((b (%py-block (rest t))))
            (pair (first b) (rest b))))
        ((%py-kw? (if (null? t) () (first t)) "elif") (%py-if-chain (rest t)))
        ; none: the test may have been false, which binds nothing
        (#t (%seq (%set-first! %py-block-bound (first %py-bound-now)) (pair () t)))))))

; `if` or `elif`: the test, its block, and the elif, else or nothing after it.
; What its branches that fall through all bound for certain is left in
; %py-block-bound, as a block's is.
(def %py-if-chain
  (fn (_ toks)
    (let ((c (%py-test toks)))
      (let ((b (%py-block (rest c))))
        (let ((a (first %py-block-bound)))
          (let ((e (%py-else (rest b))))
            (%set-first! %py-block-bound (%py-bound-join a (first %py-block-bound)))
            (pair
              (list (lit if) (list (lit %py-truthy) (first c)) (first b) (first e))
              (rest e))))))))

; `def NAME ( params ) : BLOCK`

(def %py-def
  (fn (_ toks)
    (let ((name (first toks)))
      (if (not (eq? (%py-label name) (lit tok-name)))
        (Err raise (lit syntax) "expected a function name after def" name)
        (if (not (%py-group? (if (null? (rest toks)) () (first (rest toks))) "("))
          (Err raise (lit syntax) "expected ( after a function name" ())
          (let ((sig (%py-params-of (%py-group-of (first (rest toks))))))
            (def names (first sig))
            (def syms (%py-strs->syms names))
            (def dflts (first (rest sig)))
            (def rest-name (first (rest (rest sig))))
            (def rest-sym (if (null? rest-name) () (%py-name->sym rest-name)))
            (def kw-name (List ref 3 sig))
            (def kw-sym (if (null? kw-name) () (%py-name->sym kw-name)))
            (def kwonly (List ref 4 sig))
            (def kwo-syms (%py-strs->syms (%py-kwo-names kwonly ())))
            (def nreq (- (python-length names) (python-length dflts)))
            (def all-syms
              (let ((withrest (if (null? rest-sym) syms (%py-append syms (list rest-sym)))))
                (%py-append (if (null? kw-sym) withrest (%py-append withrest (list kw-sym)))
                  kwo-syms)))
            (def after (%py-skip-annotation (rest (rest toks))))
            (def decls (%py-decls-of (%py-block-contents after) #f () ()))
            (%py-decl-checks! (%py-param-strs names rest-name kw-name kwonly)
              (first decls) (rest decls))
            ; this body's own global and nonlocal names, which it does not bind
            (def declared (%py-strs->syms (%py-append (first decls) (rest decls))))
            ; taken and cleared here: a plain def nested in this body is plain
            (def %py-async-me (pair (first %py-async-def) ()))
            (def %py-async-outer (first %py-in-async))
            (%set-first! %py-async-def ())
            (def yields? (%py-has-yield? (%py-block-contents after) #f))
            (%set-first! %py-in-async
              (if (null? (first %py-async-me)) () (if yields? (lit agen) #t)))
            (let ((outer-self (first %py-current-self)) (outer-frame (first %py-frame-name))
                  (outer-qual (first %py-qual-prefix))
                  (outer-co (first %py-co)) (co (%py-co-open)) (def-line (first %py-cur-line))
                  (outer-escapes (first %py-escapes)))
              (%set-first! %py-escapes 0)
              (%set-first! %py-current-self (if (null? syms) () (first syms)))
              (%set-first! %py-frame-name (%py-val name))
              (%set-first! %py-qual-prefix
                (Str8 append outer-qual (Str8 append (%py-val name) ".<locals>.")))
              (%set-first! %py-co co)
              ; A FUNCTION'S ASSIGNMENTS ARE ITS OWN.  The module-level scan
              ; skips def bodies, so their targets are hoisted HERE instead,
              ; as a `let` (NOT `def`: x's `def` decides global-versus-local
              ; by save-stack depth, and under TCO that stack can be empty,
              ; so a body `def` clobbered the module's name with nil).  So are
              ; the names its def and import statements bind (%py-stmt-binds),
              ; which those statements assign, wherever in the body they stand.
              ; Parameters are already bound and are not re-declared; the
              ; rest start out unbound, as %py-deleted.
              (let ((locals (%py-minus
                              (%py-dedupe ()
                                (%py-append (%py-assign-targets (%py-block-contents after) ())
                                  (%py-stmt-binds (%py-block-contents after) ()))
                                ())
                              (%py-append declared all-syms))))
                ; the parameters and the names the body binds, less the ones it
                ; declares global or nonlocal, are this body's own for
                ; %py-name-read
                (let ((b (%py-scoped (%py-append all-syms locals)
                           (fn (_)
                             (%py-in-fn
                               (fn (_)
                                 (%py-fn-names all-syms locals (%py-strs->syms (first decls))
                                   (fn (_) (%py-block after)))))))))
                  (def body0
                    (if (null? locals) (first b)
                      (list (lit let) (%py-lets locals (lit %py-deleted) ()) (first b))))
                  ; Every argument arrives in the %py-more tail and the prelude
                  ; binds the parameters from it, so a call with too few or too
                  ; many is refused here rather than bound to nil by x.
                  (def prelude
                    (%py-fn-prelude (%py-val name) names dflts rest-sym kw-sym kwonly nreq))
                  (def params (lit %py-more))
                  ; The body runs inside call/cc so `return` has somewhere to
                  ; jump to, and ends in () so a function that falls off the
                  ; end answers None.  %seq TAKES TWO FORMS -- a third arm is
                  ; silently dropped.
                  ; A BODY WITH A yield IS A GENERATOR FUNCTION: calling it
                  ; binds the parameters and answers a generator whose body
                  ; closure -- taking the generator as %py-gen, the object
                  ; its yields talk to -- runs on the first next().
                  ; A generator binds its parameters when it is called, not
                  ; when it is first advanced, so the prelude wraps the
                  ; %py-gen-new form rather than sitting inside it.
                  ; The fn's own name is %py-fn, which nothing else binds: the
                  ; call's frame is the one a bare dir() or locals() stops at
                  ; (python/runtime-flow.x, %py-frame-rows).
                  ; THE BODY RUNS FRAMED, so an exception leaving it notes the
                  ; call for the traceback (python/runtime-flow.x, %py-framed).
                  (def framed
                    (fn (_ form)
                      (list (lit %py-framed) (%py-val name) (%py-parse-file-now)
                        (list (lit fn) (list (lit _)) form))))
                  (def inner
                    (if (if (first %py-async-me) #t yields?)
                      (list (match
                              ((null? (first %py-async-me)) (lit %py-gen-new))
                              (yields? (lit %py-agen-new))
                              (#t (lit %py-coro-new)))
                        (list (lit fn) (list (lit _) (lit %py-gen))
                          (framed
                            (list (lit %py-escape)
                              (list (lit fn) (list (lit _) (lit %py-return))
                                (list (lit %seq) (%py-check-escapes body0) ())))))
                        (%py-val name))
                      (framed
                        (list (lit %py-escape)
                          (list (lit fn) (list (lit _) (lit %py-return))
                            (list (lit %seq) (%py-check-escapes body0) ()))))))
                  (def fn-form (list (lit fn) (pair (lit %py-fn) params) (prelude inner)))
                  ; The fn its __code__ holds takes no default from the def:
                  ; a function's defaults are its own and not its code's, so
                  ; one made of the code has none (python/base.x,
                  ; %py-function-over).  With no default written it is the
                  ; fn above.
                  (def code-form
                    (if (if (null? dflts) (null? (%py-kwo-dflts kwonly ())) #f)
                      fn-form
                      (list (lit fn) (pair (lit %py-fn) params)
                        ((%py-fn-prelude (%py-val name) names () rest-sym kw-sym
                           (%py-kwo-bare kwonly ()) (python-length names))
                          inner))))
                  ; python-sig! records the parameter names for keyword calls and
                  ; answers the closure, so this is still the def's value form
                  ; -- a class body reads it as the method.
                  (def sig-form
                    (list (lit python-sig!) fn-form (%py-val name)
                      (pair (lit list) names) nreq (not (null? rest-sym))
                      (if (null? kw-name) () kw-name)
                      (pair (lit list) (%py-kwo-names kwonly ()))
                      #t
                      ; where the def runs, for its __globals__
                      (list (lit %py-here))
                      ; what its __code__ is made of (python/runtime-str.x)
                      (list (lit lit)
                        (list code-form (%py-val name) names (python-length names)
                          (not (null? rest-sym))
                          (if (null? kw-name) () kw-name)
                          (%py-kwo-names kwonly ())
                          (%py-co-close co def-line)))
                      ; its docstring, for __doc__
                      (%py-docstring-form (%py-block-contents after))))
                  (%set-first! %py-current-self outer-self)
                  (%set-first! %py-frame-name outer-frame)
                  (%set-first! %py-qual-prefix outer-qual)
                  (%set-first! %py-co outer-co)
                  (%set-first! %py-escapes outer-escapes)
                  (%set-first! %py-in-async %py-async-outer)
                  ; the name is bound for the statements after this one
                  (%py-bound! (list (%py-name->sym (%py-val name))))
                  ; ASSIGNED, as an assignment is: the name is bound before
                  ; the scope's first statement (%py-stmt-binds), so a def in
                  ; a block binds the one the rest of the scope reads
                  (pair
                    (list (lit set!) (%py-name->sym (%py-val name))
                      (let ((all-dflts (%py-append dflts (%py-kwo-dflts kwonly ()))))
                        (if (null? all-dflts)
                          sig-form
                          (list (lit let) (%py-dflt-lets all-dflts 0) sig-form))))
                    (rest b)))))))))))

(python-sweep!)
; The names a body declares `global` and `nonlocal`, apart, as text:
; (GLOBALS . NONLOCALS).  A nested def or class declares for itself, so its
; block is not read; one written on its header line ends at the newline.
(def %py-decls-of
  (fn (self toks skip gs ns)
    (match
      ((eq? toks ()) (pair gs ns))
      (#t ((fn (_ t)
              (match
          ((match (skip #f) (#t (%py-kw? t "global")))
            ((fn (_ sp)
                (self (rest sp) skip (%py-decl-names (first sp) gs) ns))
              (%py-line-of (rest toks) ())))
          ((match (skip #f) (#t (%py-kw? t "nonlocal")))
            ((fn (_ sp)
                (self (rest sp) skip gs (%py-decl-names (first sp) ns)))
              (%py-line-of (rest toks) ())))
          ((match ((%py-kw? t "def") #t) (#t (%py-kw? t "class"))) (self (rest toks) #t gs ns))
          ((eq? (%py-label t) (lit tok-newline)) (self (rest toks) #f gs ns))
          ((%py-block? t)
            (match
              (skip (self (rest toks) #f gs ns))
              (#t ((fn (_ in)
                      (self (rest toks) #f (first in) (rest in)))
                    (self (%py-block-toks t) #f gs ns)))))
          (#t (self (rest toks) skip gs ns))))
            (first toks))))))
(def %py-decl-names
  (fn (self ts acc)
    (match
      ((null? ts) acc)
      ((eq? (%py-label (first ts)) (lit tok-name))
        (self (rest ts) (pair (%py-val (first ts)) acc)))
      (#t (self (rest ts) acc)))))

; CPython's rules for a function's declarations: a parameter is neither global
; nor nonlocal, no name is both, and a nonlocal name is bound in an enclosing
; function -- whose names %py-scope-syms holds while this def compiles.
(def %py-decl-checks!
  (fn (_ params gs ns)
    (%seq (%py-decl-clash gs params "is parameter and global")
      (%seq (%py-decl-clash ns params "is parameter and nonlocal")
        (%seq (%py-decl-clash gs ns "is nonlocal and global")
          (%py-nonlocal-bound ns))))))
(def %py-decl-clash
  (fn (self as bs what)
    (match
      ((null? as) ())
      ((%py-str-seen? (first as) bs)
        (Err raise (lit syntax)
          (Str8 append "name '" (Str8 append (first as) (Str8 append "' " what))) ()))
      (#t (self (rest as) bs what)))))
(def %py-nonlocal-bound
  (fn (self ns)
    (match
      ((null? ns) ())
      ((%py-seen? (%py-name->sym (first ns)) (first %py-scope-syms)) (self (rest ns)))
      (#t (Err raise (lit syntax)
            (Str8 append "no binding for nonlocal '" (Str8 append (first ns) "' found"))
            ())))))

; Is there a `yield` in this body?  Groups and blocks are searched, except
; the body of a nested def or class, whose yields are its own: its block, or
; the rest of its header line.
(def %py-has-yield?
  (fn (self toks skip-block)
    (match ((eq? toks ()) #f)
      (#t (let ((t (first toks)))
        (match
          ((match (skip-block #f) (#t (%py-kw? t "yield"))) #t)
          ((match ((%py-kw? t "def") #t) (#t (%py-kw? t "class")))
            (self (rest toks) #t))
          ; a def written on its header line ends there, and takes its yield
          ((eq? (%py-label t) (lit tok-newline)) (self (rest toks) #f))
          ((eq? (%py-label t) (lit tok-group))
            (match ((self (%py-group-of t) #f) #t) (#t (self (rest toks) skip-block))))
          ((%py-block? t)
            (match
              ((match (skip-block #f) (#t (self (%py-block-toks t) #f))) #t)
              (#t (self (rest toks) #f))))
          (#t (self (rest toks) skip-block))))))))

; a let's bindings: each of syms to the form v
(def %py-lets
  (fn (self syms v acc)
    (if (null? syms)
      (python-reverse acc)
      (self (rest syms) v (pair (list (first syms) v) acc)))))

(def %py-minus
  (fn (self syms drop)
    (match
      ((eq? syms ()) ())
      ((%py-seen? (first syms) drop) (self (rest syms) drop))
      (#t (pair (first syms) (self (rest syms) drop))))))

; ASSIGNMENT IS set!, AND EVERY TARGET IS HOISTED TO A def FIRST.
;
; x's `def` decides global-versus-local by save-stack depth, so a `def` inside
; the function a while-loop compiles to would bind a fresh LOCAL every
; iteration. `i = i + 1` in a loop body would then never advance the outer `i`
; and the loop would never terminate -- an infinite loop with no depth limit
; behind it (x-lang#56), which on this platform means an OOM rather than a
; stack overflow.
;
; So: scan the token stream for assignment targets, emit `(def name ())` for
; each before the body, and compile every assignment to `set!`. That also
; matches Python's module semantics more closely than per-statement `def` does
; -- a name assigned anywhere in a module scope is that scope's name throughout.
;
; Function-local scoping is NOT modelled yet: a `def` body's assignments hoist
; to the same module scope. That is wrong for Python and is the next thing this
; wants, but it is wrong in a way that produces a visible name clash rather
; than a loop that never ends.
; Skip from a `def` to the DEDENT that closes it: names assigned inside a
; function body are that function's, not the module's.  Depth is tracked because
; a def body can contain further indented blocks, and only the dedent that
; returns to the def's own level ends it.
; A def's body is ONE token now, so skipping past it is finding that token
; rather than counting INDENT/DEDENT pairs.
; Past a def's body, for the scans that hoist a module's names and must not
; hoist a function's.  A body written on the header line ends at the newline;
; walking on to the next block took the statements after the def with it, so
; nothing they assigned was hoisted.
(def %py-skip-def
  (fn (self toks depth)
    (match
      ((null? toks) toks)
      ((%py-block? (first toks)) (rest toks))
      ((%py-op-is? (first toks) ":")
        (let ((nx (if (null? (rest toks)) () (first (rest toks)))))
          (if (if (null? nx) #f
                (if (eq? (%py-label nx) (lit tok-newline)) #f (not (%py-block? nx))))
            (rest (%py-line-of (rest toks) ()))
            (self (rest toks) depth))))
      (#t (self (rest toks) depth)))))

; Names the grammar owns.  They reach the tokenizer as tok-name -- `if` is a
; name there and a keyword to the parser -- so the undefined-name scan has to
; know them, or it would emit a NameError shim for `while`.
(def %py-str-seen?
  (fn (self x lst)
    (match
      ((eq? lst ()) #f)
      ((str=? x (first lst)) #t)
      (#t (self x (rest lst))))))

; Every name the program MENTIONS, as text.
; DESCENDS INTO GROUPS.  A bracketed run is one token now, so a scan that only
; walked the top level would never see `x` in `f(x)` -- and the undefined-name
; check would shim a name the program plainly uses.
(def %py-mentioned
  (fn (self toks acc)
    (match
      ((eq? toks ()) (python-reverse acc))
      (#t ((fn (_ t)
              (match
          ((eq? (%py-label t) (lit tok-name))
            (self (rest toks) (pair (%py-val t) acc)))
          ((eq? (%py-label t) (lit tok-group))
            (self (rest toks) (%py-append (python-reverse (self (%py-group-of t) ())) acc)))
          ((%py-block? t)
            (self (rest toks) (%py-append (python-reverse (self (%py-block-toks t) ())) acc)))
          (#t (self (rest toks) acc))))
            (first toks))))))

; past a `.` and the attribute name after it
(def %py-attr-skip
  (fn (_ toks)
    (if (eq? (%py-label (if (null? (rest toks)) () (first (rest toks)))) (lit tok-name))
      (rest (rest toks))
      (rest toks))))
; past a lambda's parameters, to its `:` -- `lambda a=1: a` binds no a outside
(def %py-lambda-skip
  (fn (self toks)
    (match
      ((null? toks) toks)
      ((%py-op-is? (first toks) ":") (rest toks))
      (#t (self (rest toks))))))
; past a lambda's body, to the `,` or line end that closes it at this level:
; a `:=` there binds the lambda's own name (%py-lambda-expr), not this scope's
(def %py-lambda-body-skip
  (fn (self toks)
    (match
      ((null? toks) toks)
      ((%py-op-is? (first toks) ",") toks)
      ((eq? (%py-label (first toks)) (lit tok-newline)) toks)
      ((%py-block? (first toks)) toks)
      (#t (self (rest toks))))))

; Every name the program BINDS where %py-assign-targets declares it too:
; assignment targets and the names after `for` and `as`.  A read of any other
; mentioned name carries the check (%py-undefined), which is what a def or
; class name needs: it is bound only when its statement runs.  The name after
; a `.` is an attribute, and binds nothing.
(def %py-bound-names
  (fn (self toks acc)
    (if (null? toks)
      (python-reverse acc)
      (let ((t (first toks)))
        (match
          ((%py-for-target? toks)
            (let ((u (%py-for-names (rest toks) ())))
              (self (rest u) (%py-append (python-reverse (first u)) acc))))
          ((%py-kw? t "%local")
            (self (rest (rest toks)) (pair (%py-val (first (rest toks))) acc)))
          ((%py-kw? t "as")
            (let ((n (if (null? (rest toks)) () (first (rest toks)))))
              (self (rest (rest toks))
                (if (eq? (%py-label n) (lit tok-name)) (pair (%py-val n) acc) acc))))
          ((%py-op-is? t ".") (self (%py-attr-skip toks) acc))
          ((%py-kw? t "lambda") (self (%py-lambda-body-skip (%py-lambda-skip (rest toks))) acc))
          ((if (eq? (%py-label t) (lit tok-name))
                (%py-assign-op? (if (null? (rest toks)) () (first (rest toks))))
                #f)
            (self (rest toks) (pair (%py-val t) acc)))
          ((eq? (%py-label t) (lit tok-group))
            (self (rest toks) (%py-walrus-names (%py-group-of t) acc)))
          (#t (self (rest toks) acc)))))))

(def %py-assign-targets
  (fn (self toks acc)
    (match ((eq? toks ())
      (python-reverse acc))
      (#t (let ((t (first toks)))
        ; DESCEND INTO BLOCKS.  `if x:` then `y = 1` binds y at MODULE level in
        ; Python, and the body is a nested token now -- a scan that stayed at
        ; the top level would hoist nothing from any compound statement.  Def
        ; bodies are still skipped below: those targets are the function's own.
        (match
          ((%py-block? t)
            (self (rest toks) (%py-append (python-reverse (self (%py-block-toks t) ())) acc)))
          ((%py-for-target? toks)
            ((fn (_ u)
                (self (rest u) (%py-append (python-reverse (%py-syms-of (first u) ())) acc)))
              (%py-for-names (rest toks) ())))
          ((%py-kw? t "%local")
            (self (rest (rest toks))
              (pair (%py-name->sym (%py-val (first (rest toks)))) acc)))
          ((%py-block? t)
            (self (rest toks) (%py-append (python-reverse (self (%py-block-toks t) ())) acc)))
          ; the names a target list binds: `a, (b, *c) = ...`, `x = y = ...`
          ((not (eq? (%py-assign-split toks) ()))
            ((fn (_ u)
                (self (rest u)
                (%py-append (%py-syms-of (%py-target-names (first u) ()) ()) acc)))
              (%py-assign-split toks)))
          ((%py-kw? t "class")
            ((fn (_ n)
                (self (rest (rest toks))
                (match
                  ((eq? (%py-label n) (lit tok-name)) (pair (%py-name->sym (%py-val n)) acc))
                  (#t acc))))
              (match ((eq? (rest toks) ()) ()) (#t (first (rest toks))))))
          ((%py-as-target? toks)
            (self (rest (rest toks))
              (pair (%py-name->sym (%py-val (first (rest toks)))) acc)))
          ((%py-kw? t "def") (self (%py-skip-def (rest toks) 0) acc))
          ; `obj.x += 1` binds no x, and a lambda's parameters are its own
          ((%py-op-is? t ".") (self (%py-attr-skip toks) acc))
          ((%py-kw? t "lambda") (self (%py-lambda-body-skip (%py-lambda-skip (rest toks))) acc))
          ((match
             ((eq? (%py-label t) (lit tok-name)) (%py-assign-op? (match ((eq? (rest toks) ()) ()) (#t (first (rest toks))))))
             (#t #f))
            (self (rest toks) (pair (%py-name->sym (%py-val t)) acc)))
          ((eq? (%py-label t) (lit tok-group))
            (self (rest toks)
              (%py-append (%py-strs->syms (%py-walrus-names (%py-group-of t) ())) acc)))
          (#t (self (rest toks) acc))))))))

(python-sweep!)
; THE NAMES A SCOPE'S def AND import STATEMENTS BIND, at any depth of its
; blocks, as symbols: a def's name, and each name an import binds -- the head
; of `import a.b`, the name after `as`, each name `from m import` takes.  A
; nested def's body and a class's body are scopes of their own, and are not
; read.  A function's are its locals, as its assignment targets are; a
; module's are bound before its first statement, so a def or an import in a
; block binds the name the rest of the module reads (python-parse).
(def %py-stmt-binds
  (fn (self toks acc)
    (match
      ((eq? toks ()) (python-reverse acc))
      (#t ((fn (_ t)
              (match
          ((%py-block? t)
            (self (rest toks) (python-rev-onto (self (%py-block-toks t) ()) acc)))
          ((%py-kw? t "def")
            ((fn (_ n)
                (self (%py-skip-def (rest toks) 0)
                (match
                  ((eq? (%py-label n) (lit tok-name)) (pair (%py-name->sym (%py-val n)) acc))
                  (#t acc))))
              (match ((eq? (rest toks) ()) ()) (#t (first (rest toks))))))
          ((%py-kw? t "class") (self (%py-skip-def (rest toks) 0) acc))
          ((%py-kw? t "import") (self (rest toks) (%py-import-binds (rest toks) acc)))
          (#t (self (rest toks) acc))))
            (first toks))))))

; What an import list binds: each `NAME.NAME...` its head, or with `as` the
; name after it, the items separated by commas.
(def %py-import-binds
  (fn (self toks acc)
    (let ((t (if (null? toks) () (first toks))))
      (if (not (eq? (%py-label t) (lit tok-name)))
        acc
        (let ((after (%py-dotted-skip (rest toks))))
          (if (%py-kw? (if (null? after) () (first after)) "as")
            (let ((n (if (null? (rest after)) () (first (rest after)))))
              (%py-import-binds-next (if (null? (rest after)) () (rest (rest after)))
                (if (eq? (%py-label n) (lit tok-name)) (pair (%py-name->sym (%py-val n)) acc) acc)))
            (%py-import-binds-next after (pair (%py-name->sym (%py-val t)) acc))))))))
(def %py-import-binds-next
  (fn (_ toks acc)
    (if (%py-op-is? (if (null? toks) () (first toks)) ",")
      (%py-import-binds (rest toks) acc)
      acc)))
(def %py-dotted-skip
  (fn (self toks)
    (if (if (%py-op-is? (if (null? toks) () (first toks)) ".")
          (if (null? (rest toks)) #f (eq? (%py-label (first (rest toks))) (lit tok-name)))
          #f)
      (self (rest (rest toks)))
      toks)))

; The name after `as` in an except clause.
(def %py-as-target?
  (fn (_ toks)
    (match
      ((%py-kw? (match ((eq? toks ()) ()) (#t (first toks))) "as") (match
         ((eq? (%py-label (match ((eq? (rest toks) ()) ()) (#t (first (rest toks))))) (lit tok-name)) #t)
         (#t #f)))
      (#t #f))))

; A `for` target binds its name as surely as an assignment does.
(def %py-for-target?
  (fn (_ toks)
    (match
      ((%py-kw? (match ((eq? toks ()) ()) (#t (first toks))) "for") (match
         ((%py-for-start? (match ((eq? (rest toks) ()) ()) (#t (first (rest toks))))) #t)
         (#t #f)))
      (#t #f))))

; `=`, any augmented form, or `:=`: all of them bind the name.
(def %py-assign-op?
  (fn (_ t)
    (match
      ((%py-op-is? t "=") #t)
      ((%py-op-is? t ":=") #t)
      (#t (not (null? (%py-op-sym t %py-aug-ops)))))))

; The names `NAME :=` binds inside brackets, as text, nested brackets
; included.  Inside brackets `NAME =` is a keyword argument and binds
; nothing, so only `:=` counts here.
(def %py-walrus-names
  (fn (self toks acc)
    (match
      ((eq? toks ()) acc)
      (#t ((fn (_ t)
              (match
          ((eq? (%py-label t) (lit tok-group)) (self (rest toks) (self (%py-group-of t) acc)))
          ((%py-kw? t "lambda") (self (%py-lambda-body-skip (%py-lambda-skip (rest toks))) acc))
          ((%py-walrus-at? toks) (self (rest toks) (pair (%py-val t) acc)))
          (#t (self (rest toks) acc))))
            (first toks))))))

; Hand-rolled rather than reaching for List: `member?` is not a static there,
; and a wrong method name fails at RUN time in a form this file generates,
; which is a long way from where it would be read.
; %py-count, NOT %py-len: python/runtime.x defines %py-len as Python's `len`,
; and two definitions of one name in the same module namespace means the last
; loaded wins.  It cost `len([])` returning 1 and `len('hello')` returning 119 --
; wrong numbers, no error.
(def %py-count (fn (self l) (if (null? l) 0 (+ 1 (self (rest l))))))

(def %py-seen?
  (fn (self x lst)
    (match
      ((eq? lst ()) #f)
      ((eq? x (first lst)) #t)
      (#t (self x (rest lst))))))

; The symbols of a target list.  `None += 1` names None, which reads as its
; value (%py-target-sym), and the assignment refuses it when it is compiled;
; until then it is no name to bind unbound -- hoisting it as one unbinds None
; itself.
(def %py-syms-only
  (fn (self xs)
    (match
      ((null? xs) ())
      ((symbol? (first xs)) (pair (first xs) (self (rest xs))))
      (#t (self (rest xs))))))
(def %py-dedupe
  (fn (self seen syms acc)
    (if (null? syms)
      (python-reverse acc)
      (if (%py-seen? (first syms) seen)
        (self seen (rest syms) acc)
        (self (pair (first syms) seen) (rest syms) (pair (first syms) acc))))))

; A name mentioned but never bound is bound at the start to %py-deleted, and a
; read of it raises Python's NameError in the programmer's own spelling rather
; than x's `Unbound SYMBOL 'py-int`, a name in nobody's source.
; A tick a name: this walks every mention in the module against every name it
; binds, and a 1,000-line module mentions some 20,000 -- 26M objects in one
; walk, before it ticked.  The names already found are searched where they
; are, not copied first.
(def %py-undefined
  (fn (self names bound acc)
    (match ((eq? names ())
      (python-reverse acc))
      (#t (let ((n (first names)))
        (python-gc-tick!)
        ; no keyword test: a keyword token has a label of its own and is never a
        ; mentioned NAME (python/tokens.x, PY-KEYWORD)
        (match
          ((match ((%py-str-seen? n bound) #t) (#t (pair? (%py-builtin-row n)))) (self (rest names) bound acc))
          ((%py-str-seen? n acc) (self (rest names) bound acc))
          (#t (self (rest names) bound (pair n acc)))))))))

; CONDITIONAL, and the REPL is why.  Each interactive line is its own parse,
; so an unconditional shim for a name this LINE does not bind would clobber a
; binding an EARLIER line made -- `x = 5` then `x` re-shimmed py-x and the
; session forgot everything.  %py-hoist binds the name to %py-deleted in the
; program's environment only when the environment does not have it.
(def %py-shims
  (fn (self names acc)
    (if (null? names)
      (python-reverse acc)
      (self (rest names)
        (pair
          (list (lit %py-hoist) (%py-name->sym (first names)) (lit %py-deleted))
          acc)))))

; A program's first line may not be indented; blank and comment-only lines
; before it do not count.  The reader measures a column only after a newline,
; so this one is read off the source.
(def %py-first-line-indented?
  (fn (self s i n)
    (def j (%py-past-blanks s i n))
    (if (>= j n) #f
      (match
        ((if (= (python-code-at s j) 10) #t (= (python-code-at s j) 13)) (self s (+ j 1) n))
        ((= (python-code-at s j) 35) (self s (%py-past-line s j n) n))
        (#t (> j i))))))
; past spaces, tabs and form feeds
(def %py-past-blanks
  (fn (self s i n)
    (if (if (< i n)
          (match
            ((= (python-code-at s i) 32) #t)
            ((= (python-code-at s i) 9) #t)
            (#t (= (python-code-at s i) 12)))
          #f)
      (self s (+ i 1) n)
      i)))
(def %py-past-line
  (fn (self s i n)
    (if (>= i n) n
      (if (= (python-code-at s i) 10) (+ i 1) (self s (+ i 1) n)))))

; THE MODE `single` is a prompt's: an expression statement prints its value,
; unless that is None.  That holds for one in a compound statement too, and
; not for one in a def's or a class's body.  %py-echo-next says the parse
; about to start is in that mode, and %py-echo-on that the one running is.
(def %py-echo-next (pair #f ()))
(def %py-echo-on (pair #f ()))
(def %py-echoed
  (fn (_ r)
    (if (match
          ((not (first %py-echo-on)) #f)
          ((not (eq? (first %py-fn-depth) 0)) #f)
          (#t (null? (first %py-current-class))))
      (pair (list (lit %py-echo) (first r)) (rest r))
      r)))
(def python-parse-single
  (fn (_ src)
    (%set-first! %py-echo-next #t)
    (python-parse src)))

; A LARGE MODULE COLLECTS BEFORE IT IS READ, AND BETWEEN THE WALKS.  What ran
; before the parse leaves its garbage behind, and the read's pieces then
; stack on it: re.py, 1,084 lines, peaked at 2.9 GB without the first
; collect and 1.7 GB with it.  The walks below each run over the whole token
; tree and tick nowhere (some 10M objects between them for that module), so
; they collect after each too.  A small source -- a REPL line, an eval --
; skips all of it: a collect costs what the heap holds, not what the source
; made.
(def %py-parse-big (pair #f ()))
(def %py-parse-gap!
  (fn (_) (if (first %py-parse-big) (python-gc-now!) ())))

; PER-RUN STATE, RESET HERE.  The lexical cells are saved and restored around
; each body, but a parse that RAISES -- a bad class body, a syntax error --
; skips its restore and leaves the cell set for whatever parses next in the
; same process.  Measured: a spec asserting `super() outside a class`
; reported `outside a method`, because an earlier case in the file had died
; inside a class body and left the class behind.
(def %py-parse-reset!
  (fn (_)
    (%set-first! %py-current-class ())
    (%set-first! %py-current-self ())
    (%set-first! %py-cur-line 1)
    (%set-first! %py-frame-name ())
    (%set-first! %py-qual-prefix "")
    (%set-first! %py-co ())
    (%set-first! %py-escapes 0)
    (%set-first! %py-echo-on (first %py-echo-next))
    (%set-first! %py-echo-next #f)
    ()))

(def python-parse
  (fn (_ src)
    (%py-parse-reset!)
    (if (%py-first-line-indented? src 0 (python-byte-len src))
      (Err raise (lit indent) "unexpected indent" ())
      ())
    (%py-parse-toks (python-fx< 16384 (python-byte-len src))
      (fn (_) (python-lex src)))))

; The source on the reader's input stack, parsed as python-parse parses a
; text: the tokenizer reads it from the stack (python-tokenize-input), so no
; text of it is held.  Its size is not known ahead of the read, so it is
; parsed as a small source is, with no collects between the walks.
(def python-parse-input
  (fn (_)
    (%py-parse-reset!)
    (%py-parse-toks #f (fn (_) (python-tokenize-input)))))

; The forms of the tokens LEX answers.  BIG says the source is a large one,
; which collects before the read and between the walks (%py-parse-gap!).
(def %py-parse-toks
  (fn (_ big lex)
    (%set-first! %py-parse-big big)
    (%py-parse-gap!)
    (%set-first! %py-ann-cls #f)
    (def %toks (%py-annotations (lex) #f))
    (%py-parse-gap!)
    ; Brackets first: an unclosed group makes every walk below read a layout
    ; the source never had, so the structural error goes ahead of them.
    (%py-groups-ok %toks)
    (%py-parse-gap!)
    ; before the body is walked: a read compiled ahead of the `del` that
    ; names it still has to carry the check
    (%set-first! %py-del-names (%py-del-targets %toks ()))
    (%py-parse-gap!)
    (%set-first! %py-scope-syms ())
    (%set-first! %py-own-names ())
    (%set-first! %py-free-names ())
    (%set-first! %py-bound-now ())
    (%set-first! %py-fn-depth 0)
    (%set-first! %py-in-async ())
    (%set-first! %py-awaits ())
    (def %targets (%py-dedupe () (%py-syms-only (%py-assign-targets %toks ())) ()))
    (%set-first! %py-module-names %targets)
    (%py-parse-gap!)
    (def %undef
      (%py-undefined (%py-mentioned %toks ())
                     (%py-append (%py-bound-names %toks ()) (%py-param-names %toks ()))
                     ()))
    (%set-first! %py-undef-names %undef)
    (%py-parse-gap!)
    ; the names def and import statements bind that neither hoist above binds:
    ; a builtin's, which starts as the builtin (%py-hoist), or one some def
    ; also takes as a parameter
    (def %binds
      (%py-minus (%py-dedupe () (%py-stmt-binds %toks ()) ())
        (%py-append (%py-strs->syms %undef) %targets)))
    (%py-parse-gap!)
    (def %stmts (first (%py-stmts (%py-semi->nl %toks) ())))
    (%py-parse-gap!)
    (def %body (%py-check-escapes %stmts))
    (%py-parse-gap!)
    (%py-append (%py-shims %undef ())
      (%py-append (%py-bind-hoists %binds)
        (%py-append (%py-decls %targets ()) %body)))))

; A module's def and import names bound first, unbound as %py-deleted, so the
; statement's own assignment finds them wherever it stands.
(def %py-bind-hoists
  (fn (self syms)
    (if (null? syms)
      ()
      (pair (list (lit %py-hoist) (first syms) (lit %py-deleted)) (self (rest syms))))))

(python-sweep!)
; Parameter names: any name between a def's parens.
(def %py-param-names
  (fn (self toks acc)
    (if (null? toks)
      (python-reverse acc)
      (if (%py-kw? (first toks) "def")
        (let ((r (%py-param-span (rest (rest toks)) ())))
          (self (first r) (%py-append (rest r) acc)))
        (self (rest toks) acc)))))

(def %py-param-span
  (fn (self toks acc)
    (if (null? toks)
      (pair toks acc)
      (if (eq? (%py-label (first toks)) (lit tok-group))
        (pair (rest toks) (%py-append (%py-raw-names (%py-group-of (first toks)) ()) acc))
        (self (rest toks) acc)))))

(def %py-raw-names
  (fn (self toks acc)
    (if (null? toks)
      (python-reverse acc)
      (if (eq? (%py-label (first toks)) (lit tok-name))
        (self (rest toks) (pair (%py-val (first toks)) acc))
        (self (rest toks) acc)))))

; Conditional for the same REPL reason as %py-shims: an unconditional
; (def py-x ...) at the head of every line's program would reset x each line,
; so `x = 5` then `x = x + 1` lost the 5.  Each starts unbound
; (%py-module-names).
(def %py-decls
  (fn (self syms acc)
    (if (null? syms)
      (python-reverse acc)
      (self (rest syms)
        (pair (list (lit %py-hoist) (first syms) (lit %py-deleted)) acc)))))
