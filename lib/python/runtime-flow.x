; # x-python -- Python on x-lang
;
; ## lib/python/runtime-flow.x -- modules, with, tuples and generators
;
; @description Control that leaves a frame and comes back: imports, the with
;   statement's context managers, tuples, and generators over the
;   engine's re-entrant call/cc.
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

; --- del NAME ----------------------------------------------------------------
; The engine defines a global and never removes one, so a deleted name is
; rebound to this value instead; a name the program never binds, and each name
; a def's body binds, start out bound to it.  Only the reads that may find it
; go through a check.
(module python/core)
(def %py-deleted (pair (lit %py-deleted) ()))

(def %py-name-missing!
  (fn (_ name)
    (Err raise (lit name)
      (Str8 append (Str8 append "name '" name) "' is not defined") ())))

; The value of a name that a `del` mentions.
(def %py-name-live
  (fn (_ name v) (if (same? v %py-deleted) (%py-name-missing! name) v)))

; The value of a def's own name, and of a name a def around it binds, read
; where it may not be bound yet or may have been deleted.
(def %py-local-live
  (fn (_ name v)
    (if (same? v %py-deleted)
      (Err raise (lit unbound-local)
        (Str8 append (Str8 append "cannot access local variable '" name)
          "' where it is not associated with a value")
        ())
      v)))
(def %py-free-live
  (fn (_ name v)
    (if (same? v %py-deleted)
      (Err raise (lit name)
        (Str8 append (Str8 append "cannot access free variable '" name)
          "' where it is not associated with a value in enclosing scope")
        ())
      v)))

; --- a module's environment --------------------------------------------------
;
; A PROGRAM'S GLOBALS ARE AN ENVIRONMENT OF ITS OWN, below the root.
; python-run makes one (python/base.x, %py-module-env), the program's
; top-level forms are evaluated in it, and its functions close over it.  The
; runtime's names are in the root, found past the program's own: a program's
; `x` is a binding of the program's, and a program that assigns `print`
; shadows the builtin in its own environment and nowhere else.  The prompt's
; lines are evaluated in the root itself, where x's prompt shares them.

; The environment a form is evaluated in, as an operative sees its caller's.
(def %py-here (op () e e))

; The root, reached from any environment through its parents.
(def %py-root
  (fn (self e) (if (null? (rest e)) e (self (rest e)))))

; The environment Python's modules hang from.  It was the root, found by
; walking up from here; it is this module's own environment now, so the
; forms the compiler builds, which name the core's helpers, resolve them.
(def %py-base-env (%py-here))

; SYM bound to V in ENV itself, as x-lang's loader defines in a module: the
; value is quoted, so a symbol is bound as itself and not looked up.
(def %py-env-def!
  (fn (_ env sym v) (eval (list (lit def) sym (list (lit lit) v)) env)))

