; # x-python -- Python on x-lang
;
; ## lib/python/tokens.x -- Python's lexical layer, on its own tokenizer base
;
; @description Names, numbers, strings, operators and line structure, read on
;   a base isolated from the sexp reader's types.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; ## WHY AN ISOLATED BASE
;
; Python and x disagree about nearly every punctuation character that matters.
; `#` is a comment here and a dispatch character there.  `'` opens a string
; here and is quote there.  `[` is a subscript here.  A type registered on the
; SHARED base would compete with the sexp types by score, and the loser is
; whichever the platform happened to weight higher -- x-ash documents that exact
; failure ("`a b` tokenizes as a bare symbol followed by a word").
;
; `(Base make-tok)` is the bare base with no types registered at all, and
; `(Base make-type TARGET ...)` registers onto it.  Both were dead in the
; engine until x-lang#528; ash proved they work.
;
; ## THE SCORING PROTOCOL, SINCE IT IS NOT OBVIOUS
;
; An `analyse` function is called once per character and returns one of three
; things: another state function to keep consuming, a SCORE to accept, or nil to
; reject.  `(%score-set score 1 buffer)` accepts INCLUDING the current
; character; `(%buffer-unread buffer)` before it accepts EXCLUDING it, which is
; how a token that ends at a delimiter gives the delimiter back.  A negative
; score is a match that produces nothing -- whitespace and comments.
;
; ## STRINGS ARE READ FROM THE BUFFER, NOT ACCUMULATED
;
; ash's string types build the value in a module-level global during `analyse`
; and read it back in `read`.  That is the bug its own README describes -- `''`
; works and `'a'` loses its accumulator -- and it allocates a fresh closure per
; character inside a reader callback, which is the one place allocation is a
; hazard.  Here `analyse` only finds the closing quote; `read` slices
; `buf-tok` and unescapes.  No shared state, no per-character allocation.
;
; A module of its own: only what the provide list at the end names leaves it,
; for an importer to take by name.

(module python/tokens)
(import python/core
  make-type pb->str pb-of-str ps-enc1 python-byte-len python-gc-now! python-rev-onto python-reverse)


; (Base make-tok) is the isolated, type-free base -- 2024's make-token-base.
(import x/reader/indent)

; THE TOKENIZER BASE IS PROCESS STATE.  (Base make-tok) allocates it on a
; chain of its own, so a state image cannot carry it: the writer images
; %py-base as nil and %py-tok-reset! (end of file) remakes it after a load,
; exactly as it makes it here.  Each type RECORDS itself in this table as its
; handlers are defined, and %py-tok-base-make walks the table in that order --
; the one registration list, read at load and after every image load alike.
(def %py-tok-types (pair () ()))   ; ((name . handlers) ...), newest first
(def %py-tok-type!
  (fn (_ nm hs)
    (%set-first! %py-tok-types (pair (pair nm hs) (first %py-tok-types)))))
(def %py-tok-base-make
  (fn (_)
    (let ((b (Base make-tok)))
      ((fn (self l)
         (if (null? l) ()
           (do (self (rest l))
               (Base make-type b (first (first l)) (rest (first l))))))
       (first %py-tok-types))
      b)))
; The head of a base's type list as it was made: every type behind it is
; Python's or was the base's from the start (%py-quiet-strays!).
(def %py-own-heads (pair () ()))
(def %py-types-of (fn (_ b) (first (Base cell b (lit type-alist)))))
(def %py-own-head!
  (fn (_ b)
    (%set-first! %py-own-heads (pair (pair b (%py-types-of b)) (first %py-own-heads)))))
(def %py-base ())

; The platform owns the tokenizer intrinsics (lib/x/reader/intrinsics.x); these
; run per character, so they are the platform's own tested versions rather than
; a second copy of the same contract.
(import x/core/doors tok-read-str buf-tok char->int int->char str-byte-ref int+ int- int< int= int*)
; %buffer-len / %buffer-unread / %score-set are globals from
; lib/x/reader/intrinsics.x; the token accessor is not, and every module that
; wants it fetches it the same way (num/bigint.x, num/complex.x).