; Whether ENV keeps its own bindings as a tree of (entry . (left . right))
; nodes, each entry a (SYM . VALUE) cell, rather than a list of cells.  The
; root does, and so does an environment whose spine the language made with
; pair, a program's or a module's (x-lang docs/engine-laws.md, law 10); a
; call's frame, which the engine makes, keeps a list.  pair? tells the two
; apart, and the root is the one with no parent.
(def %py-env-tree? (fn (_ env) (if (null? (rest env)) #t (pair? env))))

; ENV's own (SYM . VALUE) cell, or (); a parent's cell is never an answer.
; The cell is the live one, so setting its rest rebinds SYM.
(def %py-env-cell
  (fn (_ env sym)
    (if (%py-env-tree? env)
      (%py-tree-cell (first env) sym)
      (%py-list-cell (first env) sym))))
(def %py-list-cell
  (fn (self cells sym)
    (match
      ((null? cells) ())
      ((eq? (first (first cells)) sym) (first cells))
      (#t (self (rest cells) sym)))))
; A tree is walked whole: its order is the engine's, not one a walk can use.
(def %py-tree-cell
  (fn (self node sym)
    (match
      ((null? node) ())
      ((eq? (first (first node)) sym) (first node))
      (#t
        (let ((c (self (first (rest node)) sym)))
          (if (null? c) (self (rest (rest node)) sym) c))))))

; Whether ENV itself binds SYM.  The root has no parent, so there a lookup
; is the answer, and one is quicker than a walk of the root's tree.
(def %py-env-has?
  (fn (_ env sym)
    (if (null? (rest env))
      (guard (_ #f) (%seq (eval sym env) #t))
      (not (null? (%py-env-cell env sym))))))

; A program's names are bound before its first statement runs, each to
; DEFAULT (python/parse.x, %py-decls and %py-shims) -- unless the
; environment has the name already, since a REPL line must not reset what an
; earlier line bound.  In a program's environment, a name bound further out,
; a builtin the program assigns, starts as the value found there, so the
; builtin still answers until the program's own assignment runs.
(def %py-hoist
  (op (sym default) e
    (if (%py-env-has? e sym)
      ()
      (%py-env-def! e sym (guard (_ (eval default e)) (eval sym e))))))

; --- Modules -----------------------------------------------------------------
;
; A MODULE IS ITS ENVIRONMENT.  A module's globals are an environment of its
; own (above), and the module a program holds is that environment in a value
; of a type of its own: `m.x` reads the module's binding of x and `m.x = 1`
; binds it, so what the module's code sees and what its importer sees are one
; binding.  The modules this runtime writes, sys and math among them, are
; environments too, made from their rows.
;
; Importing is looking a name up in the program's table, sys.modules, a dict
; any program may write to, and making the module on a miss: one of the
; modules written below, or a file found on the program's path, sys.path
; (%py-find).  Anything else raises ModuleNotFoundError, an ImportError, which
; is what the corpus's own feature probes expect, since they wrap an import in
; a try and print SKIP when it fails.
; The type is %py-module: python-mod is Python's `%`.
(def %py-module ())
(def %py-mod-new (fn (_ env) (make-instance %py-module (list env))))
(def %py-mod-is (fn (_ v) (type? v %py-module)))
(def %py-mod-env (fn (_ m) (first (first m))))

; type() and isinstance see one class for every module.
(def %py-cls-module (python-class-new "module" python-cls-object () "module"))

; --- code objects --------------------------------------------------------------
; What compile() answers and what eval and exec take beside a string: the
; forms the source parsed to, the mode it was parsed in, and the file it was
; said to come from.  A function's code, its __code__, is the same value in
; the mode `function`: its one form is the fn the def or lambda compiled to,
; and RECORD is what python-sig! is told of it -- (NAME NAMES NREQ HAS-REST
; KWNAME KWONLY) -- so the function can be made again over other globals
; (python/base.x, %py-function-over).
;
; THERE IS NO BYTECODE HERE, and a function's code answers as if there were
; one two-byte instruction for its def line and one for each statement:
; co_code is that many zero bytes, and co_lines() pairs each with the
; statement's real line.  The lines, co_consts and co_names are what the
; parser saw in the body (python/parse.x, %py-co); the record's seventh field
; holds them.  A code object compile() made has none of these.
(def %py-code ())
(def %py-code-new
  (fn (_ mode forms file name record)
    (make-instance %py-code (list mode forms file name record))))
(def %py-code-is (fn (_ v) (type? v %py-code)))
(def %py-code-mode (fn (_ c) (first (first c))))
(def %py-code-forms (fn (_ c) (List ref 1 (first c))))
(def %py-code-file (fn (_ c) (List ref 2 (first c))))
(def %py-code-name (fn (_ c) (List ref 3 (first c))))
(def %py-code-record (fn (_ c) (List ref 4 (first c))))
(def %py-cls-code
  (python-class-new "code" python-cls-object (list (pair "%final" #t)) "code"))

; <code object NAME at 0xADDR, file "FILE">
(def %py-code-repr
  (fn (_ c)
    (Str8 append "<code object "
      (Str8 append (%py-code-name c)
        (Str8 append " at "
          (Str8 append (python-str (%py-hex (%py-id c)))
            (Str8 append ", file \""
              (Str8 append (%py-code-file c) "\">"))))))))
(set! %py-code
  (make-type
    "PY-CODE"
    (list
      (pair (lit write) (fn (_ self) (display (%py-code-repr self)))))))

(def %py-code-attr
  (fn (_ c name)
    (def co (%py-nth-or (%py-code-record c) 6 ()))
    (match
      ((Str8 =? name "co_name") (python-str-of-x (%py-code-name c)))
      ((Str8 =? name "co_filename") (python-str-of-x (%py-code-file c)))
      ((null? co) (%py-code-no-attr name))
      ((Str8 =? name "co_firstlineno") (first co))
      ((Str8 =? name "co_code")
        (python-bytes-new (%py-code-zeros (* 2 (+ 1 (python-length (first (rest co))))) ())))
      ((Str8 =? name "co_lines")
        (python-sig!
          (fn (_) (%py-iter (python-list-new (%py-code-lines (first co) (first (rest co))))))
          "co_lines" () 0 #f))
      ; a body naming no constant has None for one, as CPython's does
      ((Str8 =? name "co_consts")
        (let ((k (List ref 2 co))) (python-tuple-new (if (null? k) (list ()) k))))
      ((Str8 =? name "co_names")
        (python-tuple-new (List map (fn (_ s) (python-str-of-x s)) (List ref 3 co))))
      (#t (%py-code-no-attr name)))))
(def %py-code-no-attr
  (fn (_ name)
    (Err raise (lit attribute)
      (Str8 append "'code' object has no attribute '" (Str8 append name "'")) ())))
(def %py-code-zeros
  (fn (self n acc) (if (<= n 0) acc (self (- n 1) (pair 0 acc)))))
; (START END LINE) for the def line's instruction and each statement's
(def %py-code-lines
  (fn (_ first-line lines)
    (def go
      (fn (self at ls acc)
        (if (null? ls) (python-reverse acc)
          (self (+ at 2) (rest ls)
            (pair (python-tuple-new (list at (+ at 2) (first ls))) acc)))))
    (go 0 (pair first-line lines) ())))

; What an expression statement compiled in the mode `single` does with its
; value: prints its repr, unless it is None.
(def %py-echo
  (fn (_ v)
    (if (null? v) () (%seq (%py-write v) (%seq (newline) ())))))

; The module's own binding of NAME, or this marker when it has none -- a
; deleted name is one it has none of.  NAME is looked up as the symbol the
; module's code binds it under, so a module's `len` is what a `def len` bound.
(def %py-mod-missing (list (lit %py-mod-missing)))
(def %py-mod-own
  (fn (_ m name)
    (let ((sym (%py-name->sym name)))
      (let ((c (if (symbol? sym) (%py-env-cell (%py-mod-env m) sym) ())))
        (if (if (null? c) #t (same? (rest c) %py-deleted)) %py-mod-missing (rest c))))))

(def %py-mod-no-attr
  (fn (_ m name)
    (Err raise (lit attribute)
      (Str8 append (Str8 append "module '" (python-text->x (%py-mod-own m "__name__")))
        (Str8 append "' has no attribute '" (Str8 append name "'")))
      ())))

; `m.name`: the module's own binding, its __dict__ -- the namespace dict, which
; a store through reaches the module -- and past those the module's own
; __getattr__, as PEP 562 has it.
(def %py-mod-attr
  (fn (_ m name)
    (if (%py-mod-builtins? m)
      (%py-builtins-attr m name)
      (let ((v (%py-mod-own m name)))
        (match
          ((not (same? v %py-mod-missing)) v)
          ((Str8 =? name "__dict__") (%py-env-ns (%py-mod-env m)))
          ((Str8 =? name "__class__") %py-cls-module)
          (#t
            (let ((ga (%py-mod-own m "__getattr__")))
              (if (same? ga %py-mod-missing)
                (%py-mod-no-attr m name)
                (%py-call ga (python-str-of-x name))))))))))

; `m.name = v` binds in the module's environment, where its code finds it;
; `del m.name` is the module's own `del name`.  The prompt's builtins are the
; root, the runtime's own names, and take neither.
(def %py-mod-set!
  (fn (_ m name v)
    (if (if (%py-mod-builtins? m) (null? (rest (%py-mod-env m))) #f)
      (%py-builtins-fixed!)
      (%seq (if (Str8 =? name "stdout") (%set-first! %py-stdout-set #t) ())
        (%seq (%py-env-def! (%py-mod-env m) (%py-name->sym name) v) ())))))
(def %py-mod-del!
  (fn (_ m name)
    (match
      ((%py-mod-builtins? m) (%py-mod-set! m name %py-deleted))
      ((same? (%py-mod-own m name) %py-mod-missing) (%py-mod-no-attr m name))
      (#t (%seq (%py-env-def! (%py-mod-env m) (%py-name->sym name) %py-deleted) ())))))

(python-sweep!)
; The module's names with their values, ("name" . value) rows in its
; frame's order, the deleted ones left out; the builtins module's are
; the builtins'.
(def %py-mod-rows
  (fn (_ m)
    (if (%py-mod-builtins? m)
      (%py-builtins-rows m python-builtins)
      (%py-env-rows (%py-mod-env m)))))

; --- the builtins module ------------------------------------------------------
;
; The builtins module is the program's builtins environment (%py-program): a
; name read off it is looked up there and past it in the root, as a builtin
; is when the program's code names it, and a name stored on it is bound there,
; where every module of the program finds it first.  A module value marks it
; with a second field.
(def %py-builtins-module
  (fn (_) (make-instance %py-module (list (%py-builtins-now) (lit builtins)))))
(def %py-mod-builtins? (fn (_ m) (not (null? (rest (first m))))))
(def %py-builtins-fixed!
  (fn (_)
    (Err raise (lit type) "the prompt's builtins are the runtime's own, and are not changed here" ())))
(def %py-builtins-attr
  (fn (_ m name)
    (if (Str8 =? name "__name__")
      (python-str-of-x "builtins")
      (let ((sym (%py-name->sym name)))
        (if (symbol? sym)
          (guard (_ (Err raise (lit attribute)
                      (Str8 append "module 'builtins' has no attribute '" (Str8 append name "'")) ()))
            (let ((v (eval sym (%py-mod-env m))))
              (if (same? v %py-deleted) (error ()) v)))
          sym)))))
(def %py-builtins-rows
  (fn (self m rows)
    (if (null? rows)
      ()
      (pair (pair (first (first rows)) (%py-builtins-attr m (first (first rows))))
        (self m (rest rows))))))
; ENV's own names with their values, ("name" . value) rows, the deleted and
; the runtime's own left out.
(def %py-env-rows
  (fn (_ env)
    (if (%py-env-tree? env)
      (%py-tree-rows (first env) ())
      (%py-list-rows (first env) ()))))
(def %py-cell-row
  (fn (_ c acc)
    (let ((n (%py-sym->name (first c))))
      (if (if (null? n) #t (same? (rest c) %py-deleted))
        acc
        (pair (pair n (rest c)) acc)))))
(def %py-list-rows
  (fn (self cells acc)
    (if (null? cells)
      acc
      (self (rest cells) (%py-cell-row (first cells) acc)))))
(def %py-tree-rows
  (fn (self node acc)
    (if (null? node)
      acc
      (self (rest (rest node))
        (self (first (rest node)) (%py-cell-row (first node) acc))))))

; A module this runtime writes: an environment its rows are bound in, its
; __name__ first, as a module's is before its first statement runs, and a
; scope that holds its namespace dict, as a program's does (python/base.x).
; The environment is made empty and bound with def: one made with pair keeps
; a tree (%py-env-tree?), which a list of cells handed to pair is not.
(def python-module-new
  (fn (_ name rows)
    (def env (pair () (pair () %py-base-env)))
    (%py-rows-def! env (pair (pair "__name__" (python-str-of-x name)) rows))
    (%py-env-def! (rest env) (lit %py-ns) (%py-ns-new env))
    (%py-mod-new env)))
(def %py-rows-def!
  (fn (self env rows)
    (if (null? rows)
      ()
      (%seq
        (%py-env-def! env (%py-name->sym (first (first rows))) (rest (first rows)))
        (self env (rest rows))))))

; A module prints as its name and where it came from.
(set! %py-module
  (make-type
    "PY-MODULE"
    (list
      (pair (lit write)
        (fn (_ self)
          (display "<module '" (python-text->x (%py-mod-own self "__name__")) "'")
          (let ((f (%py-mod-own self "__file__")))
            (if (same? f %py-mod-missing)
              (display " (built-in)>")
              (display " from '" (python-text->x f) "'>"))))))))

; A program's modules, its search path and its builtins: the dict sys.modules
; is, the list sys.path is, and the environment the builtins module is, which
; every module of the program's scope descends from (python/base.x), so a
; name a program stores on builtins is found by all its modules before the
; runtime's own.  python-run makes one for each program it runs, so no two
; programs share a module or a stored builtin; the prompt's is made here, and
; its builtins are the root, which the prompt's lines are evaluated in.
(def %py-program-new
  (fn (_ dir builtins)
    (list (python-dict-new ()) (python-list-new (list (python-str-of-x dir))) builtins)))
(def %py-program (list (%py-program-new "" %py-base-env)))
(def python-modules-now (fn (_) (first (first %py-program))))
(def python-path-now (fn (_) (first (rest (first %py-program)))))
(def %py-builtins-now (fn (_) (first (rest (rest (first %py-program))))))

; --- a module's namespace as a dict -----------------------------------------
;
; globals() and a module's __dict__ answer the module's namespace, a dict
; whose entries are the module's names, made from its environment on each
; read, and through which a store binds and a deletion deletes in the
; environment, where the module's code finds it (python/types.x).  Each
; module keeps one in its scope, bound to %py-ns, so it is the same object
; every time it is asked for.
;
; AN INSTANCE'S __dict__ IS THE SAME KIND OF DICT over the instance's own
; attribute rows, so `o.__dict__["k"] = v` and `o.__dict__.update(kw)` set
; attributes, as CPython's do -- without __setattr__, as CPython's do.  The
; runtime's own rows, keyed with a %, are neither shown nor dropped; the
; dict is kept in one of them so it too is the same object each time.
(def %py-ns-new (fn (_ env) (make-instance %py-dict (pair env ()))))
(def %py-obj-ns
  (fn (_ obj)
    (let ((e (python-alist-find "%dict" (python-obj-attrs obj))))
      (if (not (null? e))
        (rest e)
        (let ((d (%py-ns-new obj)))
          (%seq (python-obj-set-attrs! obj (pair (pair "%dict" d) (python-obj-attrs obj))) d))))))
(def %py-ns-entries
  (fn (_ env)
    (if (python-obj-is env)
      (%py-attr-entries (python-obj-attrs env))
      (%py-attr-entries (%py-env-rows env)))))
(def %py-env-ns
  (fn (_ env)
    (let ((c (%py-env-cell (rest env) (lit %py-ns))))
      (if (null? c) (%py-ns-new env) (rest c)))))

; K, a str, bound to V in ENV.
(def %py-ns-put!
  (fn (_ env k v)
    (match
      ((not (python-str-is k))
        (Err raise (lit type) "a namespace takes str keys only here" ()))
      ((python-obj-is env)
        (python-obj-set-attrs! env (%py-attr-put (python-obj-attrs env) (python-text->x k) v)))
      (#t (%seq (%py-env-def! env (%py-name->sym (python-text->x k)) v) ())))))

; ENV's names made to be ENTRIES: each bound to its value, and each name
; ENTRIES does not have deleted, as `del` deletes one.  Every change a dict
; makes to its whole entry list -- a new key, a deletion, pop, clear -- reaches
; the environment this way.
(def %py-ns-assign!
  (fn (_ env entries)
    (if (python-obj-is env)
      (python-obj-set-attrs! env
        (%py-append (%py-own-rows (python-obj-attrs env)) (%py-entry-rows entries)))
      (%seq
        (%py-ns-put-all! env entries)
        (%py-ns-drop-others! env (%py-env-rows env) entries)))))
; an instance's rows the runtime keeps for itself, keyed with a %
(def %py-own-rows
  (fn (self rows)
    (match
      ((null? rows) ())
      ((= (python-char-code (%str-ref (first (first rows)) 0)) 37)
        (pair (first rows) (self (rest rows))))
      (#t (self (rest rows))))))
; and the rest, the ones a program named
(def %py-named-rows
  (fn (self rows)
    (match
      ((null? rows) ())
      ((= (python-char-code (%str-ref (first (first rows)) 0)) 37) (self (rest rows)))
      (#t (pair (first rows) (self (rest rows)))))))
; a dict's entries as attribute rows, the keys back to the platform's strings
(def %py-entry-rows
  (fn (self entries)
    (match
      ((null? entries) ())
      ((not (python-str-is (first (first entries))))
        (Err raise (lit type) "a namespace takes str keys only here" ()))
      (#t
        (pair (pair (python-text->x (first (first entries))) (rest (first entries)))
          (self (rest entries)))))))
(def %py-ns-put-all!
  (fn (self env entries)
    (if (null? entries)
      ()
      (%seq (%py-ns-put! env (first (first entries)) (rest (first entries)))
        (self env (rest entries))))))
(def %py-ns-drop-others!
  (fn (self env rows entries)
    (if (null? rows)
      ()
      (%seq
        (if (null? (%py-dfind (python-str-of-x (first (first rows))) entries))
          (%py-env-def! env (%py-name->sym (first (first rows))) %py-deleted)
          ())
        (self env (rest rows) entries)))))

; --- the names where a call is made ----------------------------------------
;
; A bare dir(), locals() or vars() lists the names bound where it is called
; (python/parse.x, %py-call-form): inside a function the function's, from the
; call's environment out to the function's own call frame, the one binding
; %py-fn, the name a def or lambda gives its fn; anywhere else in a module, the
; module's.  The prompt's names are x's root and are not listed here.  A
; program that bound the name to something else calls what it bound.
(def %py-bare-call
  (fn (_ sym env)
    (def f (eval sym env))
    (match
      ((same? f %py-dir) (%py-dir-sorted (%py-dir-keys (%py-here-rows env) ())))
      ((same? f %py-locals) (%py-here-dict env))
      ((same? f %py-vars) (%py-here-dict env))
      (#t (%py-call f)))))

; The same three in a class body: the rows the body has bound so far, oldest
; first (%py-crow-put!).
(def %py-bare-class
  (fn (_ sym rows env)
    (def f (eval sym env))
    (match
      ((same? f %py-dir) (%py-dir-sorted (%py-dir-keys (first rows) ())))
      ((if (same? f %py-locals) #t (same? f %py-vars))
        (python-dict-new (%py-attr-entries (python-reverse (first rows)))))
      (#t (%py-call f)))))

; THE MODULE A PIECE OF CODE IS IN is found as any name is: its scope binds
; its namespace dict as %py-ns (python/base.x), so a lookup from any
; environment in the module finds that one, and the dict's head is the
; module's environment.  At the prompt, which is no module's, there is none.
(def %py-ns-around
  (fn (_ env) (guard (_ ()) (eval (lit %py-ns) env))))

; NAME's value in the module ENV is in, and through it the builtins, skipping
; any def between -- a NameError when the module has none.  At the prompt it
; is the name as ENV reads it.
(def %py-global-read
  (fn (_ name sym env)
    (let ((ns (%py-ns-around env)))
      (%py-name-live name
        (guard (_ %py-deleted) (eval sym (if (null? ns) env (first (first ns)))))))))
(def %py-no-namespace!
  (fn (_)
    (Err raise (lit type) "the prompt's names are not a namespace this runtime lists" ())))

; What a bare locals() answers: at a module's top level the module's
; namespace itself, as CPython's is, and inside a function a dict of the
; function's names made at the call.
(def %py-here-dict
  (fn (_ env)
    (let ((ns (%py-ns-around env)))
      (match
        ((null? ns) (%py-no-namespace!))
        ((%py-in-fn? env (first (first ns)))
          (python-dict-new (%py-attr-entries (%py-frame-rows env (first (first ns)) ()))))
        (#t ns)))))
; Whether a function's call frame is among the environments from ENV out to
; the module's, TOP.
(def %py-in-fn?
  (fn (self env top)
    (match
      ((same? env top) #f)
      ((null? (%py-env-cell env (lit %py-fn))) (self (rest env) top))
      (#t #t))))

(def %py-here-rows
  (fn (_ env)
    (let ((ns (%py-ns-around env)))
      (if (null? ns) (%py-no-namespace!) (%py-frame-rows env (first (first ns)) ())))))

; Outward from ENV to the module's environment TOP, as ("name" . value) rows,
; outer names first and an inner binding hiding an outer one of the same name:
; up to a function's own frame, or, reaching TOP without one, the module's
; names.
(def %py-frame-rows
  (fn (self env top acc)
    (if (same? env top)
      (%py-env-rows env)
      (let ((rows (%py-append (%py-rows-not-in (%py-env-rows env) acc) acc)))
        (if (null? (%py-env-cell env (lit %py-fn)))
          (self (rest env) top rows)
          rows)))))
(def %py-rows-not-in
  (fn (self rows named)
    (match
      ((null? rows) ())
      ((null? (python-alist-find (first (first rows)) named))
        (pair (first rows) (self (rest rows) named)))
      (#t (self (rest rows) named)))))

; locals() and vars() by any other road than a bare call cannot see where they
; were called from, and say so; vars(obj) is the object's __dict__.
(def %py-bare-refuse
  (fn (_ who)
    (Err raise (lit type)
      (Str8 append who "() called by another name has no namespace to answer with") ())))
(def %py-locals
  (python-sig! (fn (_) (%py-bare-refuse "locals")) "locals" () 0 #f))
(def %py-vars
  (python-sig!
    (fn (_ . a) (if (null? a) (%py-bare-refuse "vars") (%py-getattr (first a) "__dict__")))
    "vars" (list "object") 0 #f))

(python-sweep!)
; --- the math module ------------------------------------------------------
;
; Python's math is libm's surface with Python's edges: an argument may be an
; int and comes back a float, a domain error is a ValueError rather than a
; NaN, and floor/ceil/trunc answer INTS.  The platform's Float class already
; carries the libm calls, so this is the translation layer and not an
; implementation of anything numeric.
;
; The entries float.x does not bind -- erf, the hyperbolics, gamma among them --
; are bound below through its own door, libm-fn, so every function here is
; libm's.

; --- with ------------------------------------------------------------------
;
; A CONTEXT MANAGER IS TWO METHODS.  `with X() as a:` calls __enter__ and
; binds what it answers, runs the body, and calls __exit__ afterwards -- with
; (None, None, None) when the body finished, and with the exception's class
; and instance when it did not.  An __exit__ that answers something truthy
; SWALLOWS the exception; anything else re-raises it.
;
; WHAT IS NOT MODELLED, and the same hole `finally` has (see %py-try): a
; `return`, `break` or `continue` inside the body escapes through call/cc, and
; nothing runs on the way out, so __exit__ is skipped.  The platform has no
; dynamic-wind to hang cleanup on, and inventing one here would be a second
; mechanism for something the whole runtime needs once.

; THE RECEIVER IS CHECKED BEFORE IT IS ASKED.  python-dunder reads the class out
; of an instance, so handing it an int walks a number as though it were one --
; `with 42:` SEGFAULTED before this guard, the same pattern as a shim arriving
; as a class base.
;
; A stream is the one value here that carries the protocol without being an
; instance, so it is asked through the attribute door instead of the class.
(def %py-ctx-method
  (fn (_ m name)
    (match
      ((python-io-is m) (%py-getattr m name))
      ((not (python-obj-is m)) (%py-ctx-error m name))
      (#t
        (let ((f (python-dunder m name)))
          (if (null? f) (%py-ctx-error m name) f))))))

(def %py-ctx-error
  (fn (_ m name)
    (Err raise (lit type)
      (Str8 append (Str8 append "'" (%py-type-name m))
        (Str8 append "' object does not support the "
          (Str8 append (if (Str8 starts? "__a" name) "asynchronous " "")
            (Str8 append "context manager protocol (missed "
              (Str8 append name " method)"))))) ())))

; Both methods are found before the first is called, the exit one first
(def %py-enter
  (fn (_ m) (%seq (%py-exit-fn m) ((%py-ctx-method m "__enter__")))))

(def %py-exit-fn (fn (_ m) (%py-ctx-method m "__exit__")))

; the body finished: __exit__(None, None, None), and its answer is discarded
(def %py-with-normal
  (fn (_ m) (%seq ((%py-exit-fn m) () () ()) ())))

; --- async ---------------------------------------------------------------------
; A coroutine IS a generator here: `async def` compiles to a generator
; function whether or not its body yields, and `await` compiles to the same
; delegation `yield from` does.  That is what Python does too, and it is why
; a coroutine that never suspends finishes on its first send.
;
; These take the generator as an argument because delegating is something the
; GENERATOR does, not the x call stack: %py-yield-from is handed the object
; the yields talk to, so a helper can delegate on the body's behalf.

(def %py-aenter
  (fn (_ g m)
    (%seq (%py-ctx-method m "__aexit__")
      (%py-await g ((%py-ctx-method m "__aenter__"))))))

(def %py-awith-normal
  (fn (_ g m) (%seq (%py-await g ((%py-ctx-method m "__aexit__") () () ())) ())))

(def %py-awith-exc
  (fn (_ g m e name file)
    (%py-passing e name file
      (fn (_)
        (%py-truthy
          (%py-await g (%py-exit-with (%py-ctx-method m "__aexit__") e)))))))

; `async for` asks __aiter__ for the iterator and awaits each __anext__ until
; it raises StopAsyncIteration.
(def %py-aiter
  (fn (_ v)
    (if (%py-agen-is v)
      v
      (let ((f (%py-dunder-or-nil v "__aiter__")))
        (if (null? f)
          (%py-async-for-refused "requires an object with __aiter__ method, got " v)
          (%py-aiter-made (f)))))))
(def %py-aiter-made
  (fn (_ it)
    (if (%py-has-anext? it)
      it
      (%py-async-for-refused
        "received an object from __aiter__ that does not implement __anext__: " it))))
(def %py-async-for-refused
  (fn (_ what v)
    (Err raise (lit type)
      (Str8 append "'async for' " (Str8 append what (%py-type-name v))) ())))
(def %py-dunder-or-nil
  (fn (_ v name) (if (python-obj-is v) (python-dunder v name) ())))
(def %py-has-anext?
  (fn (_ v) (if (%py-agen-is v) #t (not (null? (%py-dunder-or-nil v "__anext__"))))))

; The next item of an async iterator, awaited in the generator G, or
; %py-gen-done at its end.  An async generator is driven from here, with no
; awaitable made for the step.
(def %py-async-pull
  (fn (_ g it)
    (python-gc-tick!)
    (if (%py-agen-is it)
      (%py-agen-next g it)
      (guard (e (if (%py-exc-match e %py-exc-StopAsyncIteration) %py-gen-done (error e)))
        (%py-await-item g ((python-dunder it "__anext__")))))))
(def %py-await-item
  (fn (_ g v)
    (if (%py-awaitable? v)
      (%py-await g v)
      (%py-async-for-refused "received an invalid object from __anext__: " v))))
; `async for` in a comprehension: F on each item
(def %py-acomp-each
  (fn (self g it f)
    (%py-acomp-step self g it f (%py-async-pull g it))))
(def %py-acomp-step
  (fn (_ go g it f v)
    (match
      ((same? v %py-gen-done) ())
      (#t (%seq (f v) (go g it f))))))

; `await v`: a coroutine is delegated to, and an object through the iterator
; its __await__ answers.  A plain generator is let through, since
; types.coroutine leaves no mark on the ones it makes awaitable.
(def %py-awaitable?
  (fn (_ v)
    (if (%py-gen-is v) #t (not (null? (%py-dunder-or-nil v "__await__"))))))
(def %py-await
  (fn (_ g v)
    (if (%py-gen-is v)
      (%py-yield-from g v)
      (let ((f (%py-dunder-or-nil v "__await__")))
        (if (null? f)
          (Err raise (lit type)
            (Str8 append "'" (Str8 append (%py-type-name v) "' object can't be awaited")) ())
          (%py-yield-from g (%py-await-iter (f))))))))
(def %py-await-iter
  (fn (_ it)
    (match
      ((%py-coro-is it) (Err raise (lit type) "__await__() returned a coroutine" ()))
      ((%py-gen-is it) it)
      ((%py-it-is it) it)
      ((not (null? (%py-dunder-or-nil it "__next__"))) it)
      (#t
        (Err raise (lit type)
          (Str8 append "__await__() returned non-iterator of type '"
            (Str8 append (%py-type-name it) "'")) ())))))

; aiter(x) and anext(it[, default]).  anext's answer is the iterator's own
; awaitable, and with a default one that gives it where the iterator has ended.
(def %py-builtin-aiter
  (fn (_ . a)
    (if (= (python-length a) 1)
      (%py-aiter-of (first a))
      (Err raise (lit type)
        (Str8 append "aiter() takes exactly one argument ("
          (Str8 append (python-str (python-length a)) " given)")) ()))))
(def %py-aiter-of
  (fn (_ v)
    (if (%py-agen-is v)
      v
      (let ((f (%py-dunder-or-nil v "__aiter__")))
        (if (null? f)
          (%py-not-async v "' object is not an async iterable")
          (let ((it (f)))
            (if (%py-has-anext? it)
              it
              (Err raise (lit type)
                (Str8 append "aiter() returned not an async iterator of type '"
                  (Str8 append (%py-type-name it) "'")) ()))))))))
(def %py-not-async
  (fn (_ v what)
    (Err raise (lit type) (Str8 append "'" (Str8 append (%py-type-name v) what)) ())))
(def %py-builtin-anext
  (fn (_ . a)
    (let ((n (python-length a)))
      (match
        ((= n 0) (Err raise (lit type) "anext expected at least 1 argument, got 0" ()))
        ((> n 2)
          (Err raise (lit type)
            (Str8 append "anext expected at most 2 arguments, got " (python-str n)) ()))
        ((= n 1) (%py-anext-of (first a)))
        (#t (%py-anext-or (%py-anext-of (first a)) (first (rest a))))))))
(def %py-anext-of
  (fn (_ it)
    (if (%py-agen-is it)
      (%py-agen-asend it ())
      (let ((f (%py-dunder-or-nil it "__anext__")))
        (if (null? f) (%py-not-async it "' object is not an async iterator") (f))))))
(def %py-anext-or
  (fn (_ aw dflt)
    (%py-gen-make
      (fn (_ h)
        (guard (e (if (%py-exc-match e %py-exc-StopAsyncIteration) dflt (error e)))
          (%py-await h aw)))
      "anext" %py-kind-anext)))

; the body raised: __exit__(type, value, traceback), and a truthy answer
; swallows it
(def %py-with-exc
  (fn (_ m e name file)
    (%py-passing e name file
      (fn (_) (%py-truthy (%py-exit-with (%py-exit-fn m) e))))))
(def %py-exit-with
  (fn (_ exit e)
    (let ((inst (%py-exc-instance-now e)))
      (exit (python-obj-class inst) inst (%py-tb-of inst)))))

; the exception as Python hands it to __exit__ and to `except ... as NAME`: an
; instance, whether it was raised from Python source (already one) or by this
; runtime (an Err, whose label names the class it would have been -- the same
; bridge the except matcher walks).  Its one argument is the error's text as a
; str: an Err the library raised carries it as its message, an engine error
; as its subject (the unbound name), and a bare string error is its text.
(def %py-exc-instance-of
  (fn (_ e)
    (if (python-obj-is e)
      e
      (python-instantiate (%py-exc-class-of e)
        (list (python-str-of-x
                (match
                  ((Err err? e) (e msg))
                  ((str? e) e)
                  (#t (Err subject-of e)))))))))

; The float a math function reads: an int converts, a float is itself, an
; instance answers through __float__, and anything else is Python's TypeError.
(def python-mfloat
  (fn (_ x)
    (let ((n (python-boolnorm x)))
      (let ((k (python-num-py-type n)))
        (match
          ((eq? k (lit float)) n)
          ((eq? k (lit int)) (* n 1.0))
          ((python-obj-is n)
            (if (null? (python-dunder n "__float__"))
              (%py-mfloat-refused n)
              (%py-obj-float n)))
          (#t (%py-mfloat-refused n)))))))
(def %py-mfloat-refused
  (fn (_ v)
    (Err raise (lit type)
      (Str8 append "must be real number, not " (python-class-name (python-type-of v))) ())))

; a domain error is Python's, not a NaN
(def python-mdomain
  (fn (_) (python-raise (python-instantiate python-exc-ValueError (list "math domain error")))))

; A domain error naming the input the function expected and the float it got,
; in CPython's words, or math domain error for a function with no such words.
(def %py-mdomain-got
  (fn (_ expected v)
    (if (null? expected)
      (python-mdomain)
      (python-raise (python-instantiate python-exc-ValueError
        (list (Str8 append expected (Str8 append ", got " (python-repr-of v)))))))))

; A one-argument function whose result is read as CPython's math_1 reads it: a
; NaN from an argument that was not one is a domain error, and an infinity from
; a finite argument is a range error where the function can overflow and a
; domain error where it cannot, as log(0.0) and atanh(1) are.
(def %py-math-1
  (fn (_ f can-overflow expected)
    (fn (_ x)
      (let ((v (python-mfloat x)))
        (let ((r (f v)))
          (match
            ((Float nan? r) (if (Float nan? v) r (%py-mdomain-got expected v)))
            ((if (Float inf? r) (Float finite? v) #f)
              (if can-overflow (python-mrange-error) (%py-mdomain-got expected v)))
            (#t r)))))))

; A NaN or an infinity has no integer for floor, ceil or trunc to answer.
(def %py-mfinite
  (fn (_ v)
    (if (Float nan? v)
      (Err raise (lit value) "cannot convert float NaN to integer" ())
      (if (Float inf? v)
        (python-raise (python-instantiate %py-exc-OverflowError
          (list "cannot convert float infinity to integer")))
        v))))

; AN INT IS ALREADY WHOLE, and answering it unchanged is not an optimisation
; but the only correct answer: routing 10**25 through a double loses it to
; 9.22e+18, and Python keeps the exact integer.  Everything else converts,
; refuses an infinity or a NaN, and comes back an int.
; An object with its own __floor__, __ceil__ or __trunc__ answers for itself.
(def %py-mwhole-of
  (fn (_ name k)
    (fn (_ x)
      (let ((m (if (python-obj-is x) (python-dunder x name) ())))
        (if (null? m) (%py-mwhole x k) (m))))))
(def %py-mwhole
  (fn (_ x k)
    (let ((n (python-boolnorm x)))
      (if (eq? (python-num-py-type n) (lit int))
        n
        (let ((v (%py-mfinite (python-mfloat n))))
          (let ((w (match
                     ((eq? k (lit floor)) (Float floor v))
                     ((eq? k (lit ceil)) (Float ceil v))
                     (#t (Float trunc v)))))
            ; from 2**62 up a double is already whole but past what ->int
            ; answers, so its integer is read off its bits
            (if (if (< w %py-mwhole-high) (< %py-mwhole-low w) #f)
              (Float ->int w)
              (%py-mwhole-bits w))))))))
(def %py-mwhole-high 4611686018427387904.0)
(def %py-mwhole-low (- 0.0 4611686018427387904.0))
; A double from 2**62 up is its 52-bit mantissa with the hidden bit, times two
; to what its exponent says -- at that size 2**10 or more -- so its integer is
; exact arithmetic on the pattern python-ieee-raw reads.
(def %py-mwhole-bits
  (fn (_ w)
    (let ((u (python-ieee-raw w)))
      (let ((neg (>= u python-ieee-2p63)))
        (let ((low (if neg (- u python-ieee-2p63) u)))
          (let ((mag (* (+ python-f-2p52 (% low python-f-2p52))
                        (Num expt 2 (- (Num quotient low python-f-2p52) 1075)))))
            (if neg (- 0 mag) mag)))))))

; log, log2 and log10.  An int argument is checked before it converts, as
; CPython checks it, so its message names no float.
(def %py-math-log
  (fn (_ f)
    (let ((g (%py-math-1 f #f "expected a positive input")))
      (fn (_ x)
        (let ((n (python-boolnorm x)))
          (if (if (eq? (python-num-py-type n) (lit int)) (not (< 0 n)) #f)
            (python-raise (python-instantiate python-exc-ValueError (list "expected a positive input")))
            (g n)))))))

; log(x), and log(x, base) as the quotient Python divides, where a base whose
; log is 0 is ZeroDivisionError.
(def %py-mlog-1 (%py-math-log (fn (_ v) (Float log v))))
(def %py-mlog
  (fn (_ x b)
    (let ((num (%py-mlog-1 x)))
      (if (null? b)
        num
        (let ((den (%py-mlog-1 (first b))))
          (if (= den 0.0)
            (python-raise (python-instantiate %py-exc-ZeroDivisionError (list "division by zero")))
            (/ num den)))))))

; pow of two finite floats reads libm's answer as CPython does: a NaN is a
; domain error, and an infinity is one from a zero base and a range error
; otherwise.  libm answers the special values as Python does already.
(def %py-mpow
  (fn (_ x y)
    (let ((r (Float pow x y)))
      (match
        ((not (if (Float finite? x) (Float finite? y) #f)) r)
        ((Float nan? r) (python-mdomain))
        ((Float inf? r) (if (= x 0.0) (python-mdomain) (python-mrange-error)))
        (#t r)))))

(python-sweep!)
; --- the libm entries lib/x/num/float.x does not bind ---------------------------
; Each is one row through that file's own door, the way it binds sin and exp:
; the address resolves once into a cell a state image re-resolves.  Nothing here
; computes a function libm already has.  The float file is a module, and the
; door is its export libm-fn, taken by a selective import inside a call: this
; file has no module of its own, so an import at its top would bind libm-fn in
; the root, where x/num/float keeps its plain exports out.
(def %py-libm-fn ((fn (_) (import x/num/float libm-fn) libm-fn)))

(def %py-ferf      (%py-libm-fn (lit %py-ferf)      "d->d"  "erf"))
(def %py-ferfc     (%py-libm-fn (lit %py-ferfc)     "d->d"  "erfc"))
(def %py-ftgamma   (%py-libm-fn (lit %py-ftgamma)   "d->d"  "tgamma"))
(def %py-flgamma   (%py-libm-fn (lit %py-flgamma)   "d->d"  "lgamma"))
(def python-fsinh     (%py-libm-fn (lit python-fsinh)     "d->d"  "sinh"))
(def python-fcosh     (%py-libm-fn (lit python-fcosh)     "d->d"  "cosh"))
(def python-ftanh     (%py-libm-fn (lit python-ftanh)     "d->d"  "tanh"))
(def python-fasinh    (%py-libm-fn (lit python-fasinh)    "d->d"  "asinh"))
(def %py-facosh    (%py-libm-fn (lit %py-facosh)    "d->d"  "acosh"))
(def %py-fatanh    (%py-libm-fn (lit %py-fatanh)    "d->d"  "atanh"))
(def %py-fexpm1    (%py-libm-fn (lit %py-fexpm1)    "d->d"  "expm1"))
(def python-flog1p    (%py-libm-fn (lit python-flog1p)    "d->d"  "log1p"))
(def %py-flogb     (%py-libm-fn (lit %py-flogb)     "d->d"  "logb"))
(def python-fcopysign (%py-libm-fn (lit python-fcopysign) "dd->d" "copysign"))

; A result that overflowed a finite argument is Python's OverflowError.
(def python-mrange-error
  (fn (_) (python-raise (python-instantiate %py-exc-OverflowError (list "math range error")))))
(def %py-mrange-check
  (fn (_ r) (if (Float inf? r) (python-mrange-error) r)))

; gamma and lgamma are libm's.  Python refuses zero and the negative integers
; before the call, where libm answers an infinity; lgamma takes the infinities,
; which are no integers to refuse.
(def %py-mgamma-refused?
  (fn (_ v) (if (= (Float floor v) v) (not (< 0.0 v)) #f)))
(def %py-mgamma-message "expected a noninteger or positive integer")
(def %py-mgamma-1 (%py-math-1 %py-ftgamma #t %py-mgamma-message))
(def %py-mlgamma-1 (%py-math-1 %py-flgamma #t %py-mgamma-message))
(def %py-mgamma
  (fn (_ x)
    (let ((v (python-mfloat x)))
      (if (%py-mgamma-refused? v)
        (%py-mdomain-got %py-mgamma-message v)
        (%py-mgamma-1 v)))))
(def %py-mlgamma
  (fn (_ x)
    (let ((v (python-mfloat x)))
      (if (if (Float finite? v) (%py-mgamma-refused? v) #f)
        (%py-mdomain-got %py-mgamma-message v)
        (%py-mlgamma-1 v)))))

; gcd and lcm of any number of ints: Euclid's, on their magnitudes.  Every
; argument is checked, those after a 0 that settles the lcm included.
(def %py-mindex
  (fn (_ v)
    (let ((n (%py-range-int v))) (if (< n 0) (- 0 n) n))))
(def %py-mgcd (fn (self a b) (if (= b 0) a (self b (Num modulo a b)))))
(def %py-mgcd-all
  (fn (self ns acc) (if (null? ns) acc (self (rest ns) (%py-mgcd acc (%py-mindex (first ns)))))))
(def %py-mlcm-all
  (fn (self ns acc)
    (if (null? ns)
      acc
      (let ((n (%py-mindex (first ns))))
        (self (rest ns)
          (if (if (= acc 0) #t (= n 0)) 0 (* acc (Num quotient n (%py-mgcd acc n)))))))))
(def %py-mfactorial
  (fn (self n acc)
    (if (< n 2) acc (self (- n 1) (* acc n)))))

; fmod keeps the DIVIDEND's sign, which is C's rule and not Python's %, and it
; is libm's fmod, which the float type's % is.  A finite x over an infinity is
; x, a NaN passes through, and an infinite x or a zero divisor is a domain error.
(def %py-mfmod
  (fn (_ a b)
    (match
      ((if (Float inf? b) (Float finite? a) #f) a)
      ((Float nan? a) a)
      ((Float nan? b) b)
      ((if (Float inf? a) #t (= b 0.0)) (python-mdomain))
      (#t (% a b)))))

; ldexp doubles or halves x n times.  Past 2,200 steps either way the answer has
; overflowed or underflowed, so n is clamped there, and a finite x that overflows
; is a range error.
(def %py-mldexp-steps
  (fn (self x n)
    (match
      ((= n 0) x)
      ((> n 0) (self (* x 2.0) (- n 1)))
      (#t (self (/ x 2.0) (+ n 1))))))
(def %py-mldexp
  (fn (_ x n)
    (if (if (= x 0.0) #t (not (Float finite? x)))
      x
      (%py-mrange-check
        (%py-mldexp-steps x (if (> n 2200) 2200 (if (< n -2200) -2200 n)))))))

; frexp(x) is (m, e) with x = m * 2**e and 0.5 <= |m| < 1, from the exponent
; libm's logb answers; zero, an infinity and a NaN are (x, 0).  A subnormal is
; scaled up by 2**54 first, so the 2**-e that normalises it is a double.
(def %py-mmin-normal (Float pow 2.0 (- 0.0 1022.0)))
(def %py-mfrexp
  (fn (_ x)
    (if (if (= x 0.0) #t (not (Float finite? x)))
      (python-tuple-new (list x 0))
      (let ((s (if (< (Float abs x) %py-mmin-normal) 54 0)))
        (let ((y (if (= s 0) x (* x 18014398509481984.0))))
          (let ((e (+ (Float ->int (%py-flogb y)) 1)))
            (python-tuple-new
              (list (* y (Float pow 2.0 (* (- 0 e) 1.0))) (- e s)))))))))

; modf(x) is (fraction, whole part), both floats carrying x's sign.
(def %py-mmodf
  (fn (_ x)
    (if (Float inf? x)
      (python-tuple-new (list (python-fcopysign 0.0 x) x))
      (let ((w (Float trunc x)))
        (python-tuple-new (list (python-fcopysign (- x w) x) w))))))

; isclose is CPython's: a negative tolerance is refused, equal values are close,
; which is how an infinity is close to itself, any other infinity is not, and
; otherwise the difference is within rel_tol of either value or within abs_tol.
; Python's default rel_tol is written as a division because the reader does not
; take 1e-9 here.
(def %py-mwithin?
  (fn (_ d t) (if (< d t) #t (= d t))))
(def %py-misclose
  (fn (_ a b . kw)
    (let ((rel (python-mfloat (python-opt kw 0 (/ 1.0 1000000000.0))))
          (abs- (python-mfloat (python-opt kw 1 0.0))))
      (match
        ((if (< rel 0.0) #t (< abs- 0.0))
          (Err raise (lit value) "tolerances must be non-negative" ()))
        ((= a b) #t)
        ((if (Float inf? a) #t (Float inf? b)) #f)
        (#t
          (let ((d (Float abs (- b a))))
            (match
              ((%py-mwithin? d (Float abs (* rel b))) #t)
              ((%py-mwithin? d (Float abs (* rel a))) #t)
              (#t (%py-mwithin? d abs-)))))))))

(def %py-math-module
  (fn (_)
    (python-module-new "math"
      (list
        (pair "pi" (Float pi))
        (pair "e" (Float e))
        (pair "tau" (Float tau))
        ; STRAIGHT TO THE PARSER, not through float(): these two spellings are
        ; the platform's strings, and the constructor takes a str -- it would
        ; refuse its own spelling of infinity.
        (pair "inf" (python-float-of-str "inf"))
        (pair "nan" (python-float-of-str "nan"))
        (pair "sqrt" (%py-math-1 (fn (_ v) (Float sqrt v)) #f "expected a nonnegative input"))
        (pair "exp" (%py-math-1 (fn (_ v) (Float exp v)) #t ()))
        (pair "log" (fn (_ x . b) (%py-mlog x b)))
        (pair "log2" (%py-math-log (fn (_ v) (Float log2 v))))
        (pair "log10" (%py-math-log (fn (_ v) (Float log10 v))))
        (pair "sin" (%py-math-1 (fn (_ v) (Float sin v)) #f "expected a finite input"))
        (pair "cos" (%py-math-1 (fn (_ v) (Float cos v)) #f "expected a finite input"))
        (pair "tan" (%py-math-1 (fn (_ v) (Float tan v)) #f "expected a finite input"))
        (pair "asin"
          (%py-math-1 (fn (_ v) (Float asin v)) #f "expected a number in range from -1 up to 1"))
        (pair "acos"
          (%py-math-1 (fn (_ v) (Float acos v)) #f "expected a number in range from -1 up to 1"))
        (pair "atan" (%py-math-1 (fn (_ v) (Float atan v)) #f ()))
        (pair "atan2" (fn (_ y x) (Float atan2 (python-mfloat y) (python-mfloat x))))
        (pair "hypot" (fn (_ a b) (Float hypot (python-mfloat a) (python-mfloat b))))
        (pair "pow" (fn (_ a b) (%py-mpow (python-mfloat a) (python-mfloat b))))
        (pair "fabs" (fn (_ x) (Float abs (python-mfloat x))))
        (pair "fmod" (fn (_ a b) (%py-mfmod (python-mfloat a) (python-mfloat b))))
        (pair "copysign" (fn (_ a b) (python-fcopysign (python-mfloat a) (python-mfloat b))))
        (pair "ldexp" (fn (_ x n) (%py-mldexp (python-mfloat x) (python-boolnorm n))))
        (pair "sinh" (%py-math-1 python-fsinh #t ()))
        (pair "cosh" (%py-math-1 python-fcosh #t ()))
        (pair "tanh" (%py-math-1 python-ftanh #f ()))
        (pair "asinh" (%py-math-1 python-fasinh #f ()))
        (pair "acosh" (%py-math-1 %py-facosh #f "expected argument value not less than 1"))
        (pair "atanh" (%py-math-1 %py-fatanh #f "expected a number between -1 and 1"))
        (pair "degrees"
          (fn (_ x) (Float / (Float * (python-mfloat x) (python-mfloat 180)) (Float pi))))
        (pair "radians"
          (fn (_ x) (Float / (Float * (python-mfloat x) (Float pi)) (python-mfloat 180))))
        ; floor, ceil and trunc answer INTS in Python, unlike libm's -- and an
        ; infinity has no integer to answer with (OverflowError), a NaN no
        ; value at all (ValueError)
        (pair "floor" (%py-mwhole-of "__floor__" (lit floor)))
        (pair "ceil" (%py-mwhole-of "__ceil__" (lit ceil)))
        (pair "trunc" (%py-mwhole-of "__trunc__" (lit trunc)))
        (pair "gcd" (fn (_ . ns) (%py-mgcd-all ns 0)))
        (pair "lcm" (fn (_ . ns) (%py-mlcm-all ns 1)))
        (pair "factorial"
          (fn (_ n)
            (let ((k (python-boolnorm n)))
              (if (< k 0) (python-mdomain) (%py-mfactorial k 1)))))
        (pair "isnan" (fn (_ x) (Float nan? (python-mfloat x))))
        (pair "isinf" (fn (_ x) (Float inf? (python-mfloat x))))
        (pair "isfinite" (fn (_ x) (Float finite? (python-mfloat x))))
        ; the keywords have to be HANDED ON: the signature declares rel_tol and
        ; abs_tol, and a wrapper that ignores them makes every tolerance the
        ; default while looking as though it took one
        (pair "isclose"
          (python-sig! (fn (_ a b . kw) (apply %py-misclose (pair (python-mfloat a) (pair (python-mfloat b) kw))))
            "isclose" (list "a" "b" "rel_tol" "abs_tol") 2 #f))
        (pair "erf" (%py-math-1 %py-ferf #f ()))
        (pair "erfc" (%py-math-1 %py-ferfc #f ()))
        (pair "gamma" %py-mgamma)
        (pair "lgamma" %py-mlgamma)
        (pair "expm1" (%py-math-1 %py-fexpm1 #t ()))
        (pair "log1p" (%py-math-1 python-flog1p #f "expected argument value > -1"))
        (pair "frexp" (fn (_ x) (%py-mfrexp (python-mfloat x))))
        (pair "modf" (fn (_ x) (%py-mmodf (python-mfloat x))))))))

; The types module: the type objects a program names rather than derives,
; and `coroutine`.  Awaiting here is the delegation `yield from` does, which
; accepts any generator already, so the decorator marks nothing and answers
; what it was given.
(def %py-types-module
  (fn (_)
    (python-module-new "types"
      (list
        (pair "FunctionType" %py-cls-function)
        (pair "LambdaType" %py-cls-function)
        (pair "BuiltinFunctionType" %py-cls-builtin-function)
        (pair "BuiltinMethodType" %py-cls-builtin-function)
        (pair "MethodType" %py-cls-method)
        (pair "GeneratorType" %py-cls-generator)
        (pair "CoroutineType" %py-cls-coroutine)
        (pair "AsyncGeneratorType" %py-cls-async-generator)
        (pair "ModuleType" %py-cls-module)
        (pair "SimpleNamespace" python-cls-SimpleNamespace)
        (pair "coroutine" (python-sig! (fn (_ f) f) "coroutine" (list "func") 1 #f))))))

(python-sweep!)
; gc: nothing here collects on its own, so collect() is the platform's own
; sweep, hand-placed as every other sweep in this bundle is.  It answers 0,
; the count of unreachable objects Python reports.  enable() and disable()
; turn a flag only isenabled() reads: there is no automatic collector to stop.
(def %py-gc-on (pair #t ()))
(def %py-gc-module
  (fn (_)
    (python-module-new "gc"
      (list
        (pair "collect"
          (fn (_ . a)
            (python-gc-now!)
            (let ((after (first python-gc-after))) (if (null? after) () (%py-call after)))
            0))
        (pair "isenabled" (fn (_) (first %py-gc-on)))
        (pair "enable" (fn (_) (%seq (%set-first! %py-gc-on #t) ())))
        (pair "disable" (fn (_) (%seq (%set-first! %py-gc-on #f) ())))))))

; errno: THE PLATFORM'S OWN TABLE, not one written here.  The numbers are the
; host's (Err from-errno picks Darwin's or Linux's at load), so each number
; the platform names becomes its constant, EIO for 'eio, and errorcode maps
; it back.  Python's own table reaches no further than 133 on either host.
(def %py-errno-rows
  (fn (self n acc)
    (if (= n 0)
      acc
      (let ((sym (Assoc get (lit sym) ((Err from-errno n (lit errno)) data))))
        (self (- n 1)
          (if (eq? sym (lit unknown))
            acc
            (pair (pair (Str8 upcase (symbol->str sym)) n) acc)))))))
(def %py-errno-module
  (fn (_)
    (let ((rows (%py-errno-rows 133 ())))
      (python-module-new "errno"
        (pair
          (pair "errorcode"
            (python-dict-new
              (List map (fn (_ r) (pair (rest r) (python-str-of-x (first r)))) rows)))
          rows)))))

; --- tracebacks -----------------------------------------------------------------
;
; WHERE AN EXCEPTION WENT, gathered as it goes, as CPython's is.  Every
; statement first sets %py-ln to the line it is on (python/parse.x, the
; statement loop), and every call of a def runs inside %py-framed, which keeps
; the caller's line to put back.  An exception leaving a call passes the
; guard there, which notes the call -- its function's name, its file, the
; line it had reached -- and raises the exception on.  So by the time an
; `except` catches it the notes run from the frame below the handler's to the
; one that raised, and the handler's own frame, at the line it had reached,
; goes on the front.  That list is the traceback.
;
; THE NOTES ARE KEPT FOR ONE EXCEPTION AT A TIME, the one last raised past a
; frame: a different one starts them again.  A handler reads them and leaves
; them, so an exception that no clause takes goes on gathering.
;
; An entry is (NAME FILE LINE), NAME and FILE the platform's strings.  The
; cost is a cell write per statement, and per call a guard, which costs
; nothing until something raises through it.
(def %py-ln (pair 0 ()))
(def %py-tb-pending (pair () ()))
(def %py-tb-note!
  (fn (_ e name file)
    (let ((p (first %py-tb-pending)) (ent (list name file (first %py-ln))))
      (%set-first! %py-tb-pending
        (if (if (null? p) #f (eq? (first p) e))
          (pair e (pair ent (rest p)))
          (pair e (list ent)))))))
(def %py-framed
  (fn (_ name file body)
    (python-gc-tick!)
    (let ((saved (first %py-ln)))
      (let ((r (guard (e (%seq (%py-tb-note! e name file)
                           (%seq (%set-first! %py-ln saved) (error e))))
                 (body))))
        (%seq (%set-first! %py-ln saved) r)))))
(def %py-tb-entries
  (fn (_ e name file)
    (let ((p (first %py-tb-pending)))
      (pair (list name file (first %py-ln))
        (if (if (null? p) #f (eq? (first p) e)) (rest p) ())))))

; THE EXCEPTION BEING HANDLED, for sys.exc_info() and sys.exception(): (RAISED
; ENTRIES INSTANCE-CELL) while an except clause's handler runs, and what it
; was before once the handler is left -- by its end, by a raise, or by a
; return, break or continue, which reach the wind stack (runtime-seq.x).
;
; WHAT WAS BEING HANDLED WHEN AN EXCEPTION WAS RAISED is its __context__.  A raise
; statement stores it on the instance (%py-context!).  One this runtime raised
; has nowhere to keep it until a handler makes it an instance, or was made by a
; builtin that knows of no handler; that one is either caught inside the handler
; it was raised in, so the exception handled then is its context, or is noted
; on its way out (%py-exc-left: the exception, and the entry it left).  The
; fourth field of an entry is the entry its own exception came out of.
(def %py-exc-now (pair () ()))
(def %py-exc-left (pair () ()))
(def %py-handling
  (fn (_ e name file chain)
    (let ((tb (%py-tb-entries e name file)) (saved (first %py-exc-now))
          (left (first %py-exc-left)))
      (let ((from (if (if (null? left) #f (same? (first left) e)) (rest left) saved)))
        (let ((now (list e tb (pair () ()) from)))
          (%seq (if (python-obj-is e) (%seq (%py-tb-attach! e tb) (%py-context-late! e from)) ())
            (%seq (%set-first! %py-exc-now now)
              (let ((w (%py-wind-push! (fn (_) (%set-first! %py-exc-now saved)))))
                (let ((r (guard (x (%seq (%py-wind-drop! w)
                                     (%seq (%set-first! %py-exc-now saved)
                                       (%seq (%py-exc-leaves! x e now) (error x)))))
                           (chain))))
                  (%seq (%py-wind-drop! w) (%seq (%set-first! %py-exc-now saved) r)))))))))))
(def %py-exc-leaves!
  (fn (_ x e now)
    (let ((left (first %py-exc-left)))
      (if (if (same? x e) #t (if (null? left) #f (same? (first left) x)))
        ()
        (%set-first! %py-exc-left (pair x now))))))

; A finally body or an __exit__ runs TH while E passes through it, as the
; exception being handled; then E is raised on, unless TH answered true.  What TH
; raised and caught itself leaves no mark on E's traceback.
(def %py-passing
  (fn (_ e name file th)
    (let ((notes (first %py-tb-pending)) (ln (first %py-ln)))
      (%py-handling e name file
        (fn (_)
          (if (th) ()
            (%seq (%set-first! %py-tb-pending notes)
              (%seq (%set-first! %py-ln ln) (error e)))))))))

; INST is being raised: its context is what is being handled, unless that is
; itself.  A chain of contexts that already holds INST is cut there, so that it
; never comes round again.
(def %py-context!
  (fn (_ inst) (%seq (%py-context-of! inst (python-exception-now)) inst)))
(def %py-context-of!
  (fn (_ inst old)
    (if (if (null? old) #t (same? old inst)) ()
      (%seq (%py-context-cut! old inst) (%py-context-store! inst old)))))
(def %py-context-cut!
  (fn (self e inst)
    (let ((c (%py-context-at e)))
      (match
        ((not (python-obj-is c)) ())
        ((same? c inst) (%py-context-store! e ()))
        (#t (self c inst))))))
(def %py-context-at
  (fn (_ e)
    (let ((row (python-alist-find "__context__" (python-obj-attrs e))))
      (if (null? row) () (rest row)))))
(def %py-context-store!
  (fn (_ e c) (python-obj-set-attrs! e (%py-attr-put (python-obj-attrs e) "__context__" c))))
; the context of an exception no raise statement raised, from the entry FROM
(def %py-context-late!
  (fn (_ inst from)
    (if (if (null? from) #t
          (not (null? (python-alist-find "__context__" (python-obj-attrs inst)))))
      ()
      (%py-context-of! inst (%py-exc-entry-inst from)))))

; The traceback objects: a tb_next chain, outermost first, each with its
; frame, whose f_code names the function and the file.
(def %py-cls-traceback
  (python-class-new "traceback" python-cls-object (list (pair "%final" #t)) "traceback"))
(def %py-cls-frame
  (python-class-new "frame" python-cls-object (list (pair "%final" #t)) "frame"))
(def %py-tb-objects
  (fn (self ents)
    (if (null? ents) ()
      (let ((ent (first ents)) (tb (python-obj-new %py-cls-traceback))
            (fr (python-obj-new %py-cls-frame)))
        (%seq
          (python-obj-set-attrs! fr
            (list
              (pair "f_code" (%py-code-new (lit function) () (List ref 1 ent) (first ent) ()))
              (pair "f_lineno" (List ref 2 ent))))
          (%seq
            (python-obj-set-attrs! tb
              (list (pair "tb_frame" fr) (pair "tb_lineno" (List ref 2 ent))
                (pair "tb_lasti" -1) (pair "tb_next" (self (rest ents)))))
            tb))))))
(def %py-tb-attach!
  (fn (_ inst ents)
    (%py-setattr inst "__traceback__" (%py-tb-objects ents))))

; The instance an except clause binds, with its traceback: a raise by label
; becomes one instance for the whole handler, the one sys.exc_info() answers.
(def %py-exc-instance-now
  (fn (_ e)
    (let ((now (first %py-exc-now)))
      (if (if (null? now) #t (not (eq? (first now) e)))
        (%py-exc-instance-of e)
        (%py-exc-entry-inst now)))))
(def %py-exc-entry-inst
  (fn (_ now)
    (let ((cell (List ref 2 now)) (e (first now)))
      (if (null? (first cell))
        (let ((inst (%py-exc-instance-of e)))
          (%seq (%set-first! cell inst)
            (%seq
              (if (python-obj-is e) ()
                (%seq (%py-tb-attach! inst (List ref 1 now))
                  (%py-context-late! inst (List ref 3 now))))
              inst)))
        (first cell)))))
(def python-exception-now
  (fn (_)
    (let ((now (first %py-exc-now)))
      (if (null? now) () (%py-exc-entry-inst now)))))
(def python-exc-info
  (fn (_)
    (let ((e (python-exception-now)))
      (python-tuple-new
        (if (null? e) (list () () ())
          (list (python-obj-class e) e (%py-tb-of e)))))))
(def %py-tb-of
  (fn (_ e)
    (let ((row (python-alist-find "__traceback__" (python-obj-attrs e))))
      (if (null? row) () (rest row)))))

; --- the traceback module ---
;
; The entries a traceback object chain holds, back as (NAME FILE LINE).
(def %py-tb-walk
  (fn (self tb)
    (if (null? tb) ()
      (let ((fr (%py-getattr tb "tb_frame")))
        (let ((code (%py-getattr fr "f_code")))
          (pair (list (python-str (%py-getattr code "co_name"))
                      (python-str (%py-getattr code "co_filename"))
                      (%py-getattr tb "tb_lineno"))
            (self (%py-getattr tb "tb_next"))))))))
; LIMIT as CPython's StackSummary takes it: None is sys.tracebacklimit, which
; when negative is 0; a limit of N >= 0 keeps the first N, and a negative one
; the last -N.
(def %py-tb-limit
  (fn (_ limit)
    (if (null? limit)
      (let ((l (%py-sys-attr-or "tracebacklimit" ())))
        (if (null? l) () (if (< l 0) 0 l)))
      limit)))
(def %py-tb-cut
  (fn (_ ents limit)
    (match
      ((null? limit) ents)
      ((>= limit 0) (python-take-n ents limit ()))
      (#t (python-drop ents (python-max0 (+ (python-length ents) limit)))))))
(def python-max0 (fn (_ n) (if (< n 0) 0 n)))
; An attribute of the program's sys, importing it if the program has not.
(def %py-sys-attr-or
  (fn (_ name dflt) (guard (_ dflt) (%py-getattr (%py-import "sys") name))))
; THE SOURCE OF EACH FILE RUN OR IMPORTED, for the line a traceback shows under
; its entry, as CPython's linecache reads it back from the file.
(def %py-sources (pair () ()))
(def python-source-remember!
  (fn (_ file src)
    (%set-first! %py-sources (pair (pair file src) (first %py-sources)))))
(def %py-source-line
  (fn (_ file n)
    (let ((row (python-alist-find file (first %py-sources))))
      (if (null? row) ()
        (%py-nth-line (rest row) 0 (python-byte-len (rest row)) n)))))
(def %py-nth-line
  (fn (self s i end n)
    (if (>= i end) ()
      (let ((j (%py-line-end s i end)))
        (if (= n 1) (%py-strip-blanks (Str8 sub i (- j i) s))
          (self s (+ j 1) end (- n 1)))))))
(def %py-line-end
  (fn (self s i end)
    (if (if (>= i end) #t (= (python-code-at s i) 10)) i (self s (+ i 1) end))))
(def %py-strip-blanks
  (fn (_ s)
    (let ((n (Str8 length s)))
      (let ((a (%py-blank-run s 0 n 1)) (b (%py-blank-run s (- n 1) -1 -1)))
        (if (> a b) "" (Str8 sub a (+ (- b a) 1) s))))))
(def %py-blank-run
  (fn (self s i stop step)
    (if (= i stop) i
      (let ((c (python-code-at s i)))
        (if (match ((= c 32) #t) ((= c 9) #t) ((= c 13) #t) (#t #f))
          (self s (+ i step) stop step)
          i)))))
; '  File "F", line N, in NAME\n' and the stripped source line under it
(def %py-tb-entry-text
  (fn (_ ent)
    (let ((head (Str8 append "  File \""
                  (Str8 append (List ref 1 ent)
                    (Str8 append "\", line "
                      (Str8 append (python-str (List ref 2 ent))
                        (Str8 append ", in " (Str8 append (first ent) "\n")))))))
          (src (%py-source-line (List ref 1 ent) (List ref 2 ent))))
      (if (if (null? src) #t (= (Str8 length src) 0)) head
        (Str8 append head (Str8 append "    " (Str8 append src "\n")))))))
; 'Name: message\n', or 'Name\n' for an empty message; a class from another
; module than builtins or __main__ is named with its module, as CPython does.
(def %py-exc-only-text
  (fn (_ e)
    (let ((cls (python-obj-class e)) (msg (python-str e)))
      (let ((mod (guard (_ ()) (python-str (%py-getattr cls "__module__")))))
        ; A CLASS STATEMENT'S CLASS goes by its bare name, with its module
        ; in front unless that is __main__ or builtins: the record's qualname
        ; says __main__ for every one of them, wherever it ran.  The
        ; runtime's own classes are named by their qualname.
        (let ((name (match
                      ((not (%py-class-program? cls)) (python-class-qualname cls))
                      ((if (null? mod) #t
                         (if (Str8 =? mod "builtins") #t (Str8 =? mod "__main__")))
                        (python-class-name cls))
                      (#t (Str8 append mod (Str8 append "." (python-class-name cls)))))))
          (if (= (Str8 length msg) 0)
            (Str8 append name "\n")
            (Str8 append name (Str8 append ": " (Str8 append msg "\n")))))))))
; The lines of one exception's report; when CHAIN, after those of its cause, or
; of its context when it has none and `from None` did not hide it.
(def %py-tb-lines
  (fn (self e ents limit chain)
    (let ((own (let ((cut (%py-tb-cut ents (%py-tb-limit limit))))
                 (pair
                   (if (null? cut) () "Traceback (most recent call last):\n")
                   (List map %py-tb-entry-text cut))))
          (cause (if chain (%py-getattr e "__cause__") ()))
          (context
            (if (if chain (not (%py-truthy (%py-getattr e "__suppress_context__"))) #f)
              (%py-getattr e "__context__") ())))
      (let ((mine (%py-append (if (null? (first own)) () (list (first own)))
                    (%py-append (rest own) (list (%py-exc-only-text e))))))
        (def after
          (fn (_ other why)
            (%py-append (self other (%py-tb-walk (%py-tb-of other)) limit chain)
              (pair why mine))))
        (match
          ((python-obj-is cause)
            (after cause
              "\nThe above exception was the direct cause of the following exception:\n\n"))
          ((python-obj-is context)
            (after context
              "\nDuring handling of the above exception, another exception occurred:\n\n"))
          (#t mine))))))
; format_exception(exc, /, value, tb, limit=None, chain=True): with VALUE
; given, it is the exception and TB its traceback (the three-argument form);
; without, EXC is the exception and its own __traceback__ the traceback.
(def %py-tb-exc-tb
  (fn (_ a)
    (let ((value (python-opt a 1 python-dflt)))
      (if (same? value python-dflt)
        (pair (first a) (%py-tb-of-any (first a)))
        (pair value (python-opt a 2 (%py-tb-of-any value)))))))
(def %py-tb-of-any (fn (_ e) (if (python-obj-is e) (%py-tb-of e) ())))
(def %py-tb-format
  (fn (_ e tb limit chain)
    (if (null? e) (list "NoneType: None\n")
      (%py-tb-lines e (%py-tb-walk tb) limit (%py-truthy chain)))))
(def %py-tb-strs (fn (_ ls) (python-list-new (List map python-str-of-x ls))))
(def %py-tb-write
  (fn (_ file ls)
    (let ((f (if (null? file) (%py-sys-attr-or "stderr" ()) file)))
      (let ((w (%py-getattr f "write")))
        (%seq (w (python-str-of-x (Str8 join "" ls))) ())))))
(def %py-traceback-module
  (fn (_)
    (python-module-new "traceback"
      (list
        (pair "format_exception"
          (python-sig!
            (fn (_ . a)
              (let ((et (%py-tb-exc-tb a)))
                (%py-tb-strs (%py-tb-format (first et) (rest et)
                               (python-opt a 3 ()) (python-opt a 4 #t)))))
            "format_exception" (list "exc" "value" "tb" "limit" "chain") 1 #f))
        (pair "print_exception"
          (python-sig!
            (fn (_ . a)
              (let ((et (%py-tb-exc-tb a)))
                (%py-tb-write (python-opt a 4 ())
                  (%py-tb-format (first et) (rest et) (python-opt a 3 ()) (python-opt a 5 #t)))))
            "print_exception" (list "exc" "value" "tb" "limit" "file" "chain") 1 #f))
        (pair "format_exc"
          (python-sig!
            (fn (_ . a)
              (let ((e (python-exception-now)))
                (python-str-of-x
                  (Str8 join "" (%py-tb-format e (%py-tb-of-any e) (python-opt a 0 ()) (python-opt a 1 #t))))))
            "format_exc" (list "limit" "chain") 0 #f))
        (pair "print_exc"
          (python-sig!
            (fn (_ . a)
              (let ((e (python-exception-now)))
                (%py-tb-write (python-opt a 1 ())
                  (%py-tb-format e (%py-tb-of-any e) (python-opt a 0 ()) (python-opt a 2 #t)))))
            "print_exc" (list "limit" "file" "chain") 0 #f))
        (pair "format_tb"
          (python-sig!
            (fn (_ tb . a)
              (%py-tb-strs (List map %py-tb-entry-text
                             (%py-tb-cut (%py-tb-walk tb) (%py-tb-limit (python-opt a 0 ()))))))
            "format_tb" (list "tb" "limit") 1 #f))
        (pair "print_tb"
          (python-sig!
            (fn (_ tb . a)
              (%py-tb-write (python-opt a 1 ())
                (List map %py-tb-entry-text
                  (%py-tb-cut (%py-tb-walk tb) (%py-tb-limit (python-opt a 0 ()))))))
            "print_tb" (list "tb" "limit" "file") 1 #f))
        (pair "format_exception_only"
          (python-sig!
            (fn (_ . a)
              (let ((value (python-opt a 1 python-dflt)))
                (let ((e (if (same? value python-dflt) (first a) value)))
                  (%py-tb-strs (list (%py-exc-only-text e))))))
            "format_exception_only" (list "exc" "value") 1 #f))))))

; ROWS IN THE TABLE OF BUILT-IN MODULES (python/modules) for the modules this
; file builds; the libraries core.x imports fill in their own.
(PyModule def-static! (lit math) (fn (_ cls) (%py-math-module)))
(PyModule def-static! (lit types) (fn (_ cls) (%py-types-module)))
(PyModule def-static! (lit gc) (fn (_ cls) (%py-gc-module)))
(PyModule def-static! (lit errno) (fn (_ cls) (%py-errno-module)))
(PyModule def-static! (lit traceback) (fn (_ cls) (%py-traceback-module)))
(PyModule def-static! (lit builtins) (fn (_ cls) (%py-builtins-module)))

; The module this runtime builds under NAME, or () when it builds none: each
; built on first import, and remembered in sys.modules after.
(def %py-module-build
  (fn (_ name)
    (let ((build (python-module-builder name)))
      (if (null? build) () (build PyModule)))))

; THE STANDARD LIBRARY'S PURE-PYTHON MODULES are .py files under stdlib/ in
; the bundle's own directory, beside lib/ -- not in it, since lib/ is the
; import root and holds only x modules.  They are found as any module on the
; path is, searched after sys.path, so a program's own json.py is found ahead
; of the library's, as it is in CPython.
;
; The directory is asked for at each search, not once at load: a state image
; is written in one process and booted in others, and (Bundle root) answers
; where THIS process found the bundle.  No root, no directory -- a session
; that loaded the runtime by hand without arming its lib/ has no stdlib.
(def %py-stdlib-dirs
  (fn (_)
    (let ((root (Bundle root "python")))
      (if (null? root) () (list (%py-path-join root "stdlib"))))))

; THE NAME HERE IS THE PLATFORM'S STRING, not a str.  This is the INTERNAL
; door, under `__import__()` (below), the Python-facing one, which crosses a
; str over and resolves a relative name before it gets here; the module table
; is keyed the same way.  A name that still begins with a dot has no package
; to be relative to.
;
; Whatever the program's table holds under the name is the answer, a module
; or not: sys.modules is the program's to write.  A name it does not hold is
; imported: its package first, then the name itself, one of this runtime's
; own modules or a file found on the path.
(def %py-import
  (fn (_ name)
    (match
      ((= (Str8 length name) 0) (Err raise (lit value) "empty module name" ()))
      ((Str8 =? (Str8 sub 0 1 name) ".")
        (Err raise (lit import)
          "attempted relative import with no known parent package" ()))
      (#t
        (let ((e (%py-dfind (python-str-of-x name) (python-dict-entries (python-modules-now)))))
          (if (null? e) (%py-import-new name) (rest e)))))))

(def %py-import-new
  (fn (_ name)
    (let ((dot (%py-last-dot name (- (Str8 length name) 1))))
      (if (null? dot)
        (let ((built (%py-module-build name)))
          (if (null? built)
            (%py-load name
              (%py-find name (%py-append (%py-path-dirs (python-path-now)) (%py-stdlib-dirs)) ()))
            (%seq (%py-dset (python-modules-now) (python-str-of-x name) built) built)))
        (%py-import-sub name (Str8 sub 0 dot name)
          (Str8 sub (+ dot 1) (- (Str8 length name) (+ dot 1)) name))))))

; A submodule: its package imported first -- whose own code may import this
; very name, so the table is asked again -- then found on the package's
; __path__, and set on the package once it has loaded, which is only ever the
; first time.
(def %py-import-sub
  (fn (_ name parent tail)
    (let ((p (%py-import parent)))
      (let ((e (%py-dfind (python-str-of-x name) (python-dict-entries (python-modules-now)))))
        (if (not (null? e))
          (rest e)
          (let ((dirs (%py-package-dirs p)))
            (if (null? dirs)
              (%py-no-module! name
                (Str8 append (Str8 append "; '" parent) "' is not a package"))
              (let ((m (%py-load name (%py-find tail dirs ()))))
                (%seq (if (%py-mod-is p) (%py-mod-set! p tail m) ()) m)))))))))

(def %py-no-module!
  (fn (_ name why)
    (Err raise (lit module-not-found)
      (Str8 append (Str8 append "No module named '" name) (Str8 append "'" why)) ())))

; A package's directories, its __path__; anything else has none.
(def %py-package-dirs
  (fn (_ p)
    (if (%py-mod-is p)
      (let ((path (%py-mod-own p "__path__")))
        (if (same? path %py-mod-missing) () (%py-path-dirs path)))
      ())))

; The directories a list of strs names, as the platform's strings.
(def %py-path-dirs
  (fn (_ l) (%py-text-list (python-iter-elems l))))
(def %py-text-list
  (fn (self l)
    (match
      ((null? l) ())
      ((python-str-is (first l)) (pair (python-text->x (first l)) (self (rest l))))
      (#t (self (rest l))))))

; The index of the last dot in S at or before I, or () when there is none.
(def %py-last-dot
  (fn (self s i)
    (match
      ((< i 0) ())
      ((= (python-code-at s i) 46) i)
      (#t (self s (- i 1))))))
(def %py-parent-name
  (fn (_ name)
    (let ((dot (%py-last-dot name (- (Str8 length name) 1))))
      (if (null? dot) "" (Str8 sub 0 dot name)))))

; --- finding a module on the path -----------------------------------------
;
; A NAME IS LOOKED FOR IN EACH DIRECTORY IN TURN: NAME/__init__.py is a
; package and NAME.py a module, and a directory NAME with neither is a
; namespace package -- one with no code, taken only when no directory has the
; other two, as PEP 420 has it.  The answer is (LABEL DIRECTORY FILE), FILE ()
; for a namespace package, or () when nothing is found.
(def %py-find
  (fn (self name dirs ns)
    (if (null? dirs)
      ns
      (let ((base (%py-path-join (first dirs) name)))
        (let ((init (%py-path-join base "__init__.py")) (py (Str8 append base ".py")))
          (match
            ((eq? (%py-file-type init) (lit file)) (list (lit package) base init))
            ((eq? (%py-file-type py) (lit file)) (list (lit module) (first dirs) py))
            ((if (null? ns) (eq? (%py-file-type base) (lit dir)) #f)
              (self name (rest dirs) (list (lit namespace) base ())))
            (#t (self name (rest dirs) ns))))))))

; An empty directory on the path is the working directory, as '' is in
; CPython's sys.path.
(def %py-path-join
  (fn (_ dir name)
    (if (= (Str8 length dir) 0) name (Str8 append dir (Str8 append "/" name)))))

; The type of what PATH names -- 'file, 'dir or another -- or () when nothing
; is there: the row File stat keys `file-type` (x/sys/file).
(def %py-file-type
  (fn (_ path) (guard (_ ()) (%py-stat-type (File stat path)))))
(def %py-stat-type
  (fn (self rows)
    (match
      ((null? rows) ())
      ((eq? (first (first rows)) (lit file-type)) (rest (first rows)))
      (#t (self (rest rows))))))

; A MODULE MADE FROM A FILE is an environment of its own, entered in the
; program's table before its first statement runs, so a module that imports
; it back part-way through finds what it has bound so far, and taken out
; again if its code raises, so the next import runs it afresh.  A package's
; __path__ is its directory; a namespace package has no file, and no code.
; A FILE IS PARSED ONCE A PROCESS.  The parse is what an import costs:
; enum.py, 923 lines, measured 17 s of CPU to parse -- 8.5 s compiling its
; statements, 3.6 s lexing, 2.3 s finding its undefined names -- against 1 s
; to run what the parse made, and every pass grows with the source.  A
; process that runs more than one program -- a spec file's cases, each its
; own python-run with a module table of its own -- paid that for every case
; that imported the module.  The forms are data: evaluating them changes
; nothing in them, so the second program runs what the first one parsed.
; A row is (FILE SOURCE . FORMS), and it answers only for the source it was
; made from, so a file that changed under the process is parsed again and
; its new row found first.
(def %py-parsed (pair () ()))
(def %py-parsed-for
  (fn (_ file src)
    (let ((row (python-alist-find file (first %py-parsed))))
      (if (if (null? row) #f (Str8 =? src (first (rest row))))
        (rest (rest row))
        (let ((forms (python-parse-as file src)))
          (%seq (%set-first! %py-parsed (pair (pair file (pair src forms)) (first %py-parsed)))
            forms))))))
(def %py-load
  (fn (_ name found)
    (if (null? found) (%py-no-module! name "") (%py-load-found name found))))
(def %py-load-found
  (fn (_ name found)
    (def label (first found))
    (def file (first (rest (rest found))))
    (def env (%py-module-env))
    (def key (python-str-of-x name))
    (%py-env-def! env (lit py-__name__) key)
    (%py-env-def! env (lit py-__package__)
      (python-str-of-x (if (eq? label (lit module)) (%py-parent-name name) name)))
    (if (eq? label (lit module))
      ()
      (%py-env-def! env (lit py-__path__)
        (python-list-new (list (python-str-of-x (first (rest found)))))))
    (if (null? file) () (%py-env-def! env (lit py-__file__) (python-str-of-x file)))
    (%py-dset (python-modules-now) key (%py-mod-new env))
    (if (null? file)
      ()
      (guard (e (%seq (%py-table-drop! key) (error e)))
        (let ((src (File read-all file)))
          (%seq (python-source-remember! file src)
            (%py-code-run env (%py-parsed-for file src) ())))))
    ; what the table holds when the code is done: a module may put something
    ; else there in its own place
    (let ((e (%py-dfind key (python-dict-entries (python-modules-now)))))
      (if (null? e) (%py-no-module! name "") (rest e)))))
(def %py-table-drop!
  (fn (_ key)
    (if (null? (%py-dfind key (python-dict-entries (python-modules-now))))
      ()
      (%py-ddel (python-modules-now) key))))

(python-sweep!)
; --- the import statements -------------------------------------------------
;
; AN IMPORT STATEMENT CALLS __import__, as CPython's does: whichever one the
; program's builtins hold, with the statement's name, the namespace of the
; module it is in, the names a `from` asks for as a tuple -- None for a plain
; import -- and its level, the count of a relative name's leading dots.  So
; a program that puts its own __import__ in builtins sees every import go
; through it.  What the call answers is bound: the head package for
; `import a.b`, the named module for `import a.b as m`, and for a `from`, the
; names read off what it answered.
(def %py-imp
  (fn (_ importer name names level g)
    (%py-call importer (python-str-of-x name) g ()
      (if (null? names) () (python-tuple-new (%py-strs names)))
      level)))
(def %py-strs
  (fn (self l) (if (null? l) () (pair (python-str-of-x (first l)) (self (rest l))))))

; The namespace dict of the module a statement runs in, or None at the prompt.
(def %py-ns-here (op () e (%py-ns-around e)))

; `import a.b as m`: the head package the call answered, and each name after
; it read off the one before, as CPython's IMPORT_FROM reads them.
(def %py-imp-leaf
  (fn (_ top name)
    (%py-imp-walk top (rest (%py-dotted-parts name)) (%py-import-head name))))
(def %py-imp-walk
  (fn (self m parts done)
    (if (null? parts)
      m
      (let ((full (Str8 append done (Str8 append "." (first parts)))))
        (self (%py-from-attr m (first parts) full) (rest parts) full)))))
(def %py-dotted-parts
  (fn (self s)
    (let ((i (Str8 index-of "." s)))
      (if (null? i)
        (list s)
        (pair (Str8 sub 0 i s) (self (Str8 sub (+ i 1) (- (Str8 length s) (+ i 1)) s)))))))

; A name read off what a `from` imported: its attribute, or failing that the
; submodule of that name the program's table holds -- a circular import's
; answer -- or ImportError.
(def %py-from-attr
  (fn (_ m attr full)
    (guard (e (if (%py-exc-match e %py-exc-AttributeError)
                (let ((s (%py-dfind (python-str-of-x full) (python-dict-entries (python-modules-now)))))
                  (if (null? s) (%py-cannot-import! (%py-parent-name full) attr) (rest s)))
                (error e)))
      (%py-getattr m attr))))

; `from X import a, b as c`: each (ATTR SYM) read off the module and bound for
; the scope the statement is in, reached from the environment it runs in,
; which is why it is an operative.
(def %py-from-bind
  (op (module . specs) e
    (%py-from-bind-each e (eval module e) specs)))
(def %py-from-bind-each
  (fn (self env m specs)
    (if (null? specs)
      ()
      (%seq
        (%py-bind! env (first (rest (first specs)))
          (%py-from-attr m (first (first specs))
            (Str8 append (%py-module-name m) (Str8 append "." (first (first specs))))))
        (self env m (rest specs))))))

; A name a statement binds, bound where its scope binds it -- a function's
; local, the module's hoist (python/parse.x, %py-stmt-binds) -- found from ENV
; out to the module's environment, as an assignment finds it; where none of
; those has it, in ENV itself.  At the prompt, whose names are the root's, an
; assignment's own lookup finds it.
(def %py-bind!
  (fn (_ env sym v)
    (let ((ns (%py-ns-around env)))
      (if (null? ns)
        (guard (_ (%py-env-def! env sym v))
          (%seq (eval (list (lit set!) sym (list (lit lit) v)) env) ()))
        (let ((c (%py-cell-out env (first (first ns)) sym)))
          (if (null? c) (%py-env-def! env sym v) (%seq (%set-rest! c v) ())))))))
(def %py-cell-out
  (fn (self env top sym)
    (let ((c (%py-env-cell env sym)))
      (match
        ((not (null? c)) c)
        ((same? env top) ())
        (#t (self (rest env) top sym))))))
; The name a module goes by, for reading a submodule out of the table.
(def %py-module-name
  (fn (_ m)
    (let ((n (guard (_ ()) (%py-getattr m "__name__"))))
      (if (python-str-is n) (python-text->x n) ""))))

; A relative name is resolved against the package of the module the statement
; is in, each leading dot past the first climbing one package.  A module with
; no package, the program itself, has nothing to be relative to.
(def %py-resolve
  (fn (_ name pkg)
    (def level (%py-dots name 0))
    (def tail (Str8 sub level (- (Str8 length name) level) name))
    (def base (if (python-str-is pkg) (python-text->x pkg) ""))
    (if (= (Str8 length base) 0)
      (Err raise (lit import) "attempted relative import with no known parent package" ())
      (let ((up (%py-climb base (- level 1))))
        (match
          ((null? up)
            (Err raise (lit import) "attempted relative import beyond top-level package" ()))
          ((= (Str8 length tail) 0) up)
          (#t (Str8 append up (Str8 append "." tail))))))))
(def %py-dots
  (fn (self s i)
    (if (if (< i (Str8 length s)) (= (python-code-at s i) 46) #f) (self s (+ i 1)) i)))
; BASE with its last K names taken off, or () when it has fewer.
(def %py-climb
  (fn (self base k)
    (if (= k 0)
      base
      (let ((dot (%py-last-dot base (- (Str8 length base) 1))))
        (if (null? dot) () (self (Str8 sub 0 dot base) (- k 1)))))))

; __import__(name, globals, locals, fromlist, level): the builtin every import
; statement calls, where the name crosses over from a str.  A negative level,
; and a relative one without a globals dict to be relative to, are refused as
; CPython refuses them; a relative one is resolved against the dict's
; package.  With a fromlist it answers the named module, a package having
; first imported each listed name it does not bind as its submodule; without
; one it answers the head package, as the statement `import a.b` binds a.
(def %py-import-call
  (python-sig!
    (fn (_ . a)
      (def level (python-opt a 4 0))
      (match
        ((null? a)
          (Err raise (lit type) "__import__() missing required argument 'name'" ()))
        ((not (python-str-is (first a)))
          (Err raise (lit type) "module name must be a string" ()))
        ((< level 0) (Err raise (lit value) "level must be >= 0" ()))
        ((if (> level 0) (not (python-dict? (python-opt a 1 ()))) #f)
          (Err raise (lit type) "globals must be a dict" ()))
        (#t
          (let ((name (ps->x (python-str-cps (first a)))))
            (let ((full (if (> level 0)
                          (%py-resolve (Str8 append (%py-dot-run level "") name)
                            (%py-globals-package (python-opt a 1 ())))
                          name))
                  (fromlist (python-opt a 3 ())))
              (let ((m (%py-import full)))
                (if (%py-truthy fromlist)
                  (%seq (%py-fromlist! m full fromlist) m)
                  (%py-import (%py-import-head full)))))))))
    "__import__" (list "name" "globals" "locals" "fromlist" "level") 1 #f))

; A package's listed names that it does not bind are its submodules, and are
; imported; a name it has no submodule for is left for the reading to refuse.
; `*` lists the package's __all__, when it has one.
(def %py-fromlist!
  (fn (_ m full fromlist)
    (if (null? (%py-package-dirs m))
      ()
      (%py-fromlist-each! m full (python-iter-elems fromlist)))))
(def %py-fromlist-each!
  (fn (self m full names)
    (if (null? names)
      ()
      (%seq
        (if (python-str-is (first names))
          (let ((n (python-text->x (first names))))
            (if (Str8 =? n "*")
              (let ((all (%py-star-all m)))
                (if (same? all %py-mod-missing) () (%py-fromlist-each! m full (python-iter-elems all))))
              (if (%py-hasattr m (first names))
                ()
                (guard (e (if (%py-exc-match e %py-exc-ModuleNotFoundError) () (error e)))
                  (%py-import (Str8 append full (Str8 append "." n)))))))
          ())
        (self m full (rest names))))))
(def %py-dot-run
  (fn (self k acc) (if (= k 0) acc (self (- k 1) (Str8 append acc ".")))))
; The package a globals dict is in: its __package__, or failing that its
; __name__ when it is a package's, and the name's parent when it is not.
(def %py-globals-package
  (fn (_ g)
    (let ((pkg (%py-dfind (python-str-of-x "__package__") (python-dict-entries g)))
          (nm (%py-dfind (python-str-of-x "__name__") (python-dict-entries g))))
      (match
        ((if (null? pkg) #f (python-str-is (rest pkg))) (rest pkg))
        ((null? nm) ())
        ((not (null? (%py-dfind (python-str-of-x "__path__") (python-dict-entries g)))) (rest nm))
        (#t (python-str-of-x (%py-parent-name (python-text->x (rest nm)))))))))

(def %py-cannot-import!
  (fn (_ name attr)
    (Err raise (lit import)
      (Str8 append
        (Str8 append (Str8 append "cannot import name '" attr) "' from '")
        (Str8 append name "'")) ())))

; A CLASS STATEMENT MAKES ITS CLASS THROUGH __build_class__, as CPython's does:
; whichever one the program's builtins hold is read where the statement runs
; (python/parse.x, %py-class-of).  The runtime's own runs the body and makes
; the class; one a program has stored is called with the body, the class's
; name and its bases as written, and what it answers is what the name is bound
; to.  The body here is MAKE, which takes the bases and answers the class; a
; class written with none has object.
; KWS are the header's keywords, metaclass= among them, as (name . value)
; rows; MAKE runs the body and hands its rows to %py-class-finish.  The
; program's own __build_class__ is given the keywords as keywords.
(def %py-class-build
  (fn (_ bc name bases kws make)
    (if (same? bc %py-build-class)
      (make bases kws)
      (%py-kwcall bc (pair (fn (_ bs) (make bs kws)) (pair (python-str-of-x name) bases)) kws))))

; A class statement's last step, once the body has filled ROWS: its metaclass
; makes the class.  The metaclass is the one the header names, or else the
; most derived of the bases' (%py-meta-winner).  type makes the class here,
; from the rows, as a class statement always has; any other is called as
; Python calls it, with the name, the bases as a tuple, the namespace and the
; header's other keywords.
(def %py-class-finish
  (fn (_ name bases rows kws)
    (let ((named (python-alist-find "metaclass" kws)) (kw (%py-kws-drop kws "metaclass")))
      (let ((meta (match
                    ((null? named) (%py-meta-winner bases %py-cls-type))
                    ; a metaclass that is a class still yields to a base's
                    ; that derives from it; a function is called as it is
                    ((%py-class-is (rest named)) (%py-meta-winner bases (rest named)))
                    (#t (rest named)))))
        (if (same? meta %py-cls-type)
          (%py-type-make %py-cls-type name (if (null? bases) (list python-cls-object) bases) rows kw)
          (%py-kwcall meta
            (list (python-str-of-x name) (python-tuple-of-list bases)
              (%py-meta-ns meta name bases rows kw))
            kw))))))

; The keyword rows without NAME's.
(def %py-kws-drop
  (fn (self kws name)
    (match
      ((null? kws) ())
      ((Str8 =? (first (first kws)) name) (self (rest kws) name))
      (#t (pair (first kws) (self (rest kws) name))))))

; The metaclass of the class to be made: WIN, unless a base's metaclass derives
; from it -- then that one, since a class's metaclass must be its bases' or
; below them.  Two that neither derives from are the conflict Python refuses.
(def %py-meta-winner
  (fn (self bases win)
    (match
      ((null? bases) win)
      ; a base that is no class has no metaclass to weigh: %py-mkclass
      ; refuses it with a TypeError
      ((not (%py-class-is (first bases))) (self (rest bases) win))
      (#t (let ((m (%py-meta-of (first bases))))
            (match
              ((python-subclass? win m) (self (rest bases) win))
              ((python-subclass? m win) (self (rest bases) m))
              (#t (Err raise (lit type)
                    "metaclass conflict: the metaclass of a derived class must be a (non-strict) subclass of the metaclasses of all its bases"
                    ()))))))))

; The namespace a metaclass is handed: what its __prepare__ answers, with the
; body's rows stored into it in the order the body bound them, so a namespace
; that watches its stores sees each one.  type's __prepare__ answers a dict.
(def %py-meta-ns
  (fn (_ meta name bases rows kw)
    (let ((ns (if (%py-class-is meta)
                (%py-kwcall (%py-getattr meta "__prepare__")
                  (list (python-str-of-x name) (python-tuple-of-list bases)) kw)
                (python-dict-new ()))))
      (%seq (%py-meta-ns-fill ns rows) ns))))
(def %py-meta-ns-fill
  (fn (self ns rows)
    (if (null? rows) ()
      (%seq (%py-setindex ns (python-str-of-x (first (first rows))) (rest (first rows)))
        (self ns (rest rows))))))

; What type.__new__ does with a class's parts, whichever metaclass MCLS is
; making it: the class, carrying MCLS unless MCLS is type, and then
; __init_subclass__ on its parent with the header's keywords.
(def %py-type-make
  (fn (_ mcls name bases rows kws)
    (let ((cls (%py-mkclass name bases
                 (if (same? mcls %py-cls-type) rows (pair (pair "%meta" mcls) rows)))))
      (%seq (%py-init-subclass cls kws) cls))))

; __init_subclass__ IS ASKED OF THE PARENT, never of the class just made, and
; is a classmethod whether or not it says so.  object's takes no keywords, so
; keywords nobody takes are refused under the new class's name.
(def %py-init-subclass
  (fn (_ cls kws)
    (let ((m (%py-method-find-bases (%py-class-bases cls) "__init_subclass__")))
      (match
        ((null? m)
          (if (null? kws) ()
            (Err raise (lit type)
              (Str8 append (python-class-name cls) ".__init_subclass__() takes no keyword arguments")
              ())))
        ((%py-desc-is m) (%py-kwcall (%py-bound-new (%py-desc-fn m) cls) () kws))
        (#t (%py-kwcall (%py-bound-new m cls) () kws))))))

; type.__call__(cls, *args, **kwargs): the call every class answers when no
; metaclass says otherwise -- __new__, then __init__ on what it made.
(def %py-type-call
  (fn (_ cls a)
    (let ((kws (%py-kws-of-dict (%py-kwargs-of a))) (pos (%py-args-strip-kw a)))
      (if (null? kws)
        (%py-instantiate-plain cls pos)
        (%py-kwcall-class cls pos kws)))))
; The runtime's own, which only a class statement can use: CPython's calls the
; body with a namespace, and a body here is not a function of one.
(def %py-build-class
  (python-sig!
    (fn (_ . a)
      (Err raise (lit type) "__build_class__ here makes a class only for a class statement" ()))
    "__build_class__" (list "func" "name") 2 #t))

; A class body's namespace while the body runs: the rows bound so far, in a
; cell, newest first.  A name bound again keeps its first place and takes the
; new value, as a class dict does (%py-crow-put!); the body's own
; expressions read a name there first and in the scope around the class
; after (%py-cread, OUTER a thunk for that read).
(def %py-crow-put!
  (fn (_ rows name v)
    (let ((e (python-alist-find name (first rows))))
      (if (null? e)
        (%set-first! rows (pair (pair name v) (first rows)))
        (%set-rest! e v)))))
; An annotated NAME in a class body (python/parse.x, %py-annotations): ANN
; under NAME in the body's __annotations__, a dict made at the first one.
(def %py-ann-put!
  (fn (_ rows name ann)
    (let ((e (python-alist-find "__annotations__" (first rows))))
      (let ((d (if (null? e) (python-dict-new ()) (rest e))))
        (if (null? e) (%py-crow-put! rows "__annotations__" d) ())
        (%py-setindex d (python-str-of-x name) ann)))))
(def %py-cread
  (fn (_ rows name outer)
    (let ((e (python-alist-find name (first rows))))
      (if (null? e) (outer) (rest e)))))

(python-sweep!)
(def %py-mkclass
  (fn (_ name bases methods)
    ; A BASE THAT IS NOT A CLASS IS A TypeError, not a crash.  An undefined
    ; name is bound to a shim that raises when called, and a shim reaching
    ; method lookup as a base record is a walk into a closure's guts.  Every
    ; base is checked, since `class C(A, nosuch)` is the same mistake.
    (if (not (%py-all-classes? bases))
      (Err raise (lit type) "a class base must be a class" ())
      (let ((fin (%py-final-base bases)))
        (if (not (null? fin))
          (Err raise (lit type)
            (Str8 append (Str8 append "type '" (python-class-name fin))
              "' is not an acceptable base type") ())
          ; Two builtin bases cannot be combined unless one derives from the
          ; other: an instance carries one native value, so `class A(type,
          ; tuple)` has no answer to what it would be.  Python calls this a
          ; layout conflict and refuses it too.
          (if (eq? (%py-layout-base bases ()) #f)
            (Err raise (lit type)
              "multiple bases have instance lay-out conflict" ())
            ; the namespace's __qualname__ is taken out of the rows, as
            ; type.__new__ takes it out of the dict (%py-class-attr)
            (let ((cls (python-class-new name bases (%py-qual-row methods)
                         (Str8 append "__main__." name))))
              ; __set_name__ IS CALLED AS THE CLASS IS MADE, once per attribute
              ; that wants it, with the owner and the name it was written
              ; under -- the only moment a descriptor can learn its name.
              (%seq (%py-set-names cls methods) cls))))))))

; ROWS with a __qualname__ row moved under "%qualname".
(def %py-qual-row
  (fn (self rows)
    (match
      ((null? rows) ())
      ((Str8 =? (first (first rows)) "__qualname__")
        (pair (pair "%qualname" (rest (first rows))) (rest rows)))
      (#t (pair (first rows) (self (rest rows)))))))

; The first base that refuses to be one, or nil.
(def %py-final-base
  (fn (self bs)
    (if (null? bs)
      ()
      (if (null? (python-alist-find "%final" (%py-class-methods (first bs))))
        (self (rest bs))
        (first bs)))))

; The builtin class whose native value these bases bring, WIN when none does:
; each base's own, or the one the others derive from (`class O(mylist,
; list)`).  Two that neither derives from answer #f.
(def %py-layout-base
  (fn (self bs win)
    (if (null? bs)
      win
      (let ((c (%py-ctor-class (first bs))))
        (match
          ((null? c) (self (rest bs) win))
          ((null? win) (self (rest bs) c))
          ((python-subclass? c win) (self (rest bs) c))
          ((python-subclass? win c) (self (rest bs) win))
          (#t #f))))))

(def %py-set-names
  (fn (self cls rows)
    (if (null? rows)
      ()
      (let ((v (rest (first rows))))
        (%seq
          (if (python-obj-is v)
            ; __set_name__ is Python code and takes the name as a str
            (let ((m (python-dunder v "__set_name__")))
              (if (null? m) () (m cls (python-str-of-x (first (first rows))))))
            ())
          (self cls (rest rows)))))))

(def %py-all-classes?
  (fn (self bs)
    (if (null? bs)
      #t
      (if (%py-class-is (first bs)) (self (rest bs)) #f))))

; Construction: make the instance, then run __init__ if the class chain has one.
; Its return value is discarded -- Python returns the INSTANCE from a call to a
; class, whatever __init__ answers.
; A CLASS WITH A %ctor ENTRY IS ITS OWN CONSTRUCTOR.  `int('5')` must convert,
; not allocate an instance -- so the builtin type objects carry a constructor
; function under the key "%ctor", which no Python identifier can spell (method
; names come from tok-name, and % is not a name character), so a class body can
; never shadow it by accident.
; A METACLASS'S __call__ IS WHAT CALLING ITS CLASS MEANS, so it is asked first;
; without one a class is called the way type calls it.
(set! python-instantiate
  (fn (_ cls args)
    (let ((call (%py-meta-dunder cls "__call__")))
      (if (null? call) (%py-instantiate-plain cls args) (apply call args)))))
(def %py-instantiate-plain
  (fn (_ cls args)
    (let ((ctor (python-alist-find "%ctor" (%py-class-methods cls))))
      (if (not (null? ctor))
        (apply (rest ctor) args)
        ; __new__ MAKES the instance and __init__ fills it in.  Every class
        ; reaches object.__new__, so this path is always taken; a class that
        ; writes its own gets to answer something else entirely, and Python's
        ; rule is that __init__ runs only when what came back IS an instance
        ; of the class being called.
        (let ((nw (%py-method-find cls "__new__")))
          (let ((o (apply nw (pair cls args))))
            (if (%py-made-of? o cls)
              (%seq
                ; A SUBCLASS OF A BUILTIN carries one: the %ctor INHERITED from
                ; the builtin base builds the value, and the instance keeps it.
                ; `class mylist(list)` then holds a real list, and a class whose
                ; own __init__ takes other arguments still gets an empty one to
                ; start from.
                ;
                ; object.__new__ builds that value itself, so it is built
                ; here only for an instance that came back without one; a
                ; __new__ that passed super().__new__ a value of its own keeps
                ; it, and an iterator argument is read once.
                (let ((cc (%py-ctor-class cls)))
                  (if (match ((null? cc) #t) ((not (python-obj-is o)) #t)
                        (#t (not (null? (python-obj-native o)))))
                    ()
                    (python-obj-native! o (%py-native-new cc args))))
                (let ((init (%py-method-find cls "__init__")))
                  (if (null? init)
                    o
                    ; __init__ ANSWERS None, and Python raises when it does not
                    ; -- the value is not merely discarded.  A Python function
                    ; with no return already answers None here, so this catches
                    ; the written `return 10` and nothing else.
                    (let ((r (apply init (pair o args))))
                      (if (null? r)
                        o
                        (Err raise (lit type)
                          (Str8 append "__init__() should return None, not '"
                            (Str8 append (%py-type-name r) "'")) ()))))))
              o)))))))

; Is O what calling CLS makes, so that __init__ runs on it?  An instance of
; CLS or below; and, when CLS is a metaclass, a class it or one below it made.
(def %py-made-of?
  (fn (_ o cls)
    (match
      ((python-obj-is o) (python-subclass? (python-obj-class o) cls))
      ((%py-class-is o) (python-subclass? (%py-meta-of o) cls))
      (#t #f))))

; The value a new instance of a builtin's subclass carries, built by the %ctor
; of cc, the class it inherits that constructor from.
;
; A builtin that fills itself in its own __init__ -- list, dict and set -- is
; built empty, as its __new__ builds it in Python.  Whichever __init__ runs
; reads the arguments: the builtin's fills the value, and a subclass's own that
; never calls it leaves the value empty.
;
; Otherwise the arguments go to the constructor, as __new__ receives them in
; Python, and that is the only way an immutable builtin can be built at all.  A
; class whose own __init__ takes different arguments makes that call raise, and
; then the empty value is right.
(def %py-native-new
  (fn (_ cc args)
    (let ((bc (rest (python-alist-find "%ctor" (%py-class-methods cc)))))
      ; A constructor that answers an INSTANCE -- a namedtuple's, a class over
      ; tuple -- built its own class's object around the value, and the
      ; subclass keeps that object's value, the tuple, not the object.
      (let ((v (if (null? (python-alist-find "__init__" (%py-class-methods cc)))
                 (guard (e (bc)) (apply bc args))
                 (bc))))
        (if (python-obj-is v) (python-obj-native v) v)))))

; The class a class inherits its %ctor from -- the builtin base, found by the
; same base walk everything else uses -- or nil for a class of its own.
(def %py-ctor-class
  (fn (self cls)
    (if (null? cls)
      ()
      (if (null? (python-alist-find "%ctor" (%py-class-methods cls)))
        (%py-ctor-class-bases (%py-class-bases cls))
        cls))))

; The %ctor a class INHERITS, if any.
(def %py-inherited-ctor
  (fn (_ cls)
    (let ((c (%py-ctor-class cls)))
      (if (null? c) () (rest (python-alist-find "%ctor" (%py-class-methods c)))))))

; Does a class BELOW the builtin write its own __init__?  The walk stops at
; the class carrying the %ctor: that one and everything above it is the
; builtin's own machinery, not the program's.
(def %py-init-below-ctor?
  (fn (self cls)
    (match
      ((null? cls) #f)
      ((not (null? (python-alist-find "%ctor" (%py-class-methods cls)))) #f)
      ((not (null? (python-alist-find "__init__" (%py-class-methods cls)))) #t)
      (#t (%py-init-below-ctor-bases? (%py-class-bases cls))))))
(def %py-init-below-ctor-bases?
  (fn (self bs)
    (if (null? bs)
      #f
      (if (%py-init-below-ctor? (first bs)) #t (self (rest bs))))))
(def %py-ctor-class-bases
  (fn (self bs)
    (if (null? bs)
      ()
      (let ((c (%py-ctor-class (first bs))))
        (if (null? c) (self (rest bs)) c)))))

(python-sweep!)
; --- Tuples ------------------------------------------------------------------

; --- Generators --------------------------------------------------------------
;
; A GENERATOR IS TWO CONTINUATIONS.  The engine's call/cc copies the C stack
; and restores it on invocation, so a continuation can be re-entered after
; the frame that captured it has gone -- and that is all a generator needs.
; Both are captured through (Cont capture f), never bare call/cc: a waiting
; continuation's frames hold objects the collector cannot otherwise see, and
; a collect while a generator waited swept them (x-lang#283).  Here:
; `yield` captures the body's continuation (k-gen) and jumps to the
; caller's (k-caller) with the value; next()/send() capture the caller's
; continuation and jump into k-gen with what was sent.  Messages up are
; (yield v) | (return v) | (raise e); messages down are (send v) |
; (throw e).  The body runs inside ONE guard, installed on the first
; resume and part of the body's own captured stack, so an exception raised
; after any resumption is forwarded to whoever the current caller is --
; never to the stale handler of the first caller.
(def %py-gen-body   (fn (_ g) (List ref 0 (%py-gen-state g))))
(def %py-gen-name   (fn (_ g) (List ref 1 (%py-gen-state g))))
(def %py-gen-gk     (fn (_ g) (List ref 2 (%py-gen-state g))))
(def %py-gen-ck     (fn (_ g) (List ref 3 (%py-gen-state g))))
(def %py-gen-status (fn (_ g) (List ref 4 (%py-gen-state g))))
; A SUSPENDED BODY KEEPS ITS OWN WIND STACK.  The cleanup a half-run body owes
; belongs to the body, not to whoever is driving it, so it rides in the state
; across the suspension instead of sitting on the caller's stack.
(def %py-gen-winds  (fn (_ g) (List ref 5 (%py-gen-state g))))
(def %py-gen-kind   (fn (_ g) (List ref 6 (%py-gen-state g))))
(def %py-gen-words  (fn (_ g) (first (rest (rest (%py-gen-kind g))))))
(def %py-coro-is
  (fn (_ v) (if (%py-gen-is v) (eq? (first (%py-gen-kind v)) (lit coroutine)) #f)))
; a coroutine shares a generator's machinery and is no iterable
(def %py-gen-iterable!
  (fn (_ g)
    (if (%py-coro-is g)
      (Err raise (lit type) "'coroutine' object is not iterable" ())
      g)))
(def %py-gen-set-gk!     (fn (_ g k) (%set-first! (rest (rest (%py-gen-state g))) k)))
(def %py-gen-set-ck!     (fn (_ g k) (%set-first! (rest (rest (rest (%py-gen-state g)))) k)))
(def %py-gen-set-status! (fn (_ g s) (%set-first! (rest (rest (rest (rest (%py-gen-state g))))) s)))
(def %py-gen-set-winds!
  (fn (_ g w) (%set-first! (rest (rest (rest (rest (rest (%py-gen-state g)))))) w)))
(def %py-gen-done (list (lit %py-gen-done)))

; a class raises as a fresh instance, an instance as itself
; throw(type, value): a value that is already an instance of the type is
; the exception itself, not a constructor argument
(def %py-exc-instance
  (fn (_ e args) (%py-exc-instance-by e args #f)))
; THROWN? is throw()'s, which words its refusal below differently
(def %py-exc-instance-by
  (fn (_ e args thrown?)
    (if (%py-class-is e)
      (if (if (null? args) #f
            (if (null? (rest args))
              (if (python-obj-is (first args)) (python-subclass? (python-obj-class (first args)) e) #f)
              #f))
        (first args)
        (%py-exc-made e (python-instantiate e args) thrown?))
      e)))
; A class whose __new__ answers something other than an exception has made
; nothing to raise, and Python says which class did it and what came back:
; `not <class 'int'>` from a raise, `not int` from a generator's throw().
(def %py-exc-made
  (fn (_ cls v thrown?)
    (if (if (python-obj-is v) (python-subclass? (python-obj-class v) %py-exc-BaseException) #f)
      v
      (let ((got (python-class-qualname (python-type-of v))))
        (Err raise (lit type)
          (Str8 append "calling <class '"
            (Str8 append (python-class-qualname cls)
              (Str8 append "'> should have returned an instance of BaseException, not "
                (if thrown? got (Str8 append "<class '" (Str8 append got "'>"))))))
          ())))))
; No exception is active outside a handler: the name every compiled handler
; binds to the one it caught is nil here, and a bare `raise` finds it so.
(def %py-exc ())
(def %py-reraise
  (fn (_ e)
    (if (null? e)
      (python-raise
        (python-instantiate %py-exc-RuntimeError (list "No active exception to reraise")))
      (error e))))
; the instance a raise statement or a generator's throw() raises: a class
; derived from BaseException instantiates, an instance of one is itself,
; anything else -- 1, int, an ordinary object -- is Python's TypeError
(def %py-exc-value
  (fn (_ e)
    (if (%py-thrown-is? e %py-exc-BaseException)
      (%py-exc-instance e ())
      (Err raise (lit type) "exceptions must derive from BaseException" ()))))
(def %py-raise-any (fn (_ e) (error (%py-context! (%py-exc-value e)))))
; A value thrown into a generator is made an exception only where it is
; raised in a frame: a delegating yield from hands a duck iterator the
; class itself, as Python does.  A class whose __new__ answers no
; exception is refused here in throw()'s own words.
(def %py-raise-thrown
  (fn (_ e)
    (error
      (%py-context!
        (if (%py-class-is e)
          (if (%py-thrown-is? e %py-exc-BaseException) (%py-exc-instance-by e () #t) (%py-exc-value e))
          (%py-exc-value e))))))
; `raise X from Y` records the cause on the instance: None, or an exception
; class or instance; anything else is Python's TypeError
(def %py-raise-from
  (fn (_ e c)
    (let ((inst (%py-exc-value e)))
      (%py-setattr inst "__cause__" (%py-cause-value c))
      (%py-setattr inst "__suppress_context__" #t)
      (error (%py-context! inst)))))
(def %py-cause-value
  (fn (_ c)
    (match
      ((null? c) ())
      ((%py-thrown-is? c %py-exc-BaseException) (%py-exc-instance c ()))
      (#t
        (Err raise (lit type)
          "exception causes must derive from BaseException" ())))))
; is a thrown value (class or instance) of this exception class?
(def %py-thrown-is?
  (fn (_ e cls)
    (if (%py-class-is e) (python-subclass? e cls)
      (if (python-obj-is e) (%py-exc-match e cls) #f))))
; the body's side of a delegating yield: the raw message, (send v) | (throw e)
(def %py-yield-raw
  (fn (_ g v)
    (Cont capture
      (fn (_ k)
        (%py-gen-set-gk! g k)
        (%py-gen-set-status! g (lit suspended))
        ((%py-gen-ck g) (list (lit yield) v))))))
; StopIteration carrying the generator's return value (none for None)
(def python-raise-stop
  (fn (_ rv)
    (error (python-instantiate %py-exc-StopIteration (if (null? rv) () (list rv))))))
(def %py-stop-value
  (fn (_ e)
    (if (python-obj-is e)
      (let ((a (python-alist-find "args" (python-obj-attrs e))))
        (if (null? a) ()
          (let ((es (python-tuple-elems (rest a)))) (if (null? es) () (first es)))))
      ())))

; The body's side: hand v up, wait for what comes down.
(def %py-yield
  (fn (_ g v)
    (let ((msg (Cont capture
                 (fn (_ k)
                   (%py-gen-set-gk! g k)
                   (%py-gen-set-status! g (lit suspended))
                   ((%py-gen-ck g) (list (lit yield) v))))))
      (if (eq? (first msg) (lit throw))
        (%py-raise-thrown (first (rest msg)))
        (first (rest msg))))))

; A StopIteration raised in the body would read as the generator's own end, so
; it leaves as the cause of a RuntimeError; and in an async generator's body a
; StopAsyncIteration would, so it does too.
(def %py-gen-raised
  (fn (_ g e)
    (match
      ((%py-exc-match e %py-exc-StopIteration) (%py-gen-stop-raised g e " raised StopIteration"))
      ((not (eq? (first (%py-gen-kind g)) (lit agen))) e)
      ((%py-exc-match e %py-exc-StopAsyncIteration)
        (%py-gen-stop-raised g e " raised StopAsyncIteration"))
      (#t e))))
(def %py-gen-stop-raised
  (fn (_ g e what)
    (let ((stop (%py-exc-instance-of e))
          (inst (python-instantiate %py-exc-RuntimeError
                  (list (python-str-of-x (Str8 append (%py-gen-words g) what))))))
      (%seq (%py-setattr inst "__cause__" stop)
        (%seq (%py-setattr inst "__suppress_context__" #t)
          (%seq (%py-context-store! inst stop) inst))))))
; First entry: run the body to its end under the forwarding guard.
(def %py-gen-run
  (fn (_ g)
    (guard (e
             (%py-gen-set-status! g (lit done))
             ((%py-gen-ck g) (list (lit raise) (%py-gen-raised g e))))
      (let ((rv ((%py-gen-body g) g)))
        (%py-gen-set-status! g (lit done))
        ((%py-gen-ck g) (list (lit return) rv))))))

; What a generator that has ended answers.  Only a plain one may be asked
; again: a coroutine, or an async generator's awaitable, is awaited once.
(def %py-gen-over
  (fn (_ g label v)
    (match
      ((not (eq? (first (%py-gen-kind g)) (lit generator)))
        (python-raise
          (python-instantiate %py-exc-RuntimeError
            (list (python-str-of-x
                    (Str8 append "cannot reuse already awaited " (%py-gen-words g)))))))
      ((eq? label (lit throw)) (%py-raise-thrown v))
      (#t (python-raise-stop ())))))

; The caller's side: label is send or throw; answers the yielded value, or
; raises StopIteration (with the return value) or the body's exception.
(def %py-gen-resume
  (fn (_ g label v)
    (def st (%py-gen-status g))
    (if (eq? st (lit done))
      (%py-gen-over g label v)
    (if (eq? st (lit running))
      (Err raise (lit value) (Str8 append (%py-gen-words g) " already executing") ())
      (do
        (if (if (eq? st (lit created)) (if (eq? label (lit send)) (not (null? v)) #f) #f)
          (Err raise (lit type)
            (Str8 append "can't send non-None value to a just-started " (%py-gen-words g)) ())
          ())
        (if (if (eq? st (lit created)) (eq? label (lit throw)) #f)
          (do (%py-gen-set-status! g (lit done)) (%py-raise-thrown v))
          ; ACROSS THE BOUNDARY THE WIND STACK IS SWAPPED, not shared: the body
          ; runs owing what the body owes, and hands it back unpaid when it
          ; suspends.  Without this a `yield` out of a try/finally would leave
          ; the body's cleanup sitting on the CALLER's stack, where the
          ; caller's next escape would run it -- early, and in the wrong frame.
          (let ((winds (first %py-winds)))
            (let ((r (Cont capture
                       (fn (_ k)
                         (%py-gen-set-ck! g k)
                         (%py-gen-set-status! g (lit running))
                         (%set-first! %py-winds (%py-gen-winds g))
                         (if (eq? st (lit created))
                           (%py-gen-run g)
                           ((%py-gen-gk g) (list label v)))))))
              (do
                ; control is back on this side, so what the global holds now is
                ; whatever the body left owing
                (%py-gen-set-winds! g (first %py-winds))
                (%set-first! %py-winds winds)
                (if (eq? (first r) (lit yield))
                  (first (rest r))
                  (if (eq? (first r) (lit return))
                    (python-raise-stop (first (rest r)))
                    (error (first (rest r))))))))))))))

; next(g) with the StopIteration turned into the done sentinel
(def %py-gen-pull
  (fn (_ g)
    (if (eq? (%py-gen-status g) (lit done))
      %py-gen-done
      (guard (e (if (%py-exc-match e %py-exc-StopIteration) %py-gen-done (error e)))
        (%py-gen-resume g (lit send) ())))))
(def %py-gen-drain
  (fn (self g acc)
    (let ((v (%py-gen-pull g)))
      (if (same? v %py-gen-done) (python-reverse acc) (self g (pair v acc))))))

; close(): throw GeneratorExit in; a body that swallows it and yields again
; is the RuntimeError, one that ends (either way) is fine
(def %py-gen-close
  (fn (_ g)
    (let ((st (%py-gen-status g)))
      (if (if (eq? st (lit created)) #t (eq? st (lit done)))
        (%seq (%py-gen-set-status! g (lit done)) ())
        (guard (e (if (if (%py-exc-match e %py-exc-GeneratorExit) #t
                          (%py-exc-match e %py-exc-StopIteration))
                    ()
                    (error e)))
          (%py-gen-resume g (lit throw) (python-instantiate %py-exc-GeneratorExit ()))
          (error (python-instantiate %py-exc-RuntimeError
                   (list (python-str-of-x
                           (Str8 append (%py-gen-words g) " ignored GeneratorExit"))))))))))

; A coroutine has __await__ where a generator has __iter__ and __next__, and an
; async generator's awaitables have all three.
(def %py-gen-attr
  (fn (_ g name)
    (match
      ((if (%py-coro-is g) (if (Str8 =? name "__next__") #t (Str8 =? name "__iter__")) #f)
        (%py-gen-no-attr g name))
      ((if (Str8 =? name "__await__")
         (not (eq? (first (%py-gen-kind g)) (lit generator))) #f)
        (fn (_) g))
      ((Str8 =? name "__next__") (fn (_) (%py-gen-resume g (lit send) ())))
      ((Str8 =? name "send") (fn (_ v) (%py-gen-resume g (lit send) v)))
      ((Str8 =? name "throw")
        ; a bare class goes through as it is: it is made an exception where
        ; it is raised (%py-raise-thrown), not before a delegate sees it
        (fn (_ e . a)
          (%py-gen-resume g (lit throw)
            (if (if (null? a) #t (if (null? (rest a)) (null? (first a)) #f)) e
              (%py-exc-instance-by e a #t)))))
      ((Str8 =? name "close") (fn (_) (%py-gen-close g)))
      ((Str8 =? name "__iter__") (fn (_) g))
      ((Str8 =? name "__name__") (python-str-of-x (%py-gen-name g)))
      (#t (%py-gen-no-attr g name)))))
(def %py-gen-no-attr
  (fn (_ g name)
    (Err raise (lit attribute)
      (Str8 append "'"
        (Str8 append (%py-type-name g)
          (Str8 append "' object has no attribute '" (Str8 append name "'"))))
      ())))

; --- async generators ----------------------------------------------------------
; The body runs in a generator of its own (python/types.x, PY-AGEN).  Each
; method answers an AWAITABLE, a generator that drives the body when it is
; awaited: what the body's own awaits hand up it hands up in turn, and the
; body's next `yield` is what awaiting it gives.

; the body's side of `yield v` in an async generator
(def %py-agen-mark (list (lit %py-agen-mark)))
(def %py-ayield (fn (_ g v) (%py-yield g (list %py-agen-mark v))))
(def %py-agen-item? (fn (_ r) (if (pair? r) (same? (first r) %py-agen-mark) #f)))

; Drive A's body from inside the generator H until it yields, and answer what
; it yielded, or %py-gen-done where the body ended.
(def %py-agen-drive
  (fn (_ h a label v)
    (%py-agen-busy! a #t)
    (%py-agen-driven %py-agen-driven h a (%py-agen-resume a label v))))
(def %py-agen-driven
  (fn (_ go h a r)
    (match
      ((same? r %py-gen-done) r)
      ((%py-agen-item? r) (%seq (%py-agen-busy! a #f) (first (rest r))))
      (#t
        (let ((down (%py-yield-raw h r)))
          (go go h a (%py-agen-resume a (first down) (first (rest down)))))))))
(def %py-agen-resume
  (fn (_ a label v)
    (guard (e
             (%py-agen-busy! a #f)
             (if (%py-exc-match e %py-exc-StopIteration) %py-gen-done (error e)))
      (%py-gen-resume (%py-agen-gen a) label v))))
(def %py-agen-over?
  (fn (_ a) (eq? (%py-gen-status (%py-agen-gen a)) (lit done))))
; one awaitable at a time may drive the body
(def %py-agen-free!
  (fn (_ a who)
    (if (%py-agen-busy? a)
      (python-raise
        (python-instantiate %py-exc-RuntimeError
          (list (python-str-of-x
                  (Str8 append who "(): asynchronous generator is already running")))))
      ())))

; the next item for `async for`, driven in the loop's own coroutine
(def %py-agen-next
  (fn (_ h a)
    (%seq (%py-agen-free! a "anext")
      (if (%py-agen-over? a) %py-gen-done (%py-agen-drive h a (lit send) ())))))
(def %py-agen-item-or-stop
  (fn (_ r)
    (if (same? r %py-gen-done)
      (error (python-instantiate %py-exc-StopAsyncIteration ()))
      r)))
(def %py-agen-asend
  (fn (_ a v)
    (%py-gen-make
      (fn (_ h)
        (%seq (%py-agen-free! a "anext")
          (%py-agen-item-or-stop
            (if (%py-agen-over? a) %py-gen-done (%py-agen-drive h a (lit send) v)))))
      "asend" %py-kind-asend)))
(def %py-agen-athrow
  (fn (_ a e)
    (%py-gen-make
      (fn (_ h)
        (%seq (%py-agen-free! a "athrow")
          (if (%py-agen-over? a)
            ()
            (%py-agen-item-or-stop (%py-agen-drive h a (lit throw) e)))))
      "athrow" %py-kind-athrow)))
(def %py-agen-aclose
  (fn (_ a)
    (%py-gen-make
      (fn (_ h)
        (%seq (%py-agen-free! a "aclose")
          (match
            ((%py-agen-over? a) ())
            ((eq? (%py-gen-status (%py-agen-gen a)) (lit created))
              (%seq (%py-gen-set-status! (%py-agen-gen a) (lit done)) ()))
            (#t (%py-agen-closed a (%py-agen-exit h a))))))
      "aclose" %py-kind-athrow)))
(def %py-agen-exit
  (fn (_ h a)
    (guard (e (if (%py-exc-match e %py-exc-GeneratorExit) %py-gen-done (error e)))
      (%py-agen-drive h a (lit throw) (python-instantiate %py-exc-GeneratorExit ())))))
(def %py-agen-closed
  (fn (_ a r)
    (if (same? r %py-gen-done)
      ()
      (%seq (%py-gen-set-status! (%py-agen-gen a) (lit done))
        (python-raise
          (python-instantiate %py-exc-RuntimeError
            (list (python-str-of-x "async generator ignored GeneratorExit"))))))))

(def %py-agen-attr
  (fn (_ a name)
    (match
      ((Str8 =? name "__aiter__") (fn (_) a))
      ((Str8 =? name "__anext__") (fn (_) (%py-agen-asend a ())))
      ((Str8 =? name "asend") (fn (_ v) (%py-agen-asend a v)))
      ((Str8 =? name "athrow")
        (fn (_ e . more)
          (%py-agen-athrow a
            (if (if (null? more) #t (if (null? (rest more)) (null? (first more)) #f)) e
              (%py-exc-instance-by e more #t)))))
      ((Str8 =? name "aclose") (fn (_) (%py-agen-aclose a)))
      ((Str8 =? name "ag_running") (%py-agen-busy? a))
      ((Str8 =? name "__name__") (python-str-of-x (%py-gen-name (%py-agen-gen a))))
      (#t (%py-gen-no-attr a name)))))
; a builtin iterator's own attributes: __next__ and __iter__
(def %py-it-attr
  (fn (_ it name)
    (match
      ((Str8 =? name "__next__") (fn (_) (%py-next it)))
      ((Str8 =? name "__iter__") (fn (_) it))
      (#t
        (Err raise (lit attribute)
          (Str8 append "'"
            (Str8 append (python-class-name (%py-it-class it))
              (Str8 append "' object has no attribute '" (Str8 append name "'"))))
          ())))))

; yield from: a generator is driven send/throw for send/throw, and its
; return value is the expression's value; any other iterable is yielded
; through element by element.
(def %py-yield-from
  (fn (_ g it)
    (if (not (%py-gen-is it))
      (let ((nx (match
                  ((python-obj-is it) (python-dunder it "__next__"))
                  ; a builtin iterator is read a step at a time too, so the
                  ; StopIteration a source of its raises is the result
                  ((%py-it-is it) (fn (_) (%py-it-answer ((%py-it-step it)))))
                  (#t ()))))
        (if (null? nx)
          (do
            (def go (fn (self es) (if (null? es) () (%seq (%py-yield g (first es)) (self (rest es))))))
            (go (python-iter-elems it))
            ())
          ; PEP 380 on a duck-typed iterator: __next__ for None, send() for a
          ; value when it has one, throw() when it has one, StopIteration's
          ; value is the result
          (do
            (def snd (if (python-obj-is it) (python-dunder it "send") ()))
            (def thr (if (python-obj-is it) (python-dunder it "throw") ()))
            (def cls (if (python-obj-is it) (python-dunder it "close") ()))
            (def step
              (fn (self label v)
                (let ((r (guard (e (if (%py-exc-match e %py-exc-StopIteration)
                                     (list (lit stop) (%py-stop-value e))
                                     (error e)))
                           (list (lit got)
                             (if (eq? label (lit throw))
                               (if (null? thr) (%py-raise-thrown v) (thr v))
                               (if (if (null? v) #t (null? snd)) (nx) (snd v)))))))
                  (if (eq? (first r) (lit stop))
                    (first (rest r))
                    (let ((down (%py-yield-raw g (first (rest r)))))
                      (if (if (eq? (first down) (lit throw))
                            (%py-thrown-is? (first (rest down)) %py-exc-GeneratorExit) #f)
                        (%seq (if (null? cls) () (cls)) (%py-raise-any (first (rest down))))
                        (self (first down) (first (rest down)))))))))
            (step (lit send) ()))))
      (do
        (def step
          (fn (self label v)
            (let ((r (guard (e (if (%py-exc-match e %py-exc-StopIteration)
                                 (list (lit stop) (%py-stop-value e))
                                 (error e)))
                       (list (lit got) (%py-gen-resume it label v)))))
              (if (eq? (first r) (lit stop))
                (first (rest r))
                (let ((down (%py-yield-raw g (first (rest r)))))
                  ; PEP 380: a GeneratorExit thrown into the delegator closes
                  ; the sub-generator and is raised in the delegator itself
                  (if (if (eq? (first down) (lit throw))
                        (%py-thrown-is? (first (rest down)) %py-exc-GeneratorExit) #f)
                    (%seq (%py-gen-close it) (%py-raise-any (first (rest down))))
                    (self (first down) (first (rest down)))))))))
        (step (lit send) ())))))

(python-sweep!)
; `is`: identity, with the cases Python's caching makes look like identity --
; None, True and False are singletons, small ints and interned strings
; compare equal -- stated as equality for ints and strings.
(def %py-is
  (fn (_ a b)
    (match
      ((same? a b) #t)
      ((null? a) (null? b))
      ((if (eq? a #t) #t (eq? a #f)) (eq? a b))
      ((if (null? b) #t (if (eq? b #t) #t (eq? b #f))) #f)
      ((if (python-str-is a) (python-str-is b) #f) (%pb-eq? (python-str-cps a) (python-str-cps b)))
      ((if (eq? (python-num-py-type a) (lit int)) (eq? (python-num-py-type b) (lit int)) #f)
        (= a b))
      (#t #f))))

; sum(iterable[, start]) -- NOT %py-sum, which is the parser's arithmetic level
(def %py-builtin-sum
  (fn (_ it . st)
    (def go (fn (self es acc) (if (null? es) acc (self (rest es) (python-add acc (first es))))))
    (go (python-iter-elems it) (if (null? st) 0 (first st)))))

; map, zip, enumerate and filter are BUILTIN ITERATORS (%py-it): a step over
; the sources opened at the call, one item a call.  A source's StopIteration
; comes through as it was raised (%py-iter-next), so each ends with the one
; its source ended with, as CPython's do.  f is called through %py-apply-any,
; so map(tuple, ...) works like any other callable; map(f, a, b, ...) and zip
; walk their sources in step and stop with the shortest.
(def %py-map
  (fn (_ f . its)
    (if (null? its)
      (Err raise (lit type) "map() must have at least two arguments." ())
      (%py-map-over f (%py-open-all its ())))))
(def %py-map-over
  (fn (_ f srcs)
    (%py-it-new (fn (_) (%py-map-apply f (%py-row srcs ()))) %py-cls-map)))
(def %py-map-apply
  (fn (_ f r) (if (same? r %py-gen-done) r (%py-apply-any f r))))
(def %py-open-all
  (fn (self its acc)
    (if (null? its) (python-reverse acc) (self (rest its) (pair (%py-iter-open (first its)) acc)))))
(def %py-zip (fn (_ . its) (%py-zip-over (%py-open-all its ()))))
(def %py-zip-over
  (fn (_ srcs)
    (%py-it-new
      (fn (_) (if (null? srcs) %py-gen-done (%py-row-tuple (%py-row srcs ()))))
      %py-cls-zip)))
(def %py-row-tuple (fn (_ r) (if (same? r %py-gen-done) r (python-tuple-new r))))
; the next item of each source, in order, or %py-gen-done once one has ended
(def %py-row
  (fn (self srcs acc)
    (if (null? srcs) (python-reverse acc)
      (%py-row-add self (rest srcs) acc (%py-iter-next (first srcs))))))
(def %py-row-add
  (fn (_ go srcs acc v) (if (same? v %py-gen-done) v (go srcs (pair v acc)))))
; all(it) and any(it) read only as far as the answer: a generator past the
; first false item, or the first true one, is left unread, as in CPython.
(def %py-all
  (fn (_ it)
    (def src (%py-iter-open it))
    (def go
      (fn (self)
        (def v (%py-iter-pull! src))
        (match
          ((same? v %py-gen-done) #t)
          ((%py-truthy v) (self))
          (#t #f))))
    (go)))
(def %py-any
  (fn (_ it)
    (def src (%py-iter-open it))
    (def go
      (fn (self)
        (def v (%py-iter-pull! src))
        (match
          ((same? v %py-gen-done) #f)
          ((%py-truthy v) #t)
          (#t (self)))))
    (go)))
; sorted(it): a stable merge sort on python-lt
(def %py-msort
  (fn (self l)
    (if (if (null? l) #t (null? (rest l))) l
      (let ((h (%py-split-half l (python-length l))))
        (%py-merge (self (first h)) (self (rest h)))))))
(def %py-split-half
  (fn (_ l n)
    (def go (fn (self k xs acc) (if (= k 0) (pair (python-reverse acc) xs) (self (- k 1) (rest xs) (pair (first xs) acc)))))
    (go (Num quotient n 2) l ())))
(def %py-merge
  (fn (self a b)
    (match
      ((null? a) b)
      ((null? b) a)
      ((%py-truthy (python-lt (first b) (first a)))
        (pair (first b) (self a (rest b))))
      (#t (pair (first a) (self (rest a) b))))))
(def %py-msort-by
  (fn (self l key)
    (if (if (null? l) #t (null? (rest l))) l
      (let ((h (%py-split-half l (python-length l))))
        (%py-merge-by (self (first h) key) (self (rest h) key) key)))))
(def %py-merge-by
  (fn (self a b key)
    (match
      ((null? a) b)
      ((null? b) a)
      ((%py-truthy (python-lt (key (first b)) (key (first a))))
        (pair (first b) (self a (rest b) key)))
      (#t (pair (first a) (self (rest a) b key))))))
(def %py-ident (fn (_ v) v))
(def %py-sorted
  (python-sig!
    (fn (_ it . a)
      (if (= (python-length a) 1)
        (Err raise (lit type) "sorted expected 1 argument, got 2" ())
        (let ((key (python-opt a 0 ())) (rev (python-opt a 1 #f)))
          (let ((l (%py-msort-by (python-iter-elems it) (if (null? key) %py-ident key))))
            (python-list-new (if (%py-truthy rev) (python-reverse l) l))))))
    "sorted" (list "iterable" "key" "reverse") 1 #f))

; next(it[, default]) and iter(x)
(def %py-next
  (fn (_ it . d)
    (def pull
      (fn (_)
        (match
          ((%py-gen-is it)
            (if (%py-coro-is it) (%py-not-iterator it) (%py-gen-resume it (lit send) ())))
          ((%py-it-is it) (%py-it-answer ((%py-it-step it))))
          ; a stream is its own iterator, over its lines
          ((python-io-is it)
            (let ((l (python-io-line! it))) (if (null? l) (python-raise-stop ()) l)))
          ((python-obj-is it)
            (let ((m (python-dunder it "__next__")))
              (if (null? m) (%py-not-iterator it) (m))))
          (#t (%py-not-iterator it)))))
    (if (null? d)
      (pull)
      (guard (e (if (%py-exc-match e %py-exc-StopIteration) (first d) (error e)))
        (pull)))))
; a builtin iterator's item, or the StopIteration its plain end raises
(def %py-it-answer
  (fn (_ v) (if (same? v %py-gen-done) (python-raise-stop ()) v)))
; 'list' object is not an iterator
(def %py-not-iterator
  (fn (_ v)
    (Err raise (lit type)
      (Str8 append "'"
        (Str8 append (python-class-name (python-type-of v)) "' object is not an iterator"))
      ())))
; iter(x): an object's own __iter__, or a generator over the source
; %py-iter-open makes of x -- so a value that is not iterable is refused here,
; as CPython refuses it, and not at the first next()
(def %py-iter
  (fn (_ v)
    (match
      ((%py-gen-is v) (%py-gen-iterable! v))
      ((%py-it-is v) v)
      ((python-io-is v) v)
      ((if (python-obj-is v) (not (null? (python-dunder v "__iter__"))) #f)
        (%py-iter-made ((python-dunder v "__iter__"))))
      ((if (%py-class-is v) (%py-meta-has? v "__iter__") #f)
        (%py-iter-made ((%py-meta-dunder v "__iter__"))))
      ((%py-range-is v) (%py-range-iter v))
      (#t (%py-src-gen (%py-iter-open v))))))
; What an __iter__ answered, as the iterator iter() hands back.  The __iter__ a
; subclass of list, dict, tuple, str or set inherits answers the value the
; instance carries, which is not an iterator yet; anything else stands as it is.
(def %py-iter-made (fn (_ it) (if (python-obj-is it) it (%py-iter it))))
(def %py-src-gen
  (fn (_ src)
    (%py-gen-new
      (fn (_ g)
        (def go
          (fn (self)
            (let ((v (%py-iter-pull! src)))
              (if (same? v %py-gen-done) () (%seq (%py-yield g v) (self))))))
        (go))
      "iterator")))

; A for loop PULLS: a generator or a builtin iterator one value per iteration
; (its prints interleave with the body's, and it may be infinite), anything
; else from its materialized element list.
; `who` is python-iter-elems' door: a caller may name itself in the refusal.
(def %py-iter-open
  (fn (_ v . who)
    (def elems
      (fn (_) (if (null? who) (python-iter-elems v) (python-iter-elems v (first who)))))
    (if (if (%py-gen-is v) #t (%py-it-is v)) (%py-gen-iterable! v)
      (if (python-obj-is v)
        ; an object with __iter__ whose iterator has __next__ is pulled a
        ; step at a time too, so a __next__ that prints or raises does so
        ; in step with the loop body
        (let ((it-m (python-dunder v "__iter__")))
          (if (null? it-m)
            ; the old sequence protocol, read a step at a time too
            (let ((gi (python-dunder v "__getitem__")))
              (if (null? gi)
                (pair (elems) ())
                (list (lit %py-cursor) (%py-getitem-steps gi))))
            (%py-open-answer (it-m))))
        ; a range is read a step at a time too, never built, and a stream a
        ; line at a time
        (match
          ((%py-list-is v) (%py-live-open v))
          ((%py-range-is v) (%py-range-iter v))
          ; a class its metaclass makes iterable, pulled as an object is
          ((if (%py-class-is v) (%py-meta-has? v "__iter__") #f)
            (%py-open-answer ((%py-meta-dunder v "__iter__"))))
          ((python-io-is v)
            (list (lit %py-cursor)
              (fn (_) (let ((l (python-io-line! v))) (if (null? l) %py-gen-done l)))))
          (#t (pair (elems) ())))))))
; The source for what an __iter__ answered.  An instance is pulled through its
; __next__, and one without is refused.  Anything else is opened as itself, so
; a generator gives one value a step and is left where a break left it, and
; the list a subclass carries is read live.
(def %py-open-answer
  (fn (_ it)
    (if (python-obj-is it)
      (let ((nx (python-dunder it "__next__")))
        (if (null? nx) (%py-iter-answer it) (list (lit %py-cursor) nx)))
      (%py-iter-open it))))
; A LOOP OVER A LIST READS THE LIST AS IT IS AT EACH STEP, as CPython's does:
; a store ahead of the loop is seen, an append is reached, and a delete or an
; insert moves what the next index finds.  The source is
; (%py-live V I Q E0): the list, how many items it has given, the pair it
; gave last, and the ELEMS that pair was found in.  While ELEMS is the same
; pair the next item is Q's rest, one step; once anything hung a new ELEMS
; (a delete, an insert, a sort, a copy made to store) the place is found
; again by index.  Once the list runs out the loop holds it no more, so it
; stays ended if the list grows after, as CPython's does.
;   A subclass that keeps list's __iter__ is read the same way, through the
; list it carries (%py-open-answer).  A for statement, iter(), a
; comprehension, enumerate, zip, map and filter all open their source here;
; `in` and unpacking read the list whole and do not.
; A fresh source starts with Q a stand-in pair whose rest is ELEMS, so the
; first step takes the same one-step path as every other.  Pairs are told
; apart with same?: eq? compares a pair's first data word, so a copy of the
; spine made to store is eq? to the old one whenever both begin with the
; same element.  The step is spelled in helper calls and match rather than
; let and if, which cost several times the objects a step.
(def %py-live-open
  (fn (_ v) (let ((e (%py-list-peek v))) (list (lit %py-live) v 0 (pair () e) e))))
; The common step, the list unchanged since the last, is two calls: this one
; and %py-live-give.  The paths into SRC, (%py-live V I Q E0), are spelled
; out because a helper or a let costs a call and a let a closure besides.
(def %py-live-pull!
  (fn (_ src)
    (match
      ((null? (first (rest src))) %py-gen-done)
      (#t
        (%py-live-give (rest src) (rest (rest src)) (rest (first (first (rest src))))
          (match
            ((same? (rest (first (first (rest src)))) (first (rest (rest (rest (rest src))))))
              (rest (first (rest (rest (rest src))))))
            (#t
              (%py-live-find (first (rest src)) (rest (first (first (rest src))))
                (first (rest (rest src)))))))))))
; the pair holding item I of ELEMS E, nil past the end, once ELEMS has changed
(def %py-live-find
  (fn (_ v e i)
    (match
      ((eq? i 0) e)
      ((int< (%py-list-count v) i) ())
      (#t (rest (%py-pair-at e (int- i 1)))))))
(def %py-live-give
  (fn (_ st r1 e nx)
    (match
      ((null? nx) (%seq (%set-first! st ()) %py-gen-done))
      (#t
        (%seq (%set-first! r1 (int+ (first r1) 1))
          (%seq (%set-first! (rest r1) nx)
            (%seq (%set-first! (rest (rest r1)) e) (first nx))))))))
(def %py-iter-pull!
  (fn (_ src)
    (python-gc-tick!)
    (match
      ((same? (first src) (lit %py-live)) (%py-live-pull! src))
      ((%py-gen-is src) (%py-gen-pull src))
      ((%py-it-is src)
        (guard (e (if (%py-exc-match e %py-exc-StopIteration) %py-gen-done (error e)))
          ((%py-it-step src))))
      ((eq? (first src) (lit %py-cursor))
        (guard (e (if (%py-exc-match e %py-exc-StopIteration) %py-gen-done (error e)))
          ((first (rest src)))))
      ((null? (first src)) %py-gen-done)
      (#t
        (let ((v (first (first src)))) (%set-first! src (rest (first src))) v)))))
; A comprehension clause runs F on each item of a source %py-iter-open
; opened.  A container's items are walked as the list they already are;
; anything read a step at a time -- a generator, an iterator, a range, an
; object's __iter__ -- is pulled one item per call, so a generator
; expression over one reads it in step with its own consumer, and a
; comprehension's prints interleave with its source's as in CPython.
(def %py-comp-each
  (fn (_ src f)
    (match
      ((same? (first src) (lit %py-live)) (%py-comp-live src f))
      ((if (%py-gen-is src) #f (if (%py-it-is src) #f (not (eq? (first src) (lit %py-cursor)))))
        (%py-comp-walk (first src) f))
      (#t (%py-comp-pull src f)))))
; a list, read as it is at each step
(def %py-comp-live
  (fn (self src f)
    (%py-comp-live-on self src f (%seq (python-gc-tick!) (%py-live-pull! src)))))
(def %py-comp-live-on
  (fn (_ go src f v) (match ((same? v %py-gen-done) ()) (#t (%seq (f v) (go src f))))))
(def %py-comp-walk
  (fn (self l f) (if (null? l) () (%seq (python-gc-tick!) (%seq (f (first l)) (self (rest l) f))))))
(def %py-comp-pull
  (fn (self src f)
    (def v (%py-iter-pull! src))
    (if (same? v %py-gen-done) () (%seq (f v) (self src f)))))

; The next item from an opened source, %py-gen-done at a plain end, or the
; StopIteration the source raised, raised as it came: what a builtin
; iterator's step reads its sources with.
(def %py-iter-next
  (fn (_ src)
    (match
      ((same? (first src) (lit %py-live)) (%py-live-pull! src))
      ((%py-it-is src) ((%py-it-step src)))
      ((%py-gen-is src)
        (if (eq? (%py-gen-status src) (lit done))
          %py-gen-done
          (%py-gen-resume src (lit send) ())))
      ((eq? (first src) (lit %py-cursor)) ((first (rest src))))
      ((null? (first src)) %py-gen-done)
      (#t
        (let ((v (first (first src)))) (%set-first! src (rest (first src))) v)))))

(python-sweep!)
(def %py-mktuple (fn (_ . elems) (python-tuple-new elems)))
; A *rest parameter arrives as an x list and becomes the tuple Python hands
; the function; a *spread at a call site concatenates argument segments.
(def python-tuple-of-list (fn (_ l) (python-tuple-new l)))