; --- The number-label channel ---------------------------------------------------
; A NUMBER TOKEN CARRIES ITS LABEL, decided where it is known.  The analyser's
; states already tell an integer from a fraction from an exponent from an
; imaginary from a based literal, by which state accepts -- and used to throw
; that away, leaving %py-num to rescan the text through the Str8 class at
; ~200,000 objects a literal.  Now the accepting state declares it:
;
;   1 integer    2 float (a fraction or an exponent)    3 imaginary    4 based
;
; and the token is (tok-number "text" LABEL).
;
; TWO DOORS, ONE FALLBACK.  On a platform with the channel (x-lang
; reader/intrinsics.x: %score-label! at the analyser's end, %read-label at the
; reader's; the engine hangs a label cell off the score), the state's
; declaration reaches the read handler.  On a platform without the channel
; neither is bound, the two doors below answer nothing, and the read handler
; derives the same label from the text through the raw byte primitives -- so
; the token stream is identical either way, and %py-num never rescans.
(def %py-number-label!
  (guard (e (fn (_ score label) ())) %score-label!))
(def %py-read-number-label
  (guard (e (fn (_ args) ())) %read-label))

(def python-code-at (fn (_ s i) (char->int (%str-ref s i))))

; 0x 0o 0b at i, in either case
(def %py-based-at?
  (fn (_ s i n)
    (if (< (- n i) 3) #f
      (if (not (= (python-code-at s i) 48)) #f
        (let ((c (python-code-at s (+ i 1))))
          (match
            ((if (= c 120) #t (= c 88)) #t)
            ((if (= c 111) #t (= c 79)) #t)
            ((if (= c 98) #t (= c 66)) #t)
            (#t #f)))))))

; a dot or an exponent marker anywhere from i
(def %py-floaty?
  (fn (self s i n)
    (if (>= i n) #f
      (let ((c (python-code-at s i)))
        (if (match ((= c 46) #t) ((= c 101) #t) ((= c 69) #t) (#t #f))
          #t
          (self s (+ i 1) n))))))

; The fallback: the label read off the text, in the order the analyser would
; have decided it -- based before float, so 0xe1's e is a digit; imaginary
; before float, so 2.5j is imaginary.
(def %py-number-label-of-text
  (fn (_ s)
    (let ((n (python-byte-len s)))
      (let ((i (let ((c0 (python-code-at s 0))) (if (if (= c0 45) #t (= c0 43)) 1 0))))
        (match
          ((%py-based-at? s i n) 4)
          ((let ((cl (python-code-at s (- n 1)))) (if (= cl 106) #t (= cl 74))) 3)
          ((%py-floaty? s i n) 2)
          (#t 1))))))
; The conversion door and the string type handle, fetched from the catalog
; under this bundle's own names.  The platform's %cvt and %string belong to
; the library files that define them, and a scoped module keeps its names to
; itself, so neither is promised to be bound here.
(def %py-cvt (prim-ref (lit convert) (lit to)))
(def %py-th-str ((prim-ref (lit type) (lit of)) ""))
; The list->string spelling ash arrived at: convert to the string type, with the
; empty list special-cased because a conversion of nothing has no type to go on.
(def python-list->string (fn (_ l) (if (null? l) "" (%py-cvt l %py-th-str))))

; --- Token values ------------------------------------------------------------
; Plain lists, the convention ash settled on: readable in a spec without a printer.
(def mk-tok-name    (fn (_ s) (list (lit tok-name) s)))
(def mk-tok-kw      (fn (_ s) (list (lit tok-kw) s)))
(def mk-tok-number  (fn (_ s k) (list (lit tok-number) s k)))
(def mk-tok-string  (fn (_ s) (list (lit tok-string) s)))
(def mk-tok-op      (fn (_ s) (list (lit tok-op) s)))
(def mk-tok-bytes   (fn (_ s) (list (lit tok-bytes) s)))
; An f-string keeps its RAW (unescaped) text; the parser splits the fields.
(def mk-tok-fstring (fn (_ s) (list (lit tok-fstring) s)))
; A bracketed run, already nested by the reader: (tok-group "[" (tok ...) "]").
; THE FOURTH FIELD IS HOW THE GROUP ENDED -- the closing bracket it actually
; met, or nil for a group that ran out at EOF.  The lexer only records it; the
; parser is what judges a missing or mismatched closer (python/parse.x).
(def mk-tok-group   (fn (_ open elems closer) (list (lit tok-group) open elems closer)))
; An indented run, already nested by the reader: (tok-block (tok ...) LINE
; NEXT) -- LINE the one its first statement is on, NEXT the one the statement
; after the block is on, which no newline token precedes (the newline that
; closed the block is the block's end), or nil at the end of the input.
(def mk-tok-block   (fn (_ elems line next) (list (lit tok-block) elems line next)))
; A newline carries the number of the line it opens, for a traceback, or nil
; inside brackets, where the newline is only whitespace.
(def mk-tok-newline (fn (_ line) (list (lit tok-newline) line)))

; --- Character classes -------------------------------------------------------
; Nested if, never `or`: operatives expand per evaluation and these run per
; character of every token (#343).
; THE CHARACTER TESTS COMPARE ON THE INT DOORS.  A state is handed a byte's
; code, a word int the reader made, once for every byte of the source, and
; the platform's =, < and >= each check for overflow and for the other
; number types before they compare: profiled on a 923-line module, those
; checks and the `if`s around them were more of the lexer's evaluation than
; its own states.
(def %py-digit?
  (fn (_ c) (match ((int< c 48) #f) (#t (int< c 58)))))

; A NAME MAY HOLD ANY CHARACTER PAST ASCII.  The analyser reads bytes, so every
; byte of a utf-8 sequence is one: α is a lead byte and a continuation byte,
; both past 127 -- and the reader hands such a byte over SIGNED, as a negative
; number, which is why the test is `< 0`; `>= 128` is the same byte from a
; reader that does not.  A byte no analyser takes ends the read without a
; word, so until names took these, a program stopped at its first non-ASCII
; name and ran what came before it.
;
; Python narrows the set to the letters and marks Unicode calls identifier
; characters; taking every one lexes each program Python accepts exactly as
; Python does, and accepts a few names Python would refuse.  The compiled
; twins say the same (%py-kw-namechar-form, and the name states in
; %py-jit-compile!).
(def %py-name-start?
  (fn (_ c)
    (match
      ((int< 96 c) (match ((int< c 123) #t) (#t (int< 127 c))))
      ((int= c 95) #t)
      ((int< 64 c) (int< c 91))
      (#t (int< c 0)))))

(def %py-name-rest?
  (fn (_ c) (match ((%py-name-start? c) #t) (#t (%py-digit? c)))))

; --- PY-WS: spaces, tabs and form feeds WITHIN a line ------------------------
; Not newlines: line structure is Python's grammar, not its whitespace, so
; PY-NL owns them.  A form feed is whitespace to CPython too.  Negative score
; -- matched and discarded.
(def %py-ws? (fn (_ c) (match ((int= c 32) #t) ((int= c 9) #t) (#t (int= c 12)))))
(def %py-ws-continue ())
(set! %py-ws-continue
  (fn (_ buffer score chr)
    (match
      ((%py-ws? chr) %py-ws-continue)
      (#t (%seq (%buffer-unread buffer) (%score-set score (int- 0 1) buffer))))))

(def %py-t-ws
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((%py-ws? chr) (%seq (%score-set score (int- 0 1) buffer) %py-ws-continue)) (#t ()))))))
(%py-tok-type! "PY-WS" %py-t-ws)

; --- PY-CONT: a backslash that ends a line joins the next one to it ----------
; That newline is not line structure, so this takes it before PY-NL can, and
; the next line's leading spaces with it: their column is not an indentation.
; Negative score, like PY-WS -- matched and discarded.  A backslash followed by
; anything else is not this, and no other analyser takes one outside a string.
(def %py-cont-nl
  (fn (_ buffer score chr)
    (if (int= chr 10)
      (%seq (%score-set score (int- 0 1) buffer) %py-ws-continue)
      ())))

(def %py-t-cont
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr) (match ((int= chr 92) %py-cont-nl) (#t ()))))))
(%py-tok-type! "PY-CONT" %py-t-cont)

; --- PY-COMMENT: # to end of line, discarded ---------------------------------
; The newline is given back, because it is a NEWLINE token and a comment must
; not swallow the line structure it sits on.
(def %py-comment-body ())
(set! %py-comment-body
  (fn (_ buffer score chr)
    (match
      ((int= chr 10) (%seq (%buffer-unread buffer) (%score-set score (int- 0 1) buffer)))
      (#t %py-comment-body))))

(def %py-t-comment
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((int= chr 35) (%seq (%score-set score (int- 0 1) buffer) %py-comment-body)) (#t ()))))))
(%py-tok-type! "PY-COMMENT" %py-t-comment)

; --- PY-NL: the newline AND the indentation that follows it ------------------
;
; ONE TOKEN, NOT TWO, and that is Logo's arrangement rather than an invention:
; LOGO-INDENT matches "\n + spaces/tabs + word" for the same reason.  A column
; can only be measured while reading characters, and by the time a flat token
; stream exists the leading whitespace is gone.  So the newline carries it.
;
; The column is measured by x/reader/indent (x-lang#520) rather than counted
; here, which is what makes the tab question one answer across Logo, x-sweet and
; this bundle instead of three.  Tab stop 8: SRFI-110's answer and CPython's.
(def %py-indent-scan (prim-ref (lit indent) (lit scan)))

; --- Blocks are READ, not spliced -------------------------------------------
;
; An indented run is a region the way a bracket is, so it is read the same way:
; PY-NL measures the column, asks the shared Indent stack what opened or closed,
; and on an `open` recurses through the engine's reader to collect the block.
; The result is a nested (tok-block (tok ...)) rather than INDENT/DEDENT markers
; spliced into a flat stream by a pass afterwards.
;
; ONE READ RETURNS ONE TOKEN, and a single dedent can close several blocks.  So
; the surplus is left in %py-owed for the enclosing block loops to collect: each
; one, on finding a debt outstanding, ends too.  That counter is the whole
; reason this works with a protocol that has no way to return two things.
;
; Policy -- tab stop, and what an unmatched dedent means -- stays with Indent
; (x-lang#520), which is what keeps the answer the same across Logo, x-sweet and
; this bundle.
(def %py-ind (pair () ()))
(def %py-owed (pair 0 ()))

; A NEWLINE INSIDE BRACKETS IS NOT LINE STRUCTURE, and the indent stack must
; never see its column.  The group reader raises this while it collects, so
; PY-NL can tell the two cases apart -- the depth counter python/indent.x used
; to keep, moved to where the nesting is actually known and kept to one bit of
; state rather than a pass-wide walk.
(def %py-in-group (pair 0 ()))

; A READ HANDLER CANNOT RAISE.  The C reader loop is driving, and an error
; unwinding out of a handler through it takes the interpreter down rather than
; reaching a guard -- measured, not assumed: `(guard (e ...) (python-tokenize
; "a\n    b\n  c"))` died where the old pass raised cleanly, because the old
; pass was x code driving its own loop.
;
; So a bad dedent is CARRIED OUT AS DATA.  Indent still decides -- its default
; mode is Python's IndentationError, which is the one place Logo, x-sweet and
; this bundle genuinely disagree -- and the first error it raises is parked
; here for python-tokenize to re-raise once reading is over and x is driving
; again.  The error object is kept whole, so the label and message are the ones
; Indent chose.
(def %py-ind-error (pair () ()))

; --- line numbers -------------------------------------------------------------
;
; WHICH LINE A NEWLINE OPENS, for the traceback (python/runtime-flow.x).  A
; read handler sees its token's buffer: the address its token starts at (the
; first word of the buffer's first cell) -- for PY-NL, the newline itself --
; and the address the input ends at (the second word of its second cell,
; x-engine-c buffer.h, x_bufferwrite).  The reader reads a COPY of the source
; (x-prim/buffer.c, token-read-string), so neither address is the string's,
; but their difference is the bytes left: the newline's offset in the source
; is the source's length less that.  Its line is one more than the newlines
; before it, counted forward from the last newline asked about -- one pass over
; the source in all.  A blank or comment-only line never reaches a handler
; (PY-BLANK), which is why the count is of the source and not of the tokens.
;   %py-ln-src    (SOURCE)
;   %py-ln-count  (OFFSET-COUNTED-TO . NEWLINES-BEFORE-IT)
(def %py-ln-src (pair () ()))
(def %py-ln-count (pair 0 0))
(def %py-ln-scan
  (fn (self s i end n)
    (match
      ((int< end i) n)
      (#t (self s (int+ i 1) end
            (match ((int= (char->int (str-byte-ref s i)) 10) (int+ n 1)) (#t n)))))))
(def %py-buf-end (fn (_ buffer) (%ptr-ref-word (%obj->ptr (rest buffer)) %data-off-1)))
(def %py-line-of-buf
  (fn (_ buffer)
    (let ((src (first (first %py-ln-src))) (c (first %py-ln-count)))
      (let ((at (- (Str8 length src) (- (%py-buf-end buffer) (%cell-int buffer)))))
        (if (if (< at (first c)) #t (>= at (Str8 length src)))
          ()
          (let ((n (%py-ln-scan src (first c) at (rest c))))
            (%seq (%set-first! %py-ln-count (pair (+ at 1) n))
              (+ n 1))))))))
; the line the newline that closed blocks opened: the line after them
(def %py-dedent-line (pair () ()))

(def %py-ind-reset!
  (fn (_)
    (%set-first! %py-ind (Indent make))
    (%set-first! %py-owed 0)
    (%set-first! %py-in-group 0)
    (%set-first! %py-ind-error ())))

; A FLAG, NOT THE ERROR OBJECT.  The caught value arrives NIL here: a raise
; crossing the C reader boundary reaches the guard, but its payload does not
; survive the trip -- traced, with the handler printing `<NOTE ()>` where the
; same guard around a direct `Err raise` prints the error.  So what is recorded
; is THAT it failed, and python-tokenize builds the error itself.
;
; The cost is stated rather than hidden: `feed`'s only documented failure is the
; unmatched dedent, so synthesising that message is right today -- but if Indent
; grows a second failure mode, this will report it as the wrong one.
(def %py-note-ind-error!
  (fn (_) (%set-first! %py-ind-error #t)))

(def %py-evs-opens?
  (fn (self evs) (match ((eq? evs ()) #f) ((eq? (first evs) (lit open)) #t) (#t (self (rest evs))))))

(def %py-evs-closes
  (fn (self evs n) (match
                     ((eq? evs ()) n)
                     (#t (self (rest evs) (match ((eq? (first evs) (lit close)) (+ n 1)) (#t n)))))))

(def %py-block-of
  (fn (_ buffer line)
    (def go
      (fn (self acc)
        (let ((v (%py-token-read buffer)))
          (match
            ((null? v) (mk-tok-block (python-reverse acc) line ()))
            ((eq? v (lit %py-dedent))
              (mk-tok-block (python-reverse acc) line (first %py-dedent-line)))
            ; a nested block may have closed more levels than its own
            ((> (first %py-owed) 0)
              (%seq (%set-first! %py-owed (- (first %py-owed) 1))
                (mk-tok-block (python-reverse (pair v acc)) line (first %py-dedent-line))))
            (#t (self (pair v acc)))))))
    (go ())))

; A BLANK OR COMMENT-ONLY LINE IS DISCARDED HERE, where the decision is cheap.
; The character after the indentation is visible to the ANALYSER -- it is the
; one that ends the whitespace run -- so a line with nothing on it can be
; refused before it ever becomes a token.  python/indent.x used to carry a
; `pending` column for exactly this, deferring the decision until a real token
; arrived to prove the line was not blank; the reader can just look.
;
; A negative score is "matched and discarded", so the line leaves no trace and
; the indentation stack never sees a column that was not a real line.
; A BLANK OR COMMENT-ONLY LINE IS A DIFFERENT TYPE, not a discarded PY-NL.
;
; DISCARDING IS "MATCHED, WITH NO READ HANDLER" -- that is how PY-WS and
; PY-COMMENT vanish, and it is why a negative score cannot suppress PY-NL: PY-NL
; HAS a reader, so it always produces a token whatever the score says.  So the
; two cases are split into two types that cannot both match: PY-NL rejects a
; line with nothing on it, and PY-BLANK claims exactly those and has no reader.
;
; The character after the indentation is what decides, and the ANALYSER can see
; it -- it is the one that ends the whitespace run.  python/indent.x used to
; carry a `pending` column for this, deferring until a real token proved the
; line was not blank; the reader can just look.
(def %py-nl-ws ())
(set! %py-nl-ws
  (fn (_ buffer score chr)
    (match
      ((match ((int= chr 32) #t) (#t (int= chr 9))) %py-nl-ws)
      ((match ((int= chr 10) #t) (#t (int= chr 35))) ())
      (#t (%seq (%buffer-unread buffer) (%score-set score 1 buffer))))))

(def %py-blank-ws ())
(set! %py-blank-ws
  (fn (_ buffer score chr)
    (match
      ((match ((int= chr 32) #t) (#t (int= chr 9))) %py-blank-ws)
      ((match ((int= chr 10) #t) (#t (int= chr 35))) (%seq (%buffer-unread buffer) (%score-set score (int- 0 1) buffer)))
      (#t ()))))

(def %py-t-blank
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((int= chr 10) %py-blank-ws) (#t ()))))))
(%py-tok-type! "PY-BLANK" %py-t-blank)

(def %py-t-nl
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((int= chr 10) %py-nl-ws) (#t ()))))
    (pair (lit read)
      (fn (_ . args)
        ; Index 1 skips the newline itself; scan hands back the column and the
        ; end index from one walk, and the column is the half wanted here.
        (def buffer (first args))
        (if (int< 0 (first %py-in-group))
          ; inside brackets: whitespace, and the group reader drops it
          (mk-tok-newline ())
          (do
        (def line (%py-line-of-buf buffer))
        (def col (first (%py-indent-scan (buf-tok buffer) 1 8)))
        (def evs
          (guard (_ (%seq (%py-note-ind-error!) (list (lit same))))
            ((first %py-ind) feed col)))
        (if (%py-evs-opens? evs)
          (%py-block-of buffer line)
          (let ((n (%py-evs-closes evs 0)))
            (if (> n 0)
              (%seq (%set-first! %py-owed (- n 1))
                (%seq (%set-first! %py-dedent-line line) (lit %py-dedent)))
              ; NO COLUMN ON THE TOKEN.  It carried one for the pass that used
              ; to consume it; the block structure now says everything the
              ; column said, so emitting it would be dead data.  The line is
              ; not: the parser numbers each statement with it.
              (mk-tok-newline line))))))))))
(%py-tok-type! "PY-NL" %py-t-nl)

; --- PY-KEYWORD: the keywords, decided by the analyser ------------------------
;
; A KEYWORD IS DECIDED HERE, PER CHARACTER, NOT IN THE PARSER BY STRING.  The
; analyser is the engine's own per-character path -- C driving it in the
; interpreted base, native code in the compiled one -- and it already visits
; every character of every name.  Deciding `if` there costs nothing more;
; deciding it in the parser cost a string compare at every grammar question
; that asked, 444 of them for an eight-line program, each a Str8 =? class call
; (19,347 objects on a hit).  So the token arrives classified, (tok-kw "if"),
; and the parser asks the label.
;
; THE TRIE IS GENERATED FROM python-keywords, once, at load: one node per
; distinct prefix (121 for these 32), each a state that dispatches on the next
; character to a child state.  A TERMINAL accepts only when the character
; after the keyword is not a name character: `ifx` is a name, and the terminal
; answering nil is what lets PY-NAME's longer match take it.  `as` is the one
; terminal with children (assert, async), so every node tries its children
; before it accepts.
;
; REGISTERED BEFORE PY-NAME, AND THE ORDER IS THE RULE.  Registration prepends
; to the base's type alist, analyse iterates it, and the C loop's >= hands a
; tie to the LATER-iterated type -- so the EARLIER-registered type wins an
; equal-length match, the same rule by which PY-NAME's `b` beats PY-PSQ's.
; `if` scores 2 for both types; PY-KEYWORD wins by being registered first.
; The compiled base registers in the same order for the same reason.
;
; True, False and None are not here: this bundle carries them as builtins, and
; keyword.kwlist's three extra rows are the whole difference.  The soft
; keywords (match, case, type, _) are names, as they are in Python.
(def python-keywords
  (list "if" "elif" "else" "while" "def" "return" "pass" "and" "or" "not"
        "in" "is" "for" "break" "continue" "class" "import" "from" "as"
        "try" "except" "finally" "raise" "with" "lambda" "global" "nonlocal"
        "assert" "del" "yield" "async" "await"))

; A trie node is (terminal? . children), the children an alist of
; (code . node).  Insertion is immutable: the path to a keyword is rebuilt,
; everything beside it shared.
(def %py-kw-child
  (fn (self kids c)
    (match
      ((eq? kids ()) ())
      ((int= (first (first kids)) c) (rest (first kids)))
      (#t (self (rest kids) c)))))

(def %py-kw-replace
  (fn (self kids c node)
    (if (null? kids) (list (pair c node))
      (if (= (first (first kids)) c)
        (pair (pair c node) (rest kids))
        (pair (first kids) (self (rest kids) c node))))))

(def %py-kw-insert
  (fn (self node cs)
    (if (null? cs)
      (pair #t (rest node))
      (let ((c (first cs)))
        (let ((kid (%py-kw-child (rest node) c)))
          (pair (first node)
            (%py-kw-replace (rest node) c
              (self (if (null? kid) (pair #f ()) kid) (rest cs)))))))))

(def %py-kw-codes
  (fn (self s i acc)
    (if (< i 0) acc
      (self s (- i 1) (pair (char->int (Str8 ref i s)) acc)))))

(def %py-kw-trie
  ((fn (self ks node)
     (if (null? ks) node
       (self (rest ks)
         (%py-kw-insert node (%py-kw-codes (first ks) (- (Str8 length (first ks)) 1) ())))))
   python-keywords (pair #f ())))

; The interpreted states: one closure per node, built bottom-up, each holding
; its own (code . state) table.  A state receives the NEXT character: a child
; for it is a transition; none, and a terminal accepts unless a name
; character follows (a longer identifier -- PY-NAME's match must win), a
; non-terminal rejects.  The walk per character is over that node's own
; children only: the root's sixteen first letters at a token start, one or
; two deeper in.
(def %py-kw-state
  (fn (kw-state node)
    (let ((terminal (first node))
          (kids ((fn (go ks acc)
                   (if (null? ks) acc
                     (go (rest ks) (pair (pair (first (first ks)) (kw-state (rest (first ks)))) acc))))
                 (rest node) ())))
      (fn (_ buffer score chr)
        ((fn (_ next)
            (match
              ((not (eq? next ())) next)
              (terminal (match
                 ((%py-name-rest? chr) ())
                 (#t (%seq (%buffer-unread buffer) (%score-set score 1 buffer)))))
              (#t ())))
          (%py-kw-child kids chr))))))

(def %py-kw-entry (%py-kw-state %py-kw-trie))

(def %py-t-kw
  (list
    (pair (lit analyse) %py-kw-entry)
    (pair (lit read)
      (fn (_ . args) (mk-tok-kw (buf-tok (first args)))))))
(%py-tok-type! "PY-KEYWORD" %py-t-kw)

; The compiled states: the same trie, one native state per node, generated
; as forms for compile-asm.  A node's children are its free variables, named
; from %py-kw-fvar-names in order (sixteen: the root's count).  The 31 leaves
; are ONE compiled state shared by all, with an empty fvar table: a terminal
; has no free variable.  Nested ifs, not match: the assembler lane has no
; match and refuses the form, which is also why the number states in
; %py-jit-compile! are spelled that way.
(def %py-kw-namechar-form
  (lit (or (and (>= chr 97) (<= chr 122))
           (and (>= chr 65) (<= chr 90))
           (or (= chr 95) (and (>= chr 48) (<= chr 57)))
           (< chr 0)
           (>= chr 128))))
(def %py-kw-accept-form
  (lit (%seq (%buffer-unread buffer) (%score-set score 1 buffer))))
(def %py-kw-fvar-names (lit (a b c d e f g h i j k l m n o p)))

(def %py-kw-tail-form
  (fn (_ terminal)
    (if terminal (list (lit if) %py-kw-namechar-form () %py-kw-accept-form) ())))

; (if (= chr c1) n1 (if (= chr c2) n2 ... tail))
(def %py-kw-dispatch-form
  (fn (self kids names tail)
    (if (null? kids) tail
      (list (lit if) (list (lit =) (lit chr) (first (first kids))) (first names)
        (self (rest kids) (rest names) tail)))))

(def %py-kw-fvars
  (fn (self kids names acc)
    (if (null? kids) acc
      (self (rest kids) (rest names) (pair (pair (first names) (rest (first kids))) acc)))))

; The shared compiled leaf, made fresh by each JIT attempt (native code is
; this process's alone, like every compiled state).
(def %py-kw-leaf (pair () ()))

(def %py-kw-compile
  (fn (kw-compile node)
    (if (if (first node) (null? (rest node)) #f)
      (first %py-kw-leaf)
      (let ((kids ((fn (go ks acc)
                     (if (null? ks) acc
                       (go (rest ks) (pair (pair (first (first ks)) (kw-compile (rest (first ks)))) acc))))
                   (rest node) ())))
        (%py-jit-keep!
          (compile-asm
            (list (lit fn) (lit (_ buffer score chr))
              (%py-kw-dispatch-form kids %py-kw-fvar-names (%py-kw-tail-form (first node))))
            (%py-kw-fvars kids %py-kw-fvar-names ())
            #t))))))

; --- PY-NAME: identifiers ------------------------------------------------------
; Keywords are PY-KEYWORD's, above, and take the tie by registration order;
; what reaches here is every name that is not one.
;
; A NUMBER RUN INTO A NAME is refused: `123z` is CPython's "invalid decimal
; literal", where `1if x else 2` reads as a number and a keyword.  PY-NUMBER's
; reader records where its token ended, and a name that starts at that same
; place is the refusal -- a keyword has its own reader, so it passes.  The
; record is (END . TEXT); python-tokenize clears it.
(def %py-number-end (pair -1 ()))
(def %py-number-ended!
  (fn (_ buffer text)
    (%seq (%set-first! %py-number-end (%cell-int (rest buffer)))
      (%set-rest! %py-number-end text))))
(def %py-number-run-into!
  (fn (_ buffer)
    (match
      ((= (%cell-int buffer) (first %py-number-end)) (%py-lex-refuse! (%py-literal-refusal (rest %py-number-end))))
      (#t ()))))
; CPython's word for the literal: hexadecimal, octal, binary, imaginary or
; decimal
(def %py-literal-refusal
  (fn (_ text)
    (def n (python-byte-len text))
    (def i (if (if (= (python-code-at text 0) 45) #t (= (python-code-at text 0) 43)) 1 0))
    (def c (if (%py-based-at? text i n) (python-code-at text (+ i 1)) 0))
    (Str8 append "invalid "
      (Str8 append
        (match
          ((if (= c 120) #t (= c 88)) "hexadecimal")
          ((if (= c 111) #t (= c 79)) "octal")
          ((if (= c 98) #t (= c 66)) "binary")
          ((if (= (python-code-at text (- n 1)) 106) #t (= (python-code-at text (- n 1)) 74))
            "imaginary")
          (#t "decimal"))
        " literal"))))

(def %py-name-body ())
(set! %py-name-body
  (fn (_ buffer score chr)
    (match
      ((%py-name-rest? chr) %py-name-body)
      (#t (%seq (%buffer-unread buffer) (%score-set score 1 buffer))))))

(def %py-t-name
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((%py-name-start? chr) %py-name-body) (#t ()))))
    (pair (lit read)
      (fn (_ . args)
        (%seq (%py-number-run-into! (first args))
          (mk-tok-name (buf-tok (first args))))))))
(%py-tok-type! "PY-NAME" %py-t-name)

; --- PY-NUMBER: integers and floats ------------------------------------------
; The value is kept as its SOURCE TEXT.  Python's int is arbitrary-precision and
; its float is IEEE 754, and which one a literal denotes is a question with a
; right answer that belongs to the evaluator -- a tokenizer that converts early
; has to know the tower, and gets `1_000` and `0x10` wrong quietly.
; AN EXPONENT IS PART OF THE LITERAL.  `1e10` is one number in Python, and a
; tokenizer without an exponent state hands the parser `1` followed by the
; name `e10` -- a silent wrong number when the parser copes and a confusing
; syntax error when it does not.  The path never sets a score until a digit
; follows the `e`, so `1e`, `1e+` and `12ea` reject the WHOLE number candidacy
; -- which is Python's answer too: `1e` is a SyntaxError, not `1` and a name.
;
; UNDERSCORES CONTINUE A NUMBER (`1_000.1_8`), loosely: the lexer accepts them
; anywhere between the digits and the value parser strips them.  Python is
; stricter (`1_` is an error); the looseness costs an accepted-then-mis-parsed
; literal nothing today because the parse strips exactly what this accepted.
(def %py-number-frac ())
(def %py-number-body ())
(def %py-number-exp-digits ())

; A j OR J ENDS THE LITERAL AS AN IMAGINARY, accepted INCLUDING the suffix:
; `2j`, `1.5j`, `1e3j`.  The parse strips it and builds the complex.
(set! %py-number-exp-digits
  (fn (_ buffer score chr)
    (match
      ((%py-digit? chr) %py-number-exp-digits)
      ((int= chr 95) %py-number-exp-digits)
      ((if (int= chr 106) #t (int= chr 74)) (%seq (%py-number-label! score 3) (%score-set score 1 buffer)))
      (#t (%seq (%buffer-unread buffer) (%seq (%py-number-label! score 2) (%score-set score 1 buffer)))))))

; After the `e`: an optional sign, then at least one digit.
(def %py-number-exp-first
  (fn (_ buffer score chr)
    (if (%py-digit? chr) %py-number-exp-digits ())))

(def %py-number-exp-sign
  (fn (_ buffer score chr)
    (if (%py-digit? chr)
      %py-number-exp-digits
      (if (if (int= chr 43) #t (int= chr 45)) %py-number-exp-first ()))))

(set! %py-number-frac
  (fn (_ buffer score chr)
    (match
      ((%py-digit? chr) %py-number-frac)
      ((int= chr 95) %py-number-frac)
      ((if (int= chr 101) #t (int= chr 69)) %py-number-exp-sign)
      ((if (int= chr 106) #t (int= chr 74)) (%seq (%py-number-label! score 3) (%score-set score 1 buffer)))
      (#t (%seq (%buffer-unread buffer) (%seq (%py-number-label! score 2) (%score-set score 1 buffer)))))))

(set! %py-number-body
  (fn (_ buffer score chr)
    (match
      ((%py-digit? chr) %py-number-body)
      ((int= chr 95) %py-number-body)
      ((int= chr 46) %py-number-frac)
      ((if (int= chr 101) #t (int= chr 69)) %py-number-exp-sign)
      ((if (int= chr 106) #t (int= chr 74)) (%seq (%py-number-label! score 3) (%score-set score 1 buffer)))
      (#t (%seq (%buffer-unread buffer) (%seq (%py-number-label! score 1) (%score-set score 1 buffer)))))))

; 0x 0o 0b: a zero, the base letter, then that base's digits (underscores
; allowed).  The parse reads the base back off the text.
(def %py-number-based ())
(set! %py-number-based
  (fn (_ buffer score chr)
    (if (match
          ((%py-digit? chr) #t)
          ((if (>= chr 97) (<= chr 102) #f) #t)
          ((if (>= chr 65) (<= chr 70) #f) #t)
          (#t (int= chr 95)))
      %py-number-based
      (%seq (%buffer-unread buffer) (%seq (%py-number-label! score 4) (%score-set score 1 buffer))))))
(def %py-number-base-first
  (fn (_ buffer score chr)
    (if (match
          ((%py-digit? chr) #t)
          ((if (>= chr 97) (<= chr 102) #f) #t)
          ((>= chr 65) (<= chr 70))
          (#t #f))
      %py-number-based
      ())))
; After a leading 0: x/X o/O b/B open a based literal; otherwise the body.
(def %py-number-zero
  (fn (_ buffer score chr)
    (if (match
          ((int= chr 120) #t)
          ((int= chr 88) #t)
          ((int= chr 111) #t)
          ((int= chr 79) #t)
          ((int= chr 98) #t)
          (#t (int= chr 66)))
      %py-number-base-first
      (%py-number-body buffer score chr))))

; A LEADING DOT STARTS A FLOAT (`.1`), but only when a digit follows: the
; entry moves through this state without setting a score, so a bare `.` or
; `.method` rejects the number candidacy and PY-OP's one-character match wins.
(def %py-number-dot-first
  (fn (_ buffer score chr)
    (if (%py-digit? chr) %py-number-frac ())))

; A SIGNED LITERAL IS CLAIMED HERE, AND THAT IS NOT WHAT PYTHON MEANS BY IT.
;
; The sexp integer type accepts a leading + or -, so on `a+2` it matches `+2`
; -- two characters -- and outscores PY-OP matching `+` as one.  The winning
; type's reader is the engine's, so the operator vanishes and a bare integer
; lands in the stream.  A single-character operator type cannot win that race.
;
; So this type matches the sign too, ties on length, and takes it.  The sign is
; then split back off in python/parse.x when the token appears in OPERATOR
; position -- which is where Python decides it: `a-3` is three tokens and `-3`
; alone is one, and only the grammar knows which it is looking at.  Doing it
; here would need the tokenizer to know whether an operand is pending, which is
; precisely the knowledge a tokenizer does not have.
;
; A sign NOT followed by a digit rejects, so `a + b` still reaches PY-OP.
(def %py-number-signed ())
(set! %py-number-signed
  (fn (_ buffer score chr)
    ; a signed zero may open a based literal: -0x10
    (if (int= chr 48) %py-number-zero
      (if (%py-digit? chr) %py-number-body ()))))

(def %py-t-number
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match
          ((int= chr 48) %py-number-zero)
          ((%py-digit? chr) %py-number-body)
          ((int= chr 46) %py-number-dot-first)
          ((match ((int= chr 43) #t) (#t (int= chr 45))) %py-number-signed)
          (#t ()))))
    (pair (lit read)
      (fn (_ . args)
        (let ((text (buf-tok (first args))))
          (let ((k (%py-read-number-label args)))
            (let ((v (if (null? k) (%py-number-label-of-text text) k)))
              (%seq (%py-leading-zeros! text v)
                (%seq (%py-number-ended! (first args) text)
                  (mk-tok-number text v))))))))))

; A DECIMAL INTEGER MAY NOT OPEN WITH A ZERO unless it is all zeros: 01 is a
; SyntaxError in Python 3, where 00 and 0_0 are 0.  A float, an imaginary and a
; based literal may, so only label 1 is asked.
(def %py-leading-zeros!
  (fn (_ text v)
    (if (if (= v 1) (%py-zero-led? text) #f)
      (%py-lex-refuse!
        "leading zeros in decimal integer literals are not permitted; use an 0o prefix for octal integers")
      ())))
(def %py-zero-led?
  (fn (_ s)
    (let ((n (python-byte-len s)))
      (let ((i (let ((c0 (python-code-at s 0))) (if (if (= c0 45) #t (= c0 43)) 1 0))))
        (if (if (< i n) (= (python-code-at s i) 48) #f)
          (%py-nonzero-digit? s (+ i 1) n)
          #f)))))
(def %py-nonzero-digit?
  (fn (self s i n)
    (if (>= i n)
      #f
      (let ((c (python-code-at s i)))
        (if (if (>= c 49) (<= c 57) #f) #t (self s (+ i 1) n))))))
(%py-tok-type! "PY-NUMBER" %py-t-number)

; --- PY-STRING: 'single' and "double" ----------------------------------------
; TWO FIXED STATES, one per quote, rather than one state closed over the quote
; character.  A closure per string would be built once, which is harmless; ash
; builds one per CHARACTER, which is not.  Two states cost two definitions and
; allocate nothing.
;
; A backslash escapes the next character, including the quote and including a
; backslash, so the escape state is where `\\` stops swallowing the terminator.
(def %py-sq-body ())
(def %py-sq-esc ())
(def %py-dq-body ())
(def %py-dq-esc ())

(set! %py-sq-esc (fn (_ buffer score chr) %py-sq-body))
(set! %py-sq-body
  (fn (_ buffer score chr)
    (match ((int= chr 39) (%score-set score 1 buffer)) ((int= chr 92) %py-sq-esc) (#t %py-sq-body))))

(set! %py-dq-esc (fn (_ buffer score chr) %py-dq-body))
(set! %py-dq-body
  (fn (_ buffer score chr)
    (if (int= chr 34)
      (%score-set score 1 buffer)
      (if (int= chr 92) %py-dq-esc %py-dq-body))))

; The lexeme still carries its quotes and its backslashes; `read` strips the
; first and interprets the second.
; Built with Str8 appends rather than a char list and a conversion.  The
; list->string spelling ash uses (%cvt l %string) hands back nil here, and a
; string reader that silently produces nothing is worse than one that is slow:
; these are string LITERALS, so the quadratic append is over a handful of
; characters.
; THE ESCAPES PYTHON HAS: \n \t \r \\ \' \" \a \b \f \v \0, octal \ooo (one to
; three digits), hex \xhh -- each a CODE POINT, spelled back as text through
; the engine's int->char door so \xff is the two-byte character it is, not
; a stray byte.  An escape Python does not know (\z) is kept verbatim,
; backslash and all, which is Python's rule too.
(def %py-int->char int->char)
; THE CONVERSION CANNOT RUN INSIDE A READ HANDLER -- (%cvt l %string) hands
; back nil there (the reason the old decoder was built on Str8 appends) --
; so the 256 one-character strings a byte-sized code point can name are
; built ONCE, here, at load time, and the decoder indexes them.  A larger code
; point has no string to index; %py-esc-cp hands over its utf-8 instead.
(def %py-cp-strs
  (do
    (def go
      (fn (self n acc)
        (if (< n 0) acc
          (self (- n 1) (pair (python-list->string (list (%py-int->char n))) acc)))))
    (go 255 ())))
(def %py-cp->str (fn (_ n) (List ref n %py-cp-strs)))
(def python-hexval
  (fn (_ c)
    (match
      ((if (>= c 48) (<= c 57) #f) (- c 48))
      ((if (>= c 97) (<= c 102) #f) (- c 87))
      ((if (>= c 65) (<= c 70) #f) (- c 55))
      (#t ()))))

; A BYTES LITERAL'S \xhh IS ONE BYTE, not a code point: b'\xff' has length
; 1.  The engine's byte packer (bytes ->str: one byte per character, low
; byte) is a prim with no x-lang dispatch, so it is safe here -- but the
; table is still built at load, like %py-cp-strs, and indexed by the decoder.
(def %py-bytes->str (prim-ref (lit bytes) (lit ->str)))
(def %py-byte-strs
  (do
    (def go
      (fn (self n acc)
        (if (< n 0) acc
          (self (- n 1) (pair (%py-bytes->str (list (%py-int->char n))) acc)))))
    (go 255 ())))
(def %py-byte->str (fn (_ n) (List ref n %py-byte-strs)))

; A NUL NAMED BY AN ESCAPE IS PARKED, NOT RAISED.  The reason is the one
; %py-note-ind-error! gives above: a raise crossing the C reader boundary
; reaches the guard with its payload gone, so a read handler cannot report
; anything itself.  The escape decodes to the empty string it always decoded
; to; what is new is the note, which python-tokenize turns into the ValueError
; bytes() already raises -- once reading is over and x is driving again.
;
; WHY REFUSE AT ALL: a string on this platform is a C string, by an engine
; GUARANTEE rather than an accident (str/nul-terminated), so `Str8 append`
; drops a NUL and everything after it in the same literal.  b'\x00\x01' was
; b'' and 'a\x00b' was 'ab', with nothing said.  docs/nul-and-the-string-layer.md
; is why that is the end of it and not the start of a fix.
;
; A CODE POINT PAST A BYTE LEAVES AS ITS UTF-8, a byte list the literal's
; accumulator takes as it is: there is no one-character string to index, and
; the conversion that would build one answers nil in a read handler.
(def %py-esc-cp
  (fn (_ v raw?)
    (match
      ((= v 0) (list 0))
      (raw? (%py-byte->str v))
      ((< v 256) (%py-cp->str v))
      (#t (ps-enc1 v)))))

; raw? decodes \xhh and octal escapes to raw bytes (bytes literals) rather
; than code points (str literals)
; A BYTES LITERAL DECODES TO BYTES.  Same walk as %py-unescape below and the
; same %py-esc-at underneath it; what differs is the accumulator, which is a
; list of ints and can therefore hold a zero.  A piece comes back as text
; unless it IS a zero, in which case it comes back as a byte list already.
(def %py-unescape-bytes (fn (_ s) (%py-unescape-u8 s #t)))
; A str LITERAL LEAVES AS UTF-8 TOO, and the parser decodes it to code points
; once, at parse time.  Doing it here would need python/str.x, which imports
; this file; doing it at run time would decode the same literal on every
; evaluation.  The bytes are the same bytes either way -- what differs is only
; what the parser makes of them.
(def %py-unescape-cps (fn (_ s) (%py-unescape-u8 s #f)))
(def %py-unescape-u8
  (fn (_ s raw?)
    (def len (Str8 length s))
    (def %go
      (fn (self i acc)
        (if (>= i len)
          (List reverse acc)
          (if (if (= (char->int (Str8 ref i s)) 92) (< (+ i 1) len) #f)
            (let ((r (%py-esc-at s i len raw?)))
              (self (first r) (%py-piece-onto (rest r) acc)))
            (self (+ i 1) (pair (char->int (Str8 ref i s)) acc))))))
    (%go 0 ())))

(def %py-piece-onto
  (fn (_ piece acc)
    (if (pair? piece)
      (%py-onto-rev piece acc)
      (%py-str-onto piece 0 (Str8 length piece) acc))))
(def %py-onto-rev
  (fn (self l acc) (if (null? l) acc (self (rest l) (pair (first l) acc)))))
(def %py-str-onto
  (fn (self s i n acc)
    (if (>= i n) acc
      (self s (+ i 1) n (pair (char->int (Str8 ref i s)) acc)))))

(def %py-unescape
  (fn (_ s raw?)
    (def len (Str8 length s))
    (def %go
      (fn (self i acc)
        (if (>= i len)
          acc
          (if (if (= (char->int (Str8 ref i s)) 92) (< (+ i 1) len) #f)
            (let ((r (%py-esc-at s i len raw?)))
              (self (first r) (Str8 append acc (rest r))))
            (self (+ i 1) (Str8 append acc (Str8 sub i 1 s)))))))
    (%go 0 "")))

; One escape at index i (which holds the backslash): (next-index . text).
; The value of k hex digits starting at j, or nil when fewer than k are there.
(def %py-hex-run
  (fn (self s j end k acc)
    (match
      ((= k 0) acc)
      ((>= j end) ())
      (#t
        (let ((d (python-hexval (char->int (Str8 ref j s)))))
          (if (null? d) () (self s (+ j 1) end (- k 1) (+ (* acc 16) d))))))))

; \u or \U at i: the escape's code point and where the literal resumes, or the
; two characters as written when the digits are short or name no code point.
(def %py-esc-hexcp
  (fn (_ s i len k)
    (let ((v (%py-hex-run s (+ i 2) len k 0)))
      (match
        ((null? v)
          (%py-esc-refused s i
            (%py-unicode-escape
              (if (= k 4) "truncated \\uXXXX escape" "truncated \\UXXXXXXXX escape"))))
        ((> v 1114111)
          (%py-esc-refused s i (%py-unicode-escape "illegal Unicode character")))
        (#t (pair (+ i (+ 2 k)) (%py-esc-cp v #f)))))))

; A REFUSAL IN A READ HANDLER IS PARKED, as an indentation error is: a read
; handler cannot raise (see %py-note-ind-error!), so the first refusal is
; recorded here and python-tokenize raises it as the SyntaxError CPython raises
; once reading is over.  A malformed escape, a bad number and a character no
; type takes all come this way.
(def %py-lex-error (pair () ()))
(def %py-lex-refuse!
  (fn (_ msg)
    (if (null? (first %py-lex-error)) (%set-first! %py-lex-error msg) ())))

; A malformed escape reads on as the two characters it was, and is refused.
(def %py-esc-refused
  (fn (_ s i msg) (%seq (%py-lex-refuse! msg) (pair (+ i 2) (Str8 sub i 2 s)))))
(def %py-unicode-escape
  (fn (_ why) (Str8 append "(unicode error) 'unicodeescape' codec can't decode bytes: " why)))

(def %py-esc-at
  (fn (_ s i len raw?)
    (def at (fn (_ k) (char->int (Str8 ref k s))))
    (def code (at (+ i 1)))
    (def simple
      (fn (_ t) (pair (+ i 2) t)))
    (match
      ((= code 10) (pair (+ i 2) ""))
      ((= code 110) (simple "\n"))
      ((= code 116) (simple "\t"))
      ((= code 114) (simple "\r"))
      ((= code 92) (simple "\\"))
      ((= code 39) (simple "'"))
      ((= code 34) (simple "\""))
      ((= code 97) (simple (%py-cp->str 7)))
      ((= code 98) (simple (%py-cp->str 8)))
      ((= code 102) (simple (%py-cp->str 12)))
      ((= code 118) (simple (%py-cp->str 11)))
      ((= code 120)
        (let ((h1 (if (< (+ i 2) len) (python-hexval (at (+ i 2))) ()))
              (h2 (if (< (+ i 3) len) (python-hexval (at (+ i 3))) ())))
          ; fewer than two hex digits is refused, each literal type in its words
          (if (if (null? h1) #t (null? h2))
            (%py-esc-refused s i
              (if raw?
                "(value error) invalid \\x escape"
                (%py-unicode-escape "truncated \\xXX escape")))
            (let ((v (+ (* h1 16) h2)))
              (pair (+ i 4) (%py-esc-cp v raw?))))))
      ; \u with four hex digits and \U with eight name a code point in a str
      ; literal; in a bytes literal neither is an escape, and falls to the last
      ; arm with every other unknown one.  A short or out-of-range escape is a
      ; SyntaxError, parked until reading is over (%py-esc-refused).
      ((if raw? #f (= code 117)) (%py-esc-hexcp s i len 4))
      ((if raw? #f (= code 85)) (%py-esc-hexcp s i len 8))
      ((if (>= code 48) (<= code 55) #f)
        (let ((d1 (- code 48)))
          (let ((n2 (if (if (< (+ i 2) len) (if (>= (at (+ i 2)) 48) (<= (at (+ i 2)) 55) #f) #f) 1 0)))
            (let ((n3 (if (if (= n2 1) (if (< (+ i 3) len) (if (>= (at (+ i 3)) 48) (<= (at (+ i 3)) 55) #f) #f) #f) 1 0)))
              (let ((v (if (= n2 0) d1
                         (if (= n3 0) (+ (* d1 8) (- (at (+ i 2)) 48))
                           (+ (* (+ (* d1 8) (- (at (+ i 2)) 48)) 8) (- (at (+ i 3)) 48))))))
                (pair (+ i (+ 2 (+ n2 n3))) (%py-esc-cp v raw?)))))))
      ; unknown: keep the backslash and the character, Python's rule
      (#t (pair (+ i 2) (Str8 sub i 2 s))))))
(def %py-string-read
  (fn (_ . args)
    (def raw (buf-tok (first args)))
    (def len (Str8 length raw))
    ; Drop the opening and closing quote; an unterminated string never reaches
    ; here, because its state never accepted.
    (mk-tok-string (%py-unescape-cps (Str8 sub 1 (- len 2) raw)))))

(def %py-t-sq
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr) (match ((int= chr 39) %py-sq-body) (#t ()))))
    (pair (lit read) %py-string-read)))
(%py-tok-type! "PY-SQ" %py-t-sq)

(def %py-t-dq
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr) (match ((int= chr 34) %py-dq-body) (#t ()))))
    (pair (lit read) %py-string-read)))
(%py-tok-type! "PY-DQ" %py-t-dq)

; --- an f-string's body: PEP 701 nesting ------------------------------------
; Since Python 3.12 a replacement field may hold any expression, a string in
; the f-string's own quote included: f"a{f"b{x}c"}d" is one literal.  So an
; f-string's body is not the plain body's run to the first quote: it is a
; stack of what the scan is inside, top first --
;   (L q)    the literal text of an f-string quoted by q; q ends it
;   (E p1 p2) a replacement field, p1 and p2 the last two codes seen;
;            `}` ends it, `{` opens a bracket, a quote opens a string
;   (B)      a brace inside a field (a dict, a set); `}` ends it
;   (S q)    a plain string inside a field; q ends it
;   (X)      the character after a backslash, whatever it is
; A quote in a field opens an f-string when the code before it is f or F, or
; r or R after f or F, and a plain string otherwise.  `{{` is the literal
; brace: a field whose first code is `{` is that escape, and the scan goes
; back to the text.  The literal is accepted when its own L is closed.  A
; triple-quoted f-string keeps the triple body, and a string inside a field
; is taken as single-quoted.
; THE CODE IS COPIED before a frame keeps it: the reader hands every state
; the one integer object, set afresh for each character (x-engine-c
; x-token.c, arg_chr), so a quote kept as that object would be the next
; character by the time it is compared.
(def %py-fb-step ())
(def %py-fb (fn (_ frames) (fn (_ buffer score chr) (%py-fb-step frames buffer score (+ chr 0)))))
(def %py-fb-quote? (fn (_ c) (if (= c 34) #t (= c 39))))
(def %py-fb-f? (fn (_ c) (match ((= c 102) #t) (#t (= c 70)))))
(def %py-fb-r? (fn (_ c) (if (= c 114) #t (= c 82))))
(def %py-fb-field (fn (_ p1 p2) (list (lit E) p1 p2)))
; Do the codes before a quote, last first, make it an f-string's?  The first
; of a field is the mark `new`, no code.
(def %py-fb-f-before?
  (fn (_ p1 p2)
    (match
      ((eq? p1 (lit new)) #f)
      ((%py-fb-f? p1) #t)
      ((%py-fb-r? p1) (%py-fb-f? p2))
      (#t #f))))
; FRAMES with a field on top remembering CHR as the last code seen
(def %py-fb-mark
  (fn (_ frames k chr p1)
    (if (eq? k (lit E))
      (pair (%py-fb-field chr (if (eq? p1 (lit new)) 0 p1)) (rest frames))
      frames)))

; The quote of the outermost f-string: its L is the bottom frame
(def %py-fb-outer
  (fn (_ frames) (if (null? (rest frames)) (first (rest (first frames))) (%py-fb-outer (rest frames)))))
; A quote in a field that is the outer f-string's own is the one place a
; pre-3.12 reader would have closed the literal.  If the input then ends
; before the literal closes, the literal is taken to the end anyway, so the
; field scanner reports f"{(1" as CPython does, "f-string: expecting '}'",
; not as an unreadable token.  A score set without returning it is what the
; reader takes at the end of input (x-token.c, EOF auto-score).
(def %py-fb-hold
  (fn (_ frames buffer score chr next)
    (if (= chr (%py-fb-outer frames)) (%seq (%score-set score 1 buffer) next) next)))

(set! %py-fb-step
  (fn (_ frames buffer score chr)
    (let ((top (first frames)) (below (rest frames)))
      (let ((k (first top)))
        (match
          ((eq? k (lit X)) (%py-fb below))
          ((eq? k (lit L))
            (match
              ((= chr (first (rest top)))
                (if (null? below) (%score-set score 1 buffer) (%py-fb below)))
              ((int= chr 92) (%py-fb (pair (list (lit X)) frames)))
              ((int= chr 123) (%py-fb (pair (list (lit E) (lit new) 0) frames)))
              (#t (%py-fb frames))))
          ((eq? k (lit S))
            (match
              ((= chr (first (rest top))) (%py-fb below))
              ((int= chr 92) (%py-fb (pair (list (lit X)) frames)))
              (#t (%py-fb frames))))
          ; a field or a brace in one
          (#t
            (let ((p1 (if (eq? k (lit E)) (first (rest top)) 0))
                  (p2 (if (eq? k (lit E)) (first (rest (rest top))) 0)))
              (match
                ; `{{`: the field never opened
                ((if (eq? p1 (lit new)) (int= chr 123) #f) (%py-fb below))
                ((int= chr 123) (%py-fb (pair (list (lit B)) (%py-fb-mark frames k 123 p1))))
                ((int= chr 125) (%py-fb below))
                ((%py-fb-quote? chr)
                  (%py-fb-hold frames buffer score chr
                    (%py-fb
                      (pair
                        (if (%py-fb-f-before? p1 p2)
                          (list (lit L) chr)
                          (list (lit S) chr))
                        (%py-fb-mark frames k chr p1)))))
                (#t (%py-fb (%py-fb-mark frames k chr p1)))))))))))
; --- PY-PSQ / PY-PDQ: prefixed literals, r u b f in either case ---------------
; ONE type per quote for every prefix: the prefix letters and the quote are
; matched here, the BODY is the string types' own states reused as-is --
; escapes, terminators and scoring stay one implementation -- and the READ
; handler reads the prefix back off the lexeme to decide what the literal is:
; b a bytes value, f an f-string, r a RAW body (no escape processing), u a
; plain string.  A letter followed by anything else rejects, and PY-NAME's
; match wins: `b = 1` still parses, and so does `br = 1`.
;
; A SECOND LETTER IS WHAT PYTHON PAIRS, and only that: r with b or f, in
; either case and either order.  The state after the first letter is the one
; that says which second letters it takes, so br'' and rb'' lex and bu'' does
; not -- a read handler cannot say so itself, because a raise crossing the C
; reader loses its payload (see %py-note-ind-error!).
; After the prefix letter, a quote opens a body -- and a SECOND quote is
; either the empty literal (f'' -- accept, giving the next character back)
; or, with a third, a triple-quoted body.
(def %py-psq-q2
  (fn (_ buffer score chr)
    (if (int= chr 39) %py-tsq-body (%seq (%buffer-unread buffer) (%score-set score 1 buffer)))))
(def %py-psq-q1
  (fn (_ buffer score chr) (if (int= chr 39) %py-psq-q2 (%py-sq-body buffer score chr))))
; an f-string's: the empty one, a triple, or the nesting body
(def %py-psq-fq1
  (fn (_ buffer score chr)
    (if (int= chr 39) %py-psq-q2 ((%py-fb (list (list (lit L) 39))) buffer score chr))))
(def %py-psq-fquote
  (fn (_ buffer score chr) (if (int= chr 39) %py-psq-fq1 ())))
(def %py-psq-quote
  (fn (_ buffer score chr) (if (int= chr 39) %py-psq-q1 ())))
(def %py-psq-after-bf
  (fn (_ buffer score chr)
    (match
      ((int= chr 39) %py-psq-q1)
      ((%py-prefix-r? chr) %py-psq-quote)
      (#t ()))))
(def %py-psq-after-f
  (fn (_ buffer score chr)
    (match
      ((int= chr 39) %py-psq-fq1)
      ((%py-prefix-r? chr) %py-psq-fquote)
      (#t ()))))
(def %py-psq-after-r
  (fn (_ buffer score chr)
    (match
      ((int= chr 39) %py-psq-q1)
      ((%py-fb-f? chr) %py-psq-fquote)
      ((%py-prefix-bf? chr) %py-psq-quote)
      (#t ()))))
(def %py-psq-start
  (fn (_ buffer score chr)
    (match
      ((%py-fb-f? chr) %py-psq-after-f)
      ((%py-prefix-bf? chr) %py-psq-after-bf)
      ((%py-prefix-r? chr) %py-psq-after-r)
      ((%py-prefix-u? chr) %py-psq-quote)
      (#t ()))))
(def %py-pdq-q2
  (fn (_ buffer score chr)
    (if (int= chr 34) %py-tdq-body (%seq (%buffer-unread buffer) (%score-set score 1 buffer)))))
(def %py-pdq-q1
  (fn (_ buffer score chr) (if (int= chr 34) %py-pdq-q2 (%py-dq-body buffer score chr))))
(def %py-pdq-fq1
  (fn (_ buffer score chr)
    (if (int= chr 34) %py-pdq-q2 ((%py-fb (list (list (lit L) 34))) buffer score chr))))
(def %py-pdq-fquote
  (fn (_ buffer score chr) (if (int= chr 34) %py-pdq-fq1 ())))
(def %py-pdq-quote
  (fn (_ buffer score chr) (if (int= chr 34) %py-pdq-q1 ())))
(def %py-pdq-after-bf
  (fn (_ buffer score chr)
    (match
      ((int= chr 34) %py-pdq-q1)
      ((%py-prefix-r? chr) %py-pdq-quote)
      (#t ()))))
(def %py-pdq-after-f
  (fn (_ buffer score chr)
    (match
      ((int= chr 34) %py-pdq-fq1)
      ((%py-prefix-r? chr) %py-pdq-fquote)
      (#t ()))))
(def %py-pdq-after-r
  (fn (_ buffer score chr)
    (match
      ((int= chr 34) %py-pdq-q1)
      ((%py-fb-f? chr) %py-pdq-fquote)
      ((%py-prefix-bf? chr) %py-pdq-quote)
      (#t ()))))
(def %py-pdq-start
  (fn (_ buffer score chr)
    (match
      ((%py-fb-f? chr) %py-pdq-after-f)
      ((%py-prefix-bf? chr) %py-pdq-after-bf)
      ((%py-prefix-r? chr) %py-pdq-after-r)
      ((%py-prefix-u? chr) %py-pdq-quote)
      (#t ()))))

; The letters, and which may follow which: Python pairs r with b or f, in
; either case and either order, and u pairs with nothing.
(def %py-prefix-r? (fn (_ c) (match ((int= c 114) #t) (#t (int= c 82)))))
(def %py-prefix-u? (fn (_ c) (match ((int= c 117) #t) (#t (int= c 85)))))
(def %py-prefix-bf?
  (fn (_ c)
    (match ((int= c 98) #t) ((int= c 66) #t) ((int= c 102) #t) (#t (int= c 70)))))
(def %py-prefix-char?
  (fn (_ c)
    (match
      ((%py-prefix-bf? c) #t)
      ((%py-prefix-r? c) #t)
      (#t (%py-prefix-u? c)))))

; Is this letter in the prefix, in either case?
(def %py-prefix-has?
  (fn (self s n lo up)
    (if (= n 0)
      #f
      (let ((c (char->int (Str8 ref (- n 1) s))))
        (if (if (= c lo) #t (= c up)) #t (self s (- n 1) lo up))))))

(def %py-prefixed-read
  (fn (_ . args)
    (def raw (buf-tok (first args)))
    (def len (Str8 length raw))
    ; one prefix letter or two, and everything after it is measured from there
    (def n (if (%py-prefix-char? (char->int (Str8 ref 1 raw))) 2 1))
    ; one quote or three: a triple-quoted lexeme is six quotes longer than its
    ; prefix and opens with three of the same
    (def triple
      (if (>= len (+ n 6))
        (if (= (char->int (Str8 ref n raw)) (char->int (Str8 ref (+ n 1) raw)))
          (= (char->int (Str8 ref (+ n 1) raw)) (char->int (Str8 ref (+ n 2) raw)))
          #f)
        #f))
    (def body
      (if triple
        (%py-crlf->lf (Str8 sub (+ n 3) (- len (+ n 6)) raw))
        (Str8 sub (+ n 1) (- len (+ n 2)) raw)))
    ; r says the body is its own text; b and f say what to make of it
    (def asis? (%py-prefix-has? raw n 114 82))
    (match
      ((%py-prefix-has? raw n 98 66)
        (mk-tok-bytes (if asis? (pb-of-str body) (%py-unescape-bytes body))))
      ; AN f-STRING BODY LEAVES AS BYTES, like every other string token, even
      ; though its scanner wants a platform string and the parser hands it one.
      ; %py-unescape would build that string directly and is the shorter road,
      ; but it accumulates with Str8 -- so a zero byte in the body would vanish
      ; there, along with the rest of the literal, which is the exact failure
      ; this carrier exists to end.  Going out as bytes means the parser's
      ; crossing REFUSES instead, and says which literal it was about.
      ((%py-prefix-has? raw n 102 70)
        (mk-tok-fstring (if asis? (pb-of-str body) (%py-unescape-cps body))))
      (#t (mk-tok-string (if asis? (pb-of-str body) (%py-unescape-cps body)))))))

(def %py-t-psq
  (list
    (pair (lit analyse)
      %py-psq-start)
    (pair (lit read) %py-prefixed-read)))
(def %py-t-pdq
  (list
    (pair (lit analyse)
      %py-pdq-start)
    (pair (lit read) %py-prefixed-read)))
(%py-tok-type! "PY-PSQ" %py-t-psq)
(%py-tok-type! "PY-PDQ" %py-t-pdq)

; --- PY-TSQ / PY-TDQ: triple-quoted strings ----------------------------------
; Three quotes open, three close, anything at all in between -- newlines
; included.  The single-quote type matches the same first character; when
; the second character is not a quote this type rejects and the single-quote
; type's match stands, and `''` (an empty single-quoted string) is the same
; story one character on.  A run of three or more closing quotes is Python's:
; the literal ends at the first three.  A BACKSLASH TAKES THE BYTE AFTER IT,
; so `'''a\''''` is `a'` -- the escaped quote neither closes the literal nor
; counts toward the three that do.  A raw string's backslash keeps its quote
; from closing it too, as Python's does, and stays in the text.
(def %py-tsq-body ())
(def %py-tsq-c1 ())
(def %py-tsq-c2 ())
(def %py-tsq-esc ())
(set! %py-tsq-body
  (fn (_ buffer score chr)
    (match ((int= chr 39) %py-tsq-c1) ((int= chr 92) %py-tsq-esc) (#t %py-tsq-body))))
(set! %py-tsq-c1
  (fn (_ buffer score chr)
    (match ((int= chr 39) %py-tsq-c2) ((int= chr 92) %py-tsq-esc) (#t %py-tsq-body))))
(set! %py-tsq-c2
  (fn (_ buffer score chr)
    (match ((int= chr 39) (%score-set score 1 buffer)) ((int= chr 92) %py-tsq-esc) (#t %py-tsq-body))))
(set! %py-tsq-esc (fn (_ buffer score chr) %py-tsq-body))
(def %py-tsq-o3 (fn (_ buffer score chr) (if (int= chr 39) %py-tsq-body ())))
(def %py-tsq-o2 (fn (_ buffer score chr) (if (int= chr 39) %py-tsq-o3 ())))

(def %py-tdq-body ())
(def %py-tdq-c1 ())
(def %py-tdq-c2 ())
(def %py-tdq-esc ())
(set! %py-tdq-body
  (fn (_ buffer score chr)
    (match ((int= chr 34) %py-tdq-c1) ((int= chr 92) %py-tdq-esc) (#t %py-tdq-body))))
(set! %py-tdq-c1
  (fn (_ buffer score chr)
    (match ((int= chr 34) %py-tdq-c2) ((int= chr 92) %py-tdq-esc) (#t %py-tdq-body))))
(set! %py-tdq-c2
  (fn (_ buffer score chr)
    (match ((int= chr 34) (%score-set score 1 buffer)) ((int= chr 92) %py-tdq-esc) (#t %py-tdq-body))))
(set! %py-tdq-esc (fn (_ buffer score chr) %py-tdq-body))
(def %py-tdq-o3 (fn (_ buffer score chr) (if (int= chr 34) %py-tdq-body ())))
(def %py-tdq-o2 (fn (_ buffer score chr) (if (int= chr 34) %py-tdq-o3 ())))

; A CR or CRLF inside the literal is a newline, Python's line-ending rule.
(def %py-crlf->lf
  (fn (_ s)
    (def n (Str8 length s))
    (def go
      (fn (self i acc)
        (if (>= i n)
          acc
          (let ((c (char->int (Str8 ref i s))))
            (if (= c 13)
              (self (if (if (< (+ i 1) n) (= (char->int (Str8 ref (+ i 1) s)) 10) #f) (+ i 2) (+ i 1))
                (Str8 append acc "\n"))
              (self (+ i 1) (Str8 append acc (Str8 sub i 1 s))))))))
    (if (null? (Str8 index-of (%py-cp->str 13) s)) s (go 0 ""))))

(def %py-triple-read
  (fn (_ . args)
    (def raw (buf-tok (first args)))
    (def len (Str8 length raw))
    (mk-tok-string (%py-unescape-cps (%py-crlf->lf (Str8 sub 3 (- len 6) raw))))))

(def %py-t-tsq
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr) (match ((int= chr 39) %py-tsq-o2) (#t ()))))
    (pair (lit read) %py-triple-read)))
(def %py-t-tdq
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr) (match ((int= chr 34) %py-tdq-o2) (#t ()))))
    (pair (lit read) %py-triple-read)))
(%py-tok-type! "PY-TSQ" %py-t-tsq)
(%py-tok-type! "PY-TDQ" %py-t-tdq)

; --- PY-OP: operators and delimiters -----------------------------------------
; LONGEST MATCH MATTERS AND IS EASY TO GET WRONG.  `//` is floor division and
; `/` is true division; `**` is power; `==` `!=` `<=` `>=` are comparisons and
; `=` is assignment.  A single-character-only operator type reads `a//b` as two
; divisions, which is not a syntax error -- it is silently different arithmetic.
;
; AND THE MATCH RUNS THREE CHARACTERS DEEP: `//=` `**=` `>>=` `<<=` are the
; augmented forms of the doubled operators, so a pair is not always the end.
;
; THE PATTERN IS ash's SH-OP, INCLUDING THE `(+ chr 0)`.  Two earlier attempts
; died here and both are worth recording:
;
;   Closing over `chr` DIRECTLY inside analyse killed the interpreter -- it
;   worked for `1 + 2` and crashed on `print(-3 + 5)`.  ash writes
;   `(%sh-op-double (+ chr 0))`, and the arithmetic is not decoration: it forces
;   a fresh immediate rather than capturing the callback's own value.
;
;   Building the pair matchers with `Analyser make-str-state` at registration
;   time crashed at LOAD, before a character was read.
;
; So: a top-level state builder, called once per operator token, capturing a
; copy.  One closure per token is what ash does and what the platform tolerates;
; one per character is not.
(def %py-op-start?
  (fn (_ c)
    ; + - * / % = < > ! ~ | ^ & , : . ; and @, which is a decorator here
    ; (Python's other @ is matrix multiply, which this runtime has no use
    ; for).  GENERATED from the code list -- and a match, not a chain of ifs
    ; nested through their else branches: one arm per code, flat, which is
    ; what the primitive is for.  A hand-nested predicate of this STRUCTURE
    ; is paren-balanced and silently wrong, which is how x-python#40 reached CI
    ; red.
    (match
      ((int= c 43) #t)
      ((int= c 45) #t)
      ((int= c 42) #t)
      ((int= c 47) #t)
      ((int= c 37) #t)
      ((int= c 61) #t)
      ((int= c 60) #t)
      ((int= c 62) #t)
      ((int= c 33) #t)
      ((int= c 126) #t)
      ((int= c 124) #t)
      ((int= c 94) #t)
      ((int= c 38) #t)
      ((int= c 44) #t)
      ((int= c 58) #t)
      ((int= c 46) #t)
      ((int= c 59) #t)
      ((int= c 64) #t)
      (#t #f))))

; Which pairs extend: a second `=` (`:=` among them, the assignment
; expression), or one of the four doubled operators.
(def %py-op-pair?
  (fn (_ a b)
    (match
      ((= b 61)
        (match
          ((= a 61) #t)
          ((= a 58) #t)
          ((= a 33) #t)
          ((= a 60) #t)
          ((= a 62) #t)
          ((= a 43) #t)
          ((= a 45) #t)
          ((= a 42) #t)
          ((= a 47) #t)
          ((= a 37) #t)
          ((= a 124) #t)
          ((= a 38) #t)
          ((= a 64) #t)
          (#t (= a 94))))
      ; // ** << >> and the def's return-annotation arrow ->
      ((if (= a 47) (= b 47) #f) #t)
      ((if (= a 42) (= b 42) #f) #t)
      ((if (= a 60) (= b 60) #f) #t)
      ((if (= a 45) (= b 62) #f) #t)
      ((= a 62) (= b 62))
      (#t #f))))

(def %py-op-pairable?
  (fn (_ c)
    ; = ! < > / * + - %, | & ^ for |= &= ^=, @ for @=, and : for :=;
    ; generated, as above
    (match
      ((= c 64) #t)
      ((= c 61) #t)
      ((= c 58) #t)
      ((= c 33) #t)
      ((= c 60) #t)
      ((= c 62) #t)
      ((= c 47) #t)
      ((= c 42) #t)
      ((= c 43) #t)
      ((= c 45) #t)
      ((= c 37) #t)
      ((= c 124) #t)
      ((= c 38) #t)
      ((= c 94) #t)
      (#t #f))))

; Which pairs take a THIRD character.  Only the doubled four do, and the only
; third character is `=`: `//=` `**=` `>>=` `<<=`.  Nothing else triples --
; `==` is the whole operator, not the start of `===`.  Generated from the code
; list like the two predicates above, for the reason recorded there.
(def %py-op-triple?
  (fn (_ a b)
    (if (= a b)
      (match
        ((= a 47) #t)
        ((= a 42) #t)
        ((= a 62) #t)
        (#t (= a 60)))
      #f)))

; The third character is `=` and nothing else, so this state closes over
; nothing and is an ordinary global -- the pattern %py-sq-esc uses, and the one
; form of state the note above is not warning about.
(def %py-op-third
  (fn (_ buffer score chr)
    (if (int= chr 61)
      (%score-set score 1 buffer)
      (%seq (%buffer-unread buffer) (%score-set score 1 buffer)))))

(def %py-op-second
  (fn (_ c1)
    (fn (_ buffer score chr)
      (if (%py-op-pair? c1 chr)
        ; a pair that can triple keeps reading; every other pair is done
        (if (%py-op-triple? c1 chr)
          (%seq (%score-set score 1 buffer) %py-op-third)
          (%score-set score 1 buffer))
        (%seq (%buffer-unread buffer) (%score-set score 1 buffer))))))

(def %py-t-op
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match
          ((%py-op-start? chr) (match
             ((%py-op-pairable? chr) (%seq (%score-set score 1 buffer) (%py-op-second (+ chr 0))))
             (#t (%score-set score 1 buffer))))
          (#t ()))))
    (pair (lit read)
      (fn (_ . args) (mk-tok-op (buf-tok (first args)))))))
(%py-tok-type! "PY-OP" %py-t-op)

; --- Compiled analysers ------------------------------------------------------
;
; THE ANALYSERS RUN PER CHARACTER and they are the whole cost of lexing: at
; every token start each registered type's entry runs, and every character of
; every token runs the winning type's body state -- each call crossing the C/x
; boundary into an interpreted closure.  x/tool/compile's assembler lane
; (compile-asm) compiles an analyser to native code -- no toolchain -- so the
; hot path stops re-entering the interpreter.
;
; ADOPTION IS LAZY AND GUARDED, lib/x/hash/sha256.x's pattern.  Compiling the
; states costs seconds, so nothing happens until %py-jit-threshold bytes of
; source have passed through python-tokenize in this process; then ONE attempt,
; under a guard.  Any refusal -- a platform whose compile-asm predates fvar
; forwarding or the self-param rule, a host without native/jit -- pins `failed`
; and the interpreted base carries on.  THE INTERPRETER IS THE CONTRACT; the
; JIT is a cache of it.
;
; THE SWAP IS A SECOND BASE, because registration is write-once: re-registering
; a type name does not replace it (measured -- the first registration keeps
; winning).  So the attempt builds a fresh base with compiled entries and
; bodies, registered in the same order as the interpreted one, sharing the
; read handlers -- read runs once per token and stays interpreted -- and
; python-tokenize reads whichever base %py-active-raw holds.  The interpreted
; base is never touched, so a raise mid-way leaves it whole.
;
; A COMPILED STATE CAN HAND OFF TO AN INTERPRETED ONE: an fvar carries any
; object, including an interpreted closure (measured).  That is how the
; compiled string entries reach the interpreted escape states, and how the
; compiled PY-NL entry reaches the interpreted indentation machinery -- the
; rare paths stay interpreted, the per-character paths do not.  Only PY-OP's
; entry stays interpreted entirely: it builds a per-token lookahead closure,
; which is not the JIT's vocabulary.
;
; COMPILED SOURCES ARE INTEGER-ONLY.  Raw codepoints (32, not #\space); LITERAL
; signs (-1, never the house-style (- 0 1)) -- a compiled %score-set sign must
; be a literal integer.  A looping state returns its own self param (me ...),
; resolved as arg slot 0.  Every compile declares analyser mode (compile-asm's
; third argument), so a state with no free variable passes an empty fvar table.
(import x/tool/compile)

(def %py-jit (pair (lit off) ()))        ; off | active | failed
(def %py-jit-bytes (pair 0 ()))
(def %py-jit-threshold (pair 51200 ()))  ; bytes of source before one attempt
(def %py-active-raw (pair () ()))         ; what python-tokenize reads; %py-tok-reset! fills it
(def %py-cbase (pair () ()))             ; roots the compiled base's wrapper
; EVERY COMPILED STATE IS ROOTED HERE, and the reason is a segfault.  A
; compiled state reaches the states it hands off to through addresses BAKED
; into its machine code (asm-compile.x: "an fvar is baked as its object's
; ADDRESS"), and the collector cannot see an address inside code.  So a body
; state -- nb, wsc, nexpd, every node of the keyword trie -- was reachable
; only while %py-jit-compile!'s frame held it, and unreachable the moment
; the frame returned; the entry states survive through the second base's
; type structs, their targets did not.  The compile itself collects (the
; assembler sweeps every %asm-gc-window nodes), so states compiled AFTER the
; trie could free its children mid-attempt; small inputs then tokenized by
; luck and a larger one reused the freed memory and died.  Measured: an
; explicit (Heap collect) after the attempt killed `q qq` -- names, the
; e-name -> nb handoff.  Native code is this process's alone, so the list
; is a transient and %py-tok-reset! empties it with the base.
(def %py-jit-states (pair () ()))
; THE COMPILED STATES DECLARE LABELS ONLY WHERE THE LANE CAN SPELL IT.  A
; platform whose emitter has no %score-label! refuses
; the form, and the attempt runs under a guard that would pin `failed` for all
; of it -- so the attempt probes once and builds the number states with or
; without the declaration.  The cell holds the name the lane spells, or #f.
; The interpreted twins go through %py-number-label!, a no-op on such a platform.
(def %py-jit-number-labels (pair #f ()))
(def %py-jit-accept
  (fn (_ k)
    (if (first %py-jit-number-labels)
      (list (lit %seq) (list (first %py-jit-number-labels) (lit score) k) (lit (%score-set score 1 buffer)))
      (lit (%score-set score 1 buffer)))))
(def %py-jit-unread-accept
  (fn (_ k) (list (lit %seq) (lit (%buffer-unread buffer)) (%py-jit-accept k))))
(def %py-jit-keep!
  (fn (_ p) (%seq (%set-first! %py-jit-states (pair p (first %py-jit-states))) p)))

(def %py-hdl-of
  (fn (self hs k)
    (if (null? hs) ()
      (if (eq? (first (first hs)) k)
        (rest (first hs))
        (self (rest hs) k)))))

(def %py-jit-compile!
  (fn (_)
    ; The gate: one state in the form every state below takes -- analyser mode,
    ; a loop through the self param, a handoff through an fvar.  A platform that
    ; cannot compile it raises here, and the guard in %py-jit-tick! pins `failed`
    ; before anything is built.  The result is never called -- a direct call to
    ; an analyser state is outside the contract.
    (compile-asm
      (lit (fn (me buffer score chr) (if (= chr 32) me k)))
      (list (pair (lit k) 1))
      #t)
    ; each state rooted as it is made -- see %py-jit-states
    (def jc (fn (_ form fvars) (%py-jit-keep! (compile-asm form fvars #t))))
    ; can this lane spell a label?  (probed, never called -- see %py-jit-number-labels)
    (%set-first! %py-jit-number-labels
      (guard (e #f)
        (%seq (jc (lit (fn (_ buffer score chr) (%score-label! score 1))) ())
              (lit %score-label!))))
    ; -- body states --
    (def wsc
      (jc
        (lit (fn (me buffer score chr)
          (if (or (= chr 32) (= chr 9) (= chr 12))
            me
            (%seq (%buffer-unread buffer) (%score-set score -1 buffer)))))
        ()))
    (def cb
      (jc
        (lit (fn (me buffer score chr)
          (if (= chr 10)
            (%seq (%buffer-unread buffer) (%score-set score -1 buffer))
            me)))
        ()))
    (def bws
      (jc
        (lit (fn (me buffer score chr)
          (if (or (= chr 32) (= chr 9))
            me
            (if (or (= chr 10) (= chr 35))
              (%seq (%buffer-unread buffer) (%score-set score -1 buffer))
              ()))))
        ()))
    (def nb
      (jc
        (lit (fn (me buffer score chr)
          (if (or (and (>= chr 97) (<= chr 122))
                  (and (>= chr 65) (<= chr 90))
                  (= chr 95)
                  (and (>= chr 48) (<= chr 57))
                  (< chr 0)
                  (>= chr 128))
            me
            (%seq (%buffer-unread buffer) (%score-set score 1 buffer)))))
        ()))
    (def nexpd
      (jc
        (list (lit fn) (lit (me buffer score chr))
          (list (lit if) (lit (or (and (>= chr 48) (<= chr 57)) (= chr 95)))
            (lit me)
            (list (lit if) (lit (or (= chr 106) (= chr 74)))
              (%py-jit-accept 3)
              (%py-jit-unread-accept 2))))
        ()))
    (def nexpf
      (jc
        (lit (fn (_ buffer score chr)
          (if (and (>= chr 48) (<= chr 57)) k ())))
        (list (pair (lit k) nexpd))))
    (def nexps
      (jc
        (lit (fn (_ buffer score chr)
          (if (and (>= chr 48) (<= chr 57))
            k
            (if (or (= chr 43) (= chr 45)) f ()))))
        (list (pair (lit k) nexpd) (pair (lit f) nexpf))))
    ; NESTED IFS, NOT MATCH, in every compiled state from here down: the
    ; assembler lane has no match and REFUSES the form ("unsupported form:
    ; match"), and this function runs under a guard that pins `failed` on any
    ; raise -- so the three states that were written with match had pinned
    ; the whole JIT off, silently, since they were written.  The
    ; "compiled equals interpreted" spec held because nothing was compiled.
    (def nfrac
      (jc
        (list (lit fn) (lit (me buffer score chr))
          (list (lit if) (lit (or (and (>= chr 48) (<= chr 57)) (= chr 95)))
            (lit me)
            (list (lit if) (lit (or (= chr 101) (= chr 69)))
              (lit es)
              (list (lit if) (lit (or (= chr 106) (= chr 74)))
                (%py-jit-accept 3)
                (%py-jit-unread-accept 2)))))
        (list (pair (lit es) nexps))))
    (def nbody
      (jc
        (list (lit fn) (lit (me buffer score chr))
          (list (lit if) (lit (or (and (>= chr 48) (<= chr 57)) (= chr 95)))
            (lit me)
            ; a fraction or exponent marker continues the literal: which
            (list (lit if) (lit (or (= chr 46) (or (= chr 101) (= chr 69))))
              (lit (if (= chr 46) frac es))
              (list (lit if) (lit (or (= chr 106) (= chr 74)))
                (%py-jit-accept 3)
                (%py-jit-unread-accept 1)))))
        (list (pair (lit frac) nfrac) (pair (lit es) nexps))))
    (def ndotf
      (jc
        (lit (fn (_ buffer score chr)
          (if (and (>= chr 48) (<= chr 57)) frac ())))
        (list (pair (lit frac) nfrac))))
    (def nsigned
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 48)
            zero
            (if (and (>= chr 48) (<= chr 57)) body ()))))
        (list (pair (lit zero) %py-number-zero) (pair (lit body) nbody))))
    ; The escape states are interpreted and rare; each hands control back to
    ; the compiled body by evaluating its own global, which after adoption is
    ; only ever reached from here -- so the handoff is fvar out, global back.
    (def sqb
      (jc
        (lit (fn (me buffer score chr)
          (if (= chr 39)
            (%score-set score 1 buffer)
            (if (= chr 92) esc me))))
        (list (pair (lit esc) %py-sq-esc))))
    (def dqb
      (jc
        (lit (fn (me buffer score chr)
          (if (= chr 34)
            (%score-set score 1 buffer)
            (if (= chr 92) esc me))))
        (list (pair (lit esc) %py-dq-esc))))
    ; -- entry states: one per type, run at every token start --
    (def e-ws
      (jc
        (lit (fn (_ buffer score chr)
          (if (or (= chr 32) (= chr 9) (= chr 12))
            (%seq (%score-set score -1 buffer) k)
            ())))
        (list (pair (lit k) wsc))))
    (def e-comment
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 35)
            (%seq (%score-set score -1 buffer) k)
            ())))
        (list (pair (lit k) cb))))
    (def e-blank
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 10) k ())))
        (list (pair (lit k) bws))))
    (def e-nl
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 10) k ())))
        (list (pair (lit k) %py-nl-ws))))
    (def e-name
      (jc
        (lit (fn (_ buffer score chr)
          (if (or (and (>= chr 97) (<= chr 122))
                  (and (>= chr 65) (<= chr 90))
                  (= chr 95)
                  (< chr 0)
                  (>= chr 128))
            k
            ())))
        (list (pair (lit k) nb))))
    (def e-number
      (jc
        (lit (fn (_ buffer score chr)
          ; a digit: the leading zero has its own state, the rest the body
          (if (and (>= chr 48) (<= chr 57))
            (if (= chr 48) zero body)
            (if (= chr 46)
              dotf
              (if (or (= chr 43) (= chr 45)) signed ())))))
        ; the leading-zero state stays interpreted: it is rare (0x, 0o, 0b
        ; and plain zeros) and hands the digit run back to the compiled body
        (list (pair (lit zero) %py-number-zero) (pair (lit body) nbody)
          (pair (lit dotf) ndotf) (pair (lit signed) nsigned))))
    (def e-sq
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 39) k ())))
        (list (pair (lit k) sqb))))
    (def e-dq
      (jc
        (lit (fn (_ buffer score chr)
          (if (= chr 34) k ())))
        (list (pair (lit k) dqb))))
    (def e-close
      (jc
        (lit (fn (_ buffer score chr)
          (if (or (= chr 41) (= chr 93) (= chr 125))
            (%score-set score 1 buffer)
            ())))
        ()))
    (def e-open
      (jc
        (lit (fn (_ buffer score chr)
          (if (or (= chr 40) (= chr 91) (= chr 123))
            (%score-set score 1 buffer)
            ())))
        ()))
    ; every character, one long: it runs at every token start, so it is native
    (def e-bad
      (jc
        (lit (fn (_ buffer score chr) (if (= chr 10) () (%score-set score -1 buffer))))
        ()))
    ; -- the second base, same registration order as the interpreted one --
    (def b (Base make-tok))
    (def reg
      (fn (_ nm e hs)
        (let ((r (%py-hdl-of hs (lit read))))
          (Base make-type b nm
            (if (null? r)
              (list (pair (lit analyse) e))
              (list (pair (lit analyse) e) (pair (lit read) r)))))))
    (reg "PY-WS" e-ws %py-t-ws)
    ; a line continuation is rare and two characters long: interpreted here too
    (Base make-type b "PY-CONT" %py-t-cont)
    (reg "PY-COMMENT" e-comment %py-t-comment)
    (reg "PY-BLANK" e-blank %py-t-blank)
    (reg "PY-NL" e-nl %py-t-nl)
    ; the keyword trie: the shared leaf first, then one native state per node
    (%set-first! %py-kw-leaf
      (jc
        (list (lit fn) (lit (_ buffer score chr)) (%py-kw-tail-form #t))
        ()))
    (def e-kw (%py-kw-compile %py-kw-trie))
    (reg "PY-KEYWORD" e-kw %py-t-kw)
    (reg "PY-NAME" e-name %py-t-name)
    (reg "PY-NUMBER" e-number %py-t-number)
    (reg "PY-SQ" e-sq %py-t-sq)
    (reg "PY-DQ" e-dq %py-t-dq)
    ; bytes literals stay interpreted at entry: the b-prefix test runs once
    ; per token start and the body states are the compiled string bodies'
    ; interpreted twins, reached through the same globals either way
    (Base make-type b "PY-PSQ" %py-t-psq)
    (Base make-type b "PY-PDQ" %py-t-pdq)
    (Base make-type b "PY-TSQ" %py-t-tsq)
    (Base make-type b "PY-TDQ" %py-t-tdq)
    (Base make-type b "PY-OP" %py-t-op)
    (reg "PY-CLOSE" e-close %py-t-close)
    (reg "PY-OPEN" e-open %py-t-open)
    (reg "PY-BAD" e-bad %py-t-bad)
    (%set-first! %py-cbase b)
    (%py-own-head! b)
    (%set-first! %py-active-raw (Base raw-of b))))

(def %py-jit-tick!
  (fn (_ n)
    (if (eq? (first %py-jit) (lit off))
      (do
        (%set-first! %py-jit-bytes (+ (first %py-jit-bytes) n))
        (if (>= (first %py-jit-bytes) (first %py-jit-threshold))
          (%set-first! %py-jit
            (guard (_ (lit failed))
              (%seq (%py-jit-compile!) (lit active))))
          ()))
      ())))

; --- The driver --------------------------------------------------------------
; (Base raw-of ...) IS NOT OPTIONAL, and omitting it is a SEGFAULT rather than
; an error.  `make-type` takes the wrapped base object; `read-str` takes the raw
; one underneath it, and handed a wrapper it walks a pointer that is not there.
; ash/prims.x has the unwrap in `token-read-string` and it is the single line
; between a working tokenizer and a dead one.
; THE TRAILING SPACE IS LOAD-BEARING.  read-str drops an unterminated tail --
; lib/x/reader/lit-reader.x says so in as many words, "terminates its token at
; end-of-buffer (token-read-string drops an unterminated tail)" -- so a source
; ending in a name, a number or an operator loses its last token.  Both of the
; platform's own call sites append a delimiter for exactly this reason.  A
; space is safe: PY-WS discards it.
; The indentation stack is per-RUN state, so it is reset here rather than at
; load: two tokenize calls in one process must not share a stack.
; CARRIAGE RETURNS ARE NEWLINES in a source, as CPython reads one: \r\n and a
; lone \r both become \n before anything is lexed, string literals included --
; a CR inside '...' ends its line there too.  One pass over the bytes, packed
; once, and none at all for a source without a CR.
(def %py-source-lf
  (fn (_ s)
    (if (null? (Str8 index-of (%py-cp->str 13) s))
      s
      (pb->str (%py-lf-bytes (pb-of-str s) ())))))
(def %py-lf-bytes
  (fn (self l acc)
    (match
      ((null? l) (List reverse acc))
      ((= (first l) 13)
        (self (if (if (null? (rest l)) #f (= (first (rest l)) 10)) (rest (rest l)) (rest l))
          (pair 10 acc)))
      (#t (self (rest l) (pair (first l) acc))))))

; --- reading a large source in pieces ----------------------------------------
;
; A READ IS ONE C CALL, AND NOTHING IS FREED INSIDE IT.  A token costs some
; 4,000 objects interpreted (1,500 compiled), almost all of it garbage, and
; the collector may not run while the C reader holds what it has read (see
; %py-jit-states for the segfault that taught that).  So a 1,000-line module
; read in one call passed 4 GB before the parser's first collect.
;
; So a source past %py-chunk-min is read in PIECES, cut before a line that
; starts a statement at column 0, with a collect between pieces -- x is
; driving there, and the pieces read so far are rooted by this frame.  A
; piece that is not the last ends in a SENTINEL: a newline and a name on a
; line of their own.  That newline is the one the cut removed, at the same
; offset, so the piece reads it exactly as the whole source would -- the
; same newline, or the same closing of blocks, numbered with the same line.
; The cut was clean when the sentinel comes back last at the top level,
; right after that newline or the blocks it closed: a cut inside a string
; swallows it, one inside brackets nests it in a group, and one after a
; backslash joins it to the line before.  A cut that is not clean is moved
; to the next candidate further on and the piece read again.  The last piece
; is read as the whole source always was, with the space python-tokenize
; appends.
;
; THE SENTINEL ALONE IS NOT ENOUGH, and the first version proved it: a cut
; inside a docstring leaves its quotes unclosed, the reader gives the opening
; `"""` back as `""` and a `"`, and reads the rest of the docstring as code --
; whose last line can be the sentinel, clean.  So the cuts are found by
; %py-chunk-scan, which keeps them out of strings, comments and brackets, and
; the sentinel checks what that scan allowed.
;
; Each piece starts from the state a column-0 line has -- an empty
; indentation stack, no open group -- and counts its lines from the newlines
; before it.  What the pieces refused is kept across them (%py-lex-keep!).
; A nested read (an f-string's field, read while an outer read is running)
; is never cut; it is small, and the outer read's C frames are live.
(def %py-chunk-min 16384)
(def %py-chunk-sentinel "__x_py_chunk_end__")
(def %py-chunk-tail (Str8 append "\n" (Str8 append %py-chunk-sentinel " ")))

; a line a cut may come before: one that starts with a name or a decorator
(def %py-chunk-lead?
  (fn (_ c) (if (%py-name-start? c) #t (int= c 64))))

; the byte at I, or 0 past the end -- not -1, which %py-name-start? takes for
; a byte past 127, so the end of the source would start a statement
(def %py-byte-at
  (fn (_ s i n) (match ((int< i n) (char->int (str-byte-ref s i))) (#t 0))))

; WHERE A CUT MAY GO, found by a scan that knows only what can span a line:
; strings, comments and brackets.  From I, in MODE (0 code, 1 a one-line
; string, 2 a triple-quoted string, 3 a comment) with QC its quote byte and
; DEPTH the brackets open, the index of the first newline at or past LIM that
; ends a line in code outside every bracket and is followed by a statement
; line -- or -1.  A backslash skips the byte after it everywhere but a
; comment, which is a continuation in code and an escape in a string (a raw
; string's backslash still keeps its quote from closing it).  A one-line
; string a newline ends is left at that newline, as the reader leaves it.
; The sentinel still checks every cut this allows: this only keeps the cuts
; away from where a read would not end cleanly.
; the two bytes at J are both Q: with the one before, a triple quote
(def %py-chunk-triple?
  (fn (_ s j n q)
    (match ((int= (%py-byte-at s j n) q) (int= (%py-byte-at s (int+ j 1) n) q)) (#t #f))))

(def %py-chunk-scan
  (fn (self s i n lim depth mode qc)
    (match
      ((int< i n) ((fn (_ c i1)
           (match
          ((int= mode 3)
            (match ((int= c 10) (self s i n lim depth 0 0)) (#t (self s i1 n lim depth 3 0))))
          ((int< 0 mode)
            (match
              ((int= c 92) (self s (int+ i 2) n lim depth mode qc))
              ((int= mode 2)
                (match
                  ((int= c qc)
                    (match
                      ((%py-chunk-triple? s i1 n qc) (self s (int+ i 3) n lim depth 0 0))
                      (#t (self s i1 n lim depth 2 qc))))
                  (#t (self s i1 n lim depth 2 qc))))
              ((int= c qc) (self s i1 n lim depth 0 0))
              ((int= c 10) (self s i n lim depth 0 0))
              (#t (self s i1 n lim depth 1 qc))))
          ((int= c 10)
            (match
              ((int< 0 depth) (self s i1 n lim depth 0 0))
              ((int< i lim) (self s i1 n lim depth 0 0))
              ((%py-chunk-lead? (%py-byte-at s i1 n)) i)
              (#t (self s i1 n lim depth 0 0))))
          ((int= c 35) (self s i1 n lim depth 3 0))
          ((match ((int= c 34) #t) (#t (int= c 39)))
            (match
              ((%py-chunk-triple? s i1 n c) (self s (int+ i 3) n lim depth 2 c))
              (#t (self s i1 n lim depth 1 c))))
          ((int= c 92) (self s (int+ i 2) n lim depth 0 0))
          ((%py-open? c) (self s i1 n lim (int+ depth 1) 0 0))
          ((%py-close? c) (self s i1 n lim (match ((int< 0 depth) (int- depth 1)) (#t 0)) 0 0))
          (#t (self s i1 n lim depth 0 0))))
         (char->int (str-byte-ref s i)) (int+ i 1)))
      (#t -1))))

; the first cut at or past LIM in a source whose line ST starts in code
(def %py-chunk-cut
  (fn (_ s st lim n) (%py-chunk-scan s st n lim 0 0 0)))

; one read of SRC, its lines numbered after the L0 lines before it
(def %py-lex-one
  (fn (_ src l0)
    (%py-ind-reset!)
    (%set-first! %py-lex-error ())
    (%set-first! %py-number-end -1)
    (%set-first! %py-ln-src (list src))
    (%set-first! %py-ln-count (pair 0 l0))
    (tok-read-str (first %py-active-raw) src)))

; WHAT A READ IN PIECES REFUSED, as a whole read reports it: an indentation
; error anywhere, else the first refusal.  Each piece read cleanly adds its
; own; a piece read again with a further cut adds nothing.
(def %py-lex-ind-any (pair () ()))
(def %py-lex-first (pair () ()))
(def %py-lex-keep!
  (fn (_)
    (if (null? (first %py-ind-error)) () (%set-first! %py-lex-ind-any #t))
    (if (null? (first %py-lex-first)) (%set-first! %py-lex-first (first %py-lex-error)) ())))

; the last piece, read as the whole source always was
(def %py-lex-last
  (fn (_ src n st l0 acc)
    (let ((toks (%py-lex-one (Str8 append (Str8 sub st (int- n st) src) " ") l0)))
      (%py-lex-keep!)
      (%set-first! %py-ind-error (first %py-lex-ind-any))
      (%set-first! %py-lex-error (first %py-lex-first))
      ; a source read in pieces collects once more, for the last piece's
      ; garbage, before the parser's walks add their own to it
      (let ((all (python-rev-onto acc toks)))
        (if (int< 0 st) (python-gc-now!) ())
        all))))

; RTOKS, a piece's top-level tokens last first, ends in its sentinel
(def %py-chunk-clean?
  (fn (_ rtoks)
    (if (null? rtoks) #f
      (if (null? (rest rtoks)) #f
        (let ((s (first rtoks)) (t (first (first (rest rtoks)))))
          (if (eq? (first s) (lit tok-name))
            (if (Str8 =? (first (rest s)) %py-chunk-sentinel)
              (if (eq? t (lit tok-newline)) #t (eq? t (lit tok-block)))
              #f)
            #f))))))

; the source from ST on, L0 lines before it, ACC the tokens so far last first
(def %py-lex-from
  (fn (self src n st l0 acc)
    (let ((cut (if (int< (int- n st) (int* 2 %py-chunk-min)) -1
                 (%py-chunk-cut src st (int+ st %py-chunk-min) n))))
      (if (int< cut 0)
        (%py-lex-last src n st l0 acc)
        (%py-lex-piece src n st l0 acc cut)))))

(def %py-lex-piece
  (fn (self src n st l0 acc cut)
    (let ((rtoks (python-reverse
                   (%py-lex-one (Str8 append (Str8 sub st (int- cut st) src) %py-chunk-tail) l0))))
      (if (%py-chunk-clean? rtoks)
        (let ((acc (python-rev-onto (python-reverse (rest rtoks)) acc)))
          (%py-lex-keep!)
          (python-gc-now!)
          (%py-lex-from src n (int+ cut 1) (%py-ln-scan src st cut l0) acc))
        (let ((further (%py-chunk-cut src st (int+ cut %py-chunk-min) n)))
          (python-gc-now!)
          (if (int< further 0)
            (%py-lex-last src n st l0 acc)
            (self src n st l0 acc further)))))))

(def python-tokenize
  (fn (_ input)
    (%py-jit-tick! (Str8 length input))
    (let ((src (%py-source-lf input))
          (was-src (first %py-ln-src)) (was-count (first %py-ln-count)))
     (let ((toks (if (null? was-src)
                   (%seq (%set-first! %py-lex-ind-any ())
                     (%seq (%set-first! %py-lex-first ())
                       (%py-lex-from src (python-byte-len src) 0 0 ())))
                   (%py-lex-one (Str8 append src " ") 0))))
      (%set-first! %py-ln-src was-src)
      (%set-first! %py-ln-count was-count)
      (%py-lex-done toks)))))

; Reading is over and x is driving again, so this is where a parked error can
; finally be raised: an indentation error, or a refusal a read handler
; recorded (%py-lex-refuse!).
(def %py-lex-done
  (fn (_ toks)
    (match
      ((not (null? (first %py-ind-error)))
        (Err raise (lit indent)
          "unindent does not match any outer indentation level" ()))
      ((not (null? (first %py-lex-error)))
        (Err raise (lit syntax) (first %py-lex-error) ()))
      (#t toks))))

; --- PY-OPEN / PY-CLOSE: brackets are READ AS GROUPS -------------------------
;
; THE C READER DOES THE NESTING.  `(prim-ref 'tok 'read)` reads the next
; expression from the same buffer, and a `read` handler may call it -- so an
; opening bracket collects its own contents by recursing through the engine's
; own reader loop rather than by a matching pass in x afterwards.  This is what
; x-sweet's curly reader does, and it is why none of the other bundles has a
; parser that scans for a closing bracket.
;
; Two things fall out.  Line structure inside brackets stops being a special
; case: a newline inside a group is simply inside the group, so the bracket
; DEPTH COUNTER python/indent.x used to carry is gone.  And an unclosed bracket
; ends at EOF with what it has, which the parser reports -- the lexer does not
; need to know about matching, only about nesting.

(def %py-token-read (prim-ref (lit tok) (lit read)))

(def %py-open? (fn (_ c) (match ((int= c 40) #t) ((int= c 91) #t) (#t (int= c 123)))))
(def %py-close? (fn (_ c) (match ((int= c 41) #t) ((int= c 93) #t) (#t (int= c 125)))))

(def %py-t-close
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((%py-close? chr) (%score-set score 1 buffer)) (#t ()))))
    (pair (lit read)
      (fn (_ . args) (list (lit tok-close) (buf-tok (first args)))))))
(%py-tok-type! "PY-CLOSE" %py-t-close)

(def %py-group-close? (fn (_ t) (match ((pair? t) (eq? (first t) (lit tok-close))) (#t #f))))
; The bracket a close token is: ")" / "]" / "}".  Kept so a group can record
; the closer it met and the parser can check that it was the right one.
(def %py-close-text (fn (_ t) (first (rest t))))
(def %py-group-nl? (fn (_ t) (match ((pair? t) (eq? (first t) (lit tok-newline))) (#t #f))))

(def %py-t-open
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((%py-open? chr) (%score-set score 1 buffer)) (#t ()))))
    (pair (lit read)
      (fn (_ . args)
        (def buffer (first args))
        (def open (buf-tok buffer))
        (%set-first! %py-in-group (int+ (first %py-in-group) 1))
        ; Answers (elems . closer): the tokens, and the bracket that ended
        ; them -- nil when the run ended at EOF instead.
        (def go
          (fn (self acc)
            (let ((v (%py-token-read buffer)))
              ; EOF inside a bracket: give back what there is, with a nil
              ; closer, and let the parser say so.  A lexer that raised here
              ; would report the wrong place -- and it is the parser, not the
              ; reader, that knows a closer has to MATCH.
              (match
                ((null? v) (pair (python-reverse acc) ()))
                ((%py-group-close? v) (pair (python-reverse acc) (%py-close-text v)))
                ; A newline inside brackets is not line structure, it is
                ; whitespace -- which used to need a depth counter to know.
                ((%py-group-nl? v) (self acc))
                (#t (self (pair v acc)))))))
        (let ((r (go ())))
          (%set-first! %py-in-group (int- (first %py-in-group) 1))
          (mk-tok-group open (first r) (rest r)))))))
(%py-tok-type! "PY-OPEN" %py-t-open)

; --- PY-BAD: a character no other type takes --------------------------------
; The fallback the sexp reader's symbol type is: it takes any one character,
; with a NEGATIVE score, so every positive match beats it, and registered LAST,
; so a whitespace or comment match as long as it wins the tie.  What is left is
; a character nothing else takes -- a control character, `$`, `?`, a backquote,
; a backslash that ends no line.  Without it such a character ended the read
; without a word, and a program ran without the rest of its source.  Its read
; refuses the character in CPython's words; a negative score still reads, since
; only a type with no read handler is discarded.
;
; A NEWLINE IT LEAVES ALONE.  The last one in a source has only the space
; python-tokenize appends after it, which no type takes, and the read ends
; there -- where the source ends anyway.  Every other newline is PY-NL's.
(def %py-t-bad
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (match ((= chr 10) ()) (#t (%score-set score (- 0 1) buffer)))))
    (pair (lit read)
      (fn (_ . args)
        (let ((c (char->int (Str8 ref 0 (buf-tok (first args))))))
          (%seq (%py-lex-refuse! (%py-bad-char c)) (mk-tok-op "?")))))))
(%py-tok-type! "PY-BAD" %py-t-bad)

(def %py-bad-char
  (fn (_ c)
    (match
      ((if (< c 32) #t (= c 127))
        (Str8 append "invalid non-printable character U+00"
          (Str8 append (Str8 sub (Num quotient c 16) 1 "0123456789ABCDEF")
            (Str8 sub (% c 16) 1 "0123456789ABCDEF"))))
      ((= c 92) "unexpected character after line continuation character")
      (#t "invalid syntax"))))

; THE READER'S CLOSING FENCE.  A block of a larger source ends at a mark, and
; the session's reader is told so by a token handler (Reader with-fence).
; This base never meets that handler, so it has a type of its own for the
; mark the reader publishes (Reader fence).  With no mark (first %py-fence)
; is nil and the analyser takes nothing.
;
; THE MARK ENDS THE INPUT WHERE IT IS SPELLED, not where its token is read.
; A token of Python's that begins with the mark is as long as the mark or
; longer -- a name for a mark of letters, a string for one of quotes -- and
; the longest token wins, so the fence's own read is not always the one
; called.  The type is made last, and the engine walks the newest type first:
; its state, at the mark's last byte, latches this base's input as the engine
; does at a descriptor's end and notes where the mark ended.  The types walked
; after it meet the end of the input there, and the reads after it answer the
; end marker.  The token that was read, whosever it is, is the fence
; (%py-lex-input).
(def %py-fence (pair () ()))        ; the mark, or nil
(def %py-fence-hit (pair () ()))    ; the cell the fence latched, or nil
(def %py-fence-at (pair () ()))     ; the buffer's read cursor past the mark
(def %py-fence-flip!
  (fn (_ cell) (%set-cell-int! cell (int- (int- 0 (%cell-int cell)) 1))))
(def %py-fence-shut!
  (fn (_ buffer score)
    (if (null? (first %py-fence-hit))
      (let ((cell (first (Base cell (if (null? (first %py-cbase)) %py-base (first %py-cbase))
                                (lit filein)))))
        (%seq (%set-first! %py-fence-hit cell)
          (%seq (%py-fence-flip! cell)
            (%seq (%set-first! %py-fence-at (%cell-int (rest buffer)))
              (%score-set score 1 buffer)))))
      (%score-set score 1 buffer))))
(def %py-fence-state
  (fn (self i)
    (fn (_ buffer score chr)
      (if (int= chr (str-byte-ref (first %py-fence) i))
        (if (int= (int+ i 1) (%str-length (first %py-fence)))
          (%py-fence-shut! buffer score)
          (self (int+ i 1)))
        ()))))
(def %py-t-fence
  (list
    (pair (lit analyse)
      (fn (_ buffer score chr)
        (if (null? (first %py-fence)) ()
          (if (int= chr (str-byte-ref (first %py-fence) 0))
            (if (int= 1 (%str-length (first %py-fence)))
              (%py-fence-shut! buffer score)
              (%py-fence-state 1))
            ()))))
    (pair (lit read) (fn (_ . args) %token-eof))))
(%py-tok-type! "PY-FENCE" %py-t-fence)
; What this base read past the mark, as a string: the session's, and put back
; on its input when the read is done.  The bytes are stepped over and read
; back as the last one read.
(def %py-fence-left
  (fn (_ b)
    (let ((buffer (first (Base cell b (lit buffer))))
          (last-char (prim-ref (lit buf) (lit last-char))))
      (let ((cur (rest buffer)))
        (let ((end ((prim-ref (lit ptr) (lit ->int))
                    ((prim-ref (lit obj) (lit ->ptr)) ((prim-ref (lit obj) (lit ref)) cur 1)))))
          (bytes->str
            (python-reverse
              ((fn (self p acc)
                 (if (int< p end)
                   (%seq (%set-cell-int! cur (int+ p 1))
                     (self (int+ p 1) (pair (last-char buffer) acc)))
                   acc))
               (first %py-fence-at) ()))))))))
; The mark the session's reader is under, or nil: a platform whose Reader
; publishes none has no fence to end at.
(def %py-reader-fence
  (fn (_)
    (import x/reader/reader)
    (guard (e ()) (Reader fence))))

; --- the base itself: made here, and remade after an image load -------------
; One door.  The image writer runs the transient thunk in the child (the
; base, the raw it reads through, and any compiled second base go to nil --
; a compiled base is native code in this process's pages); the recache hook
; runs this same reset once the loader is done.
(def %py-tok-reset!
  (fn (_)
    (%set-first! %py-own-heads ())
    (set! %py-base (%py-tok-base-make))
    (%py-own-head! %py-base)
    (%set-first! %py-active-raw (Base raw-of %py-base))
    (%set-first! %py-cbase ())
    (%set-first! %py-jit-states ())
    (%set-first! %py-kw-leaf ())
    (%set-first! %py-jit (lit off))
    (%set-first! %py-jit-bytes 0)))
(%py-tok-reset!)
(set! %image-transients
  (pair (fn (_)
          (set! %py-base ())
          (%set-first! %py-active-raw ())
          (%set-first! %py-cbase ())
          (%set-first! %py-own-heads ())
          (%set-first! %py-jit-states ())
          (%set-first! %py-kw-leaf ()))
        %image-transients))
(set! %image-recache-hooks (pair (fn (_) (%py-tok-reset!)) %image-recache-hooks))

; --- a source on the reader's input stack -------------------------------------
;
; python-tokenize is handed a text.  python-tokenize-input is handed nothing:
; the source is the one on top of the session's input stack (x/reader/reader
; pushes it), and the tokenizer base reads it from the descriptor itself, a
; token a read, to its end.  No text of the source is held at any point; the
; tokens are the same ones the text gives.
;
; The tokenizer base has an input of its own, so it is lent the session's
; descriptor for the read and the session's input is left ended, as its own
; reader leaves one it has read through.
;
; LINES ARE NOT KNOWN HERE.  %py-line-of-buf counts in the text of the source,
; and there is none: a newline and a block carry nil for their line, as they
; do for a line outside the source.
(def %py-input-cell (fn (_ b) (first (Base cell b (lit filein)))))
; the base in use, as Base eval and Base cell take it: the wrapper
(def %py-active-base
  (fn (_) (if (null? (first %py-cbase)) %py-base (first %py-cbase))))
; THE BASE GROWS TYPES OF THE ENGINE'S OWN.  A handler that makes a value of a
; built-in type on the tokenizer base -- a number's label is an int -- has the
; engine register that type there, its reader's analyser with it (measured: 24
; types before a number is read, 26 after).  Such an analyser knows no
; delimiter on this base, so it reads every later token to the end of the
; input and wins nothing.  A text ends where its buffer does, and the cost is
; the scan.  A descriptor has no such end: the whole of the source is pulled
; into the reader's buffer behind the first number, and the engine appends to
; that buffer unchecked, so a source longer than it wrote past its end.
;
; So the types that are not Python's are silenced before each token is read:
; the type list grows at its head, the head each base had when it was made is
; kept (%py-own-head!), and every type ahead of it has its analysers taken off.
(def %py-own-head
  (fn (_ b)
    ((fn (self l)
       (if (null? l) ()
         (if (same? (first (first l)) b) (rest (first l)) (self (rest l)))))
     (first %py-own-heads))))
(def %py-quiet-strays!
  (fn (_ b cell-of)
    (let ((own (%py-own-head b)))
      ((fn (self l)
         (if (if (null? l) #t (same? l own)) ()
           ; the cell holds a stack whose top the engine reads: an empty
           ; top is a type with no analyser, which it passes over
           (let ((cell (cell-of (rest (first l)))))
             (%seq (%set-first! cell (pair () (rest (first cell))))
               (self (rest l))))))
       (%py-types-of b)))))
(def %py-lex-input
  (fn (_ b form cell-of)
    ((fn (self acc seen)
       (let ((head (%py-types-of b)))
         (if (same? head seen) () (%py-quiet-strays! b cell-of))
         (let ((t (Base eval b form)))
           ; a token read as the fence shut is the mark, whatever type won it
           (if (if (same? t %token-eof) #t (if (null? (first %py-fence-hit)) #f #t))
             (python-reverse acc)
             (self (pair t acc) head)))))
     () ())))
(def python-tokenize-input
  (fn (_)
    (let ((b (%py-active-base)) (in (%py-input-cell (%base)))
          (was-src (first %py-ln-src)) (was-count (first %py-ln-count)))
      (let ((own (%py-input-cell b)))
        (let ((was (%cell-int own)))
          (%py-ind-reset!)
          (%set-first! %py-lex-error ())
          (%set-first! %py-number-end -1)
          (%set-first! %py-ln-src (list ""))
          (%set-first! %py-ln-count (pair 0 0))
          (%set-cell-int! own (%cell-int in))
          ; what a source before this one left unread is not this one's
          ((prim-ref (lit buf) (lit reset)) (first (Base cell b (lit buffer))))
          (%set-first! %py-fence (%py-reader-fence))
          (%set-first! %py-fence-hit ())
          (%set-first! %py-fence-at ())
          (let ((toks (%py-lex-input b (list (prim-ref (lit io) (lit read)))
                        (prim-ref (lit type) (lit analyse-cell)))))
            ; a fence ends this source and not the session's input: the
            ; latch comes off before the session takes the cell's word back
            (let ((left (if (null? (first %py-fence-hit)) ""
                          (%seq (%py-fence-flip! (first %py-fence-hit))
                            (%py-fence-left b)))))
              (%set-first! %py-fence ())
              (%set-first! %py-fence-hit ())
              (%set-first! %py-fence-at ())
              (%set-cell-int! in (%cell-int own))
              (%set-cell-int! own was)
              (%set-first! %py-ln-src was-src)
              (%set-first! %py-ln-count was-count)
              ; what was read past the mark is the session's to read
              (if (int= 0 (%str-length left)) ()
                (%seq (import x/reader/reader) (Reader unread! left)))
              (%py-lex-done toks))))))))

(provide python/tokens
  %py-base %py-int->char %py-jit %py-jit-compile! %py-jit-number-labels
  %py-jit-threshold %py-number-label! %py-read-number-label
  %py-unescape-bytes %py-unescape-cps mk-tok-block mk-tok-bytes
  mk-tok-fstring mk-tok-group mk-tok-kw mk-tok-name mk-tok-newline
  mk-tok-number mk-tok-op mk-tok-string python-code-at python-hexval python-keywords
  python-list->string python-tokenize python-tokenize-input)
