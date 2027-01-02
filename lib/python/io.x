; # x-python -- Python on x-lang
;
; ## lib/python/io.x -- the io module
;
; @description StringIO and BytesIO, two names for one stream: a list of
;   elements, a position in it, and a closed flag.  The elements are code
;   points for the text one and bytes for the binary one, which is the only
;   difference between them -- what read and getvalue hand back, and what
;   write takes apart.  A file open() answers is that stream over a
;   descriptor, read a chunk at a time as it is asked for and written as it
;   is written to.  And the classes of the standard streams sys holds.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; A stream constructed from a buffer COPIES it: writing into the stream must
; not reach the bytes it was built from, which is what io_bytesio_cow asks.

(module python/io)
(import python/modules PyModule)
(import python/core
  make-instance make-type ps-bom-codec? ps-bom-len ps-bom8-start? ps-codec ps-decode-as ps-decode-from ps-encode
  ps-encode-as ps-encode-rest ps-stream-bom ps-stream-plain
  ps-write-bytes-to python-alist-find python-barr-is python-barr-set! python-boolnorm
  python-bytes-is python-bytes-list python-bytes-new python-class-name python-class-new
  python-class-qualname python-cls-object python-drop python-exc-FileExistsError
  python-exc-FileNotFoundError python-exc-IsADirectoryError python-exc-NotADirectoryError python-exc-OSError
  python-exc-PermissionError python-exc-ValueError python-fx- python-fx< python-instantiate
  python-iter-elems python-length python-list-cat python-list-new python-module-new
  python-native-of python-obj-attrs python-obj-class python-obj-new python-obj-set-attrs!
  python-opt python-raise python-raise-stop python-repr-of python-rev-onto python-reverse python-sig!
  python-str-cps python-str-display python-str-is python-str-new python-str-of-x python-subclass?
  python-sweep! python-text->x python-type-of type?)

(def %py-io ())
(def %py-io-new
  (fn (_ text? buf) (make-instance %py-io (list text? (list buf) (list 0) (list #f)))))
(def python-io-is (fn (_ v) (type? v %py-io)))
(def python-io-text? (fn (_ v) (first (first v))))
(def %py-io-buf (fn (_ v) (first (List ref 1 (first v)))))
(def %py-io-buf! (fn (_ v b) (%seq (%set-first! (List ref 1 (first v)) b) ())))
(def %py-io-pos (fn (_ v) (first (List ref 2 (first v)))))
(def %py-io-pos! (fn (_ v p) (%seq (%set-first! (List ref 2 (first v)) p) ())))
(def %py-io-closed? (fn (_ v) (first (List ref 3 (first v)))))

; A file is the same stream over a descriptor (python-open below).  A fifth
; field holds what it was opened as, (NAME MODE ENCODING), and a sixth what
; reading it keeps:
;
;   0 the descriptor        5 (ENCODING ERRORS NEWLINE CODEC), for text
;   1 bytes not yet decoded 6 the string each read fills
;   2 whether the end came  7 whether it reads
;   3 the position the      8 whether it writes
;     buffer starts at
;   4 whether a \r waits
;     for what follows it
;
; CODEC is a cell, (READS-AS BOM? DECODED): the codec the bytes are decoded
; in, nil while a BOM codec has not yet seen whether its start has a BOM;
; whether a write to a descriptor that cannot say where it is still owes the
; BOM; and how many bytes have been decoded since reading began, which is
; where an error's position counts from.
;
; The buffer holds what was read and not yet taken, so a file costs what is
; asked of it.  An in-memory stream has neither field, and its buffer starts
; at 0.
(def %py-io-chunk 8192)
(import x/core/doors str-make str-byte-ref char->int)
(import x/sys/stream)
(def %py-io-file-new
  (fn (_ text? info fd decode reads? writes? at)
    (make-instance %py-io
      (list text? (list ()) (list at) (list #f) info
        (list fd () #f at #f decode (str-make %py-io-chunk) reads? writes?)))))
(def %py-io-info
  (fn (_ v)
    (let ((r (rest (rest (rest (rest (first v)))))))
      (if (null? r) () (first r)))))
(def %py-io-file? (fn (_ v) (not (null? (%py-io-info v)))))
(def %py-io-st (fn (_ v k) (List ref k (List ref 5 (first v)))))
(def %py-io-st!
  (fn (_ v k x) (%seq (%set-first! (python-drop (List ref 5 (first v)) k) x) ())))
(def %py-io-base (fn (_ v) (if (%py-io-file? v) (%py-io-st v 3) 0)))
; what is buffered from the position on
(def %py-io-rest
  (fn (_ v) (python-drop (%py-io-buf v) (- (%py-io-pos v) (%py-io-base v)))))

(def %py-io-name
  (fn (_ v)
    (match
      ((null? (%py-io-info v)) (if (python-io-text? v) "io.StringIO" "io.BytesIO"))
      ((python-io-text? v) "_io.TextIOWrapper")
      ((not (%py-io-st v 8)) "_io.BufferedReader")
      ((%py-io-st v 7) "_io.BufferedRandom")
      (#t "_io.BufferedWriter"))))

; The class a stream answers to, for type() and isinstance: a file's is the
; one CPython opens it as.
(def python-io-class
  (fn (_ v)
    (match
      ((null? (%py-io-info v)) (if (python-io-text? v) python-cls-StringIO python-cls-BytesIO))
      ((python-io-text? v) %py-cls-TextIOWrapper)
      ((not (%py-io-st v 8)) %py-cls-BufferedReader)
      ((%py-io-st v 7) %py-cls-BufferedRandom)
      (#t %py-cls-BufferedWriter))))

; <io.StringIO object>, and a file as CPython prints one:
; <_io.TextIOWrapper name='a.txt' mode='r' encoding='utf-8'>, or for bytes
; <_io.BufferedReader name='a.txt'>.
(def %py-io-repr
  (fn (_ v)
    (let ((info (%py-io-info v)))
      (if (null? info)
        (Str8 append "<" (Str8 append (%py-io-name v) " object>"))
        (Str8 append "<"
          (Str8 append (%py-io-name v)
            (Str8 append " name="
              (Str8 append (python-repr-of (python-str-of-x (first info)))
                (if (python-io-text? v)
                  (Str8 append " mode="
                    (Str8 append (python-repr-of (python-str-of-x (first (rest info))))
                      (Str8 append " encoding="
                        (Str8 append (python-repr-of (python-str-of-x (first (rest (rest info))))) ">"))))
                  ">")))))))))

; CPython ends the sentence with a period for a file and without one for an
; in-memory stream.
(def %py-io-shut!
  (fn (_ v)
    (if (%py-io-closed? v)
      (Err raise (lit value)
        (if (%py-io-file? v) "I/O operation on closed file." "I/O operation on closed file")
        ())
      ())))

; An open stream that reads, or the refusal of one that does not.
(def %py-io-reads!
  (fn (_ v)
    (%seq (%py-io-shut! v)
      (if (if (%py-io-file? v) (not (%py-io-st v 7)) #f)
        (%py-io-refuse! "not readable")
        ()))))
(def %py-io-refuse!
  (fn (_ what)
    (python-raise
      (python-instantiate %py-exc-UnsupportedOperation (list (python-str-of-x what))))))

; A stream prints as its class and nothing about its contents, which is the
; layout every object here prints in; a file, as its name and mode too.
(set! %py-io
  (make-type
    "PY-IO"
    (list
      (pair (lit write) (fn (_ self) (display (%py-io-repr self)))))))

; --- the elements ---------------------------------------------------------------
; One list either way: code points for a text stream, bytes for a binary one.

(def %py-io-elems-of
  (fn (_ v x)
    (if (python-io-text? v)
      (if (python-str-is x) (python-str-cps x) (Err raise (lit type) "a str is required" ()))
      (if (python-bytes-is x) (python-bytes-list x) (Err raise (lit type) "a bytes-like object is required" ())))))

(def %py-io-value-of
  (fn (_ v el) (if (python-io-text? v) (python-str-new el) (python-bytes-new el))))

(def %py-io-zeros
  (fn (self k acc) (if (<= k 0) acc (self (- k 1) (pair 0 acc)))))

; The buffer with `new` laid over it at `at`, the gap NUL-filled when the
; position is past the end -- which is what seeking beyond it and writing
; leaves behind.
(def %py-io-lay
  (fn (self buf at new)
    (match
      ((null? new) buf)
      ((= at 0) (pair (first new) (self (if (null? buf) () (rest buf)) 0 (rest new))))
      ((null? buf) (pair 0 (self () (- at 1) new)))
      (#t (pair (first buf) (self (rest buf) (- at 1) new))))))

(def %py-io-take
  (fn (self l k acc)
    (if (= k 0) (python-reverse acc)
      (if (null? l) (python-reverse acc) (self (rest l) (python-fx- k 1) (pair (first l) acc))))))

(python-sweep!)
; --- reading a file ---------------------------------------------------------------

(def %py-io-bytes
  (fn (self s i acc)
    (if (python-fx< i 0) acc (self s (python-fx- i 1) (pair (char->int (str-byte-ref s i)) acc)))))

; One read of the descriptor: its bytes, none at the end.
(def %py-io-read-fd
  (fn (_ v)
    (let ((n (File read (%py-io-st v 0) (%py-io-st v 6) %py-io-chunk)))
      (if (< n 0)
        (%py-os-raise! (Err errno-of n) (first (%py-io-info v)))
        (%py-io-bytes (%py-io-st v 6) (- n 1) ())))))

; The next elements of a file, none once its end is reached: one read's bytes,
; or for text what they decode to.
(def %py-io-chunk!
  (fn (_ v)
    (if (%py-io-st v 2)
      ()
      (let ((bs (%py-io-read-fd v)))
        (%seq (if (null? bs) (%py-io-st! v 2 #t) ())
          (if (python-io-text? v) (%py-io-decode! v bs (null? bs)) bs))))))

; A FILE IS DECODED A PIECE AT A TIME, and a piece can end inside a
; character: the bytes of it that have arrived wait for the rest -- a utf-8
; sequence's start, an odd byte of utf-16 or the high half of a surrogate
; pair, a part of utf-32's four.  At the end of the file what waits is
; decoded as it stands.
;
; A BOM codec settles at the start what the rest is in.  utf-16 and utf-32
; take the byte order their BOM names and drop it, and refuse a stream with
; none, as CPython's file decoders do; utf-8-sig drops a BOM when there is one.
(def %py-io-cell (fn (_ v) (first (rest (rest (rest (%py-io-st v 5)))))))
(def %py-io-cell! (fn (_ v w) (%seq (%set-first! (%py-io-cell v) w) ())))

(def %py-io-decode!
  (fn (_ v bs last?)
    (let ((all (python-list-cat (%py-io-st v 1) bs)) (w (first (%py-io-cell v))))
      (if (null? w)
        (%py-io-decode-start! v all last?)
        (%py-io-decode-as! v all (%py-io-held w all last?) w last?)))))

; All but the last K bytes, decoded in ENC; the K wait.
(def %py-io-decode-as!
  (fn (_ v all k enc last?)
    (let ((n (- (python-length all) k)) (at (rest (rest (%py-io-cell v)))))
      (let ((cps (ps-decode-from (%py-io-take all n ()) enc
                   (first (rest (%py-io-st v 5))) (first at))))
        (%seq (%py-io-st! v 1 (python-drop all n))
          (%seq (%set-first! at (+ (first at) n))
            (%py-io-newlines! v cps last?)))))))

; How many bytes at the end wait, in the codec W.
(def %py-io-held
  (fn (_ w all last?)
    (if last?
      0
      (let ((c (ps-codec w)))
        (match
          ((eq? c (lit ascii)) 0)
          ((eq? c (lit utf-16-le)) (%py-io-tail16 (python-reverse all) #t))
          ((eq? c (lit utf-16-be)) (%py-io-tail16 (python-reverse all) #f))
          ((eq? c (lit utf-32-le)) (% (python-length all) 4))
          ((eq? c (lit utf-32-be)) (% (python-length all) 4))
          (#t (%py-io-tail (python-reverse all) 1)))))))

; How many bytes at the end begin a sequence the rest of has not arrived: R
; is the bytes backwards and K the count so far.
(def %py-io-tail
  (fn (self r k)
    (match
      ((null? r) 0)
      ((> k 3) 0)
      ((< (first r) 128) 0)
      ((< (first r) 192) (self (rest r) (+ k 1)))
      ((< k (match ((< (first r) 224) 2) ((< (first r) 240) 3) (#t 4))) k)
      (#t 0))))

; utf-16's: an odd byte, and before it a unit that is a high surrogate, whose
; high byte is D8 to DB.  R is the bytes backwards.
(def %py-io-tail16
  (fn (_ r le?)
    (let ((odd (% (python-length r) 2)))
      (let ((u (python-drop r odd)))
        (if (if (null? u) #t (null? (rest u)))
          odd
          (let ((hi (if le? (first u) (first (rest u)))))
            (if (if (< hi 216) #f (< hi 220)) (+ odd 2) odd)))))))

; The start of a BOM codec's file: its BOM, once enough has arrived to hold
; one, settles the codec.
(def %py-io-decode-start!
  (fn (_ v all last?)
    (let ((enc (first (%py-io-st v 5))))
      (let ((k (ps-bom-len enc)))
        (if (if (< (python-length all) k) (not last?) #f)
          (%seq (%py-io-st! v 1 all) ())
          (let ((w (ps-stream-bom enc all)))
            (match
              ((not (null? w))
                (%seq (%py-io-cell! v w)
                  (%py-io-decode-as! v all (%py-io-held w all last?) enc last?)))
              ; utf-8-sig: a file that is the start of a BOM and no more of it
              ; reads as nothing, and one with no BOM is utf-8
              ((= k 3)
                (if (if last? (ps-bom8-start? all) #f)
                  (%seq (%py-io-st! v 1 ()) ())
                  (%seq (%py-io-cell! v "utf-8")
                    (%py-io-decode-as! v all (%py-io-held "utf-8" all last?) "utf-8" last?))))
              (#t (%py-io-no-bom! v all last? enc k)))))))))

; utf-16 or utf-32 with no BOM: the file is read to its end, what there is
; decodes little-endian, which is where an error in it is reported, and then
; a stream of a whole unit or more is refused -- the order CPython's read()
; finds them in.
(def %py-io-no-bom!
  (fn (_ v all last? enc k)
   (if (not last?)
    (%seq (%py-io-st! v 1 all) ())
    (let ((plain (ps-stream-plain enc)))
      (let ((held (%py-io-held plain all last?)))
        (let ((out (%py-io-decode-as! v all held plain last?)))
          (if (< (- (python-length all) held) k)
            out
            (Err raise (lit unicode-decode)
              (if (= k 2)
                "'utf-16' codec can't decode bytes in position 0-1: Stream does not start with BOM"
                "'utf-32' codec can't decode bytes in position 0-3: Stream does not start with BOM")
              ()))))))))

; \r\n and a lone \r read as \n when the newline argument is None, the
; default.  A \r a read ends on waits for the next, which may begin with its
; \n.
(def %py-io-newlines!
  (fn (_ v cps last?)
    (if (not (null? (first (rest (rest (%py-io-st v 5))))))
      cps
      (let ((all (if (%py-io-st v 4) (pair 13 cps) cps)))
        (let ((r (python-reverse all)))
          (if (match (last? #f) ((null? r) #f) (#t (= (first r) 13)))
            (%seq (%py-io-st! v 4 #t) (%py-universal (python-reverse (rest r)) ()))
            (%seq (%py-io-st! v 4 #f) (%py-universal all ()))))))))

; What was taken leaves the buffer.
(def %py-io-trim!
  (fn (_ v)
    (if (%py-io-file? v)
      (let ((gone (- (%py-io-pos v) (%py-io-base v)))
            (held (python-length (%py-io-buf v))))
        (let ((k (if (> gone held) held gone)))
          (%seq (%py-io-buf! v (python-drop (%py-io-buf v) k))
            (%py-io-st! v 3 (+ (%py-io-base v) k)))))
      ())))

(def %py-io-member?
  (fn (self x l) (if (null? l) #f (if (= (first l) x) #t (self x (rest l))))))
(def %py-io-newline? (fn (_ l) (%py-io-member? 10 l)))

; WANT is a count of elements, () for all there is, or `line` for as far as
; the next \n: whether N elements, the newest of them C, are enough.
(def %py-io-enough?
  (fn (_ want n c)
    (match
      ((null? want) #f)
      ((eq? want (lit line)) (%py-io-newline? c))
      (#t (>= n want)))))

; Reads until there is enough or the file ends; the elements gather backwards.
(def %py-io-gather
  (fn (self v want n racc)
    (let ((c (%py-io-chunk! v)))
      (let ((more (python-rev-onto c racc)) (m (+ n (python-length c))))
        (if (if (%py-io-st v 2) #t (%py-io-enough? want m c))
          more
          (self v want m more))))))

; A file's buffer is brought to hold WANT from the position on, or all the
; file has left; an in-memory stream holds all it has already.
(def %py-io-need!
  (fn (_ v want)
    (if (%py-io-file? v)
      (%seq (%py-io-trim! v)
        (let ((have (%py-io-buf v)))
          (if (if (%py-io-st v 2) #t (%py-io-enough? want (python-length have) have))
            ()
            (%py-io-buf! v
              (python-reverse
                (%py-io-gather v want (python-length have) (python-reverse have)))))))
      ())))

; The descriptor's own offset moved, or the OSError that refuses it; a pipe's
; refusal is io.UnsupportedOperation.
(def %py-io-lseek!
  (fn (_ v off whence)
    (let ((p (File seek (%py-io-st v 0) off whence)))
      (match
        ((>= p 0) p)
        ((= (Err errno-of p) 29)
          (python-raise
            (python-instantiate %py-exc-UnsupportedOperation
              (list (python-str-of-x "underlying stream is not seekable")))))
        (#t (%py-os-raise! (Err errno-of p) (first (%py-io-info v))))))))

; Reading starts over at byte P, which is position AT.
(def %py-io-restart!
  (fn (_ v p at)
    (%seq (%py-io-lseek! v p (lit set))
     (%seq (if (python-io-text? v) (%py-io-reread! v p) ())
      (%seq (%py-io-buf! v ())
        (%seq (%py-io-st! v 1 ())
          (%seq (%py-io-st! v 2 #f)
            (%seq (%py-io-st! v 3 at)
              (%py-io-st! v 4 #f)))))))))

; A text file read again from its first byte looks for its BOM again; from
; anywhere else it reads as it would with none.
(def %py-io-reread!
  (fn (_ v p)
    (let ((enc (first (%py-io-st v 5))))
      (%seq (%py-io-cell! v (if (if (= p 0) (ps-bom-codec? enc) #f) () (ps-stream-plain enc)))
        (%set-first! (rest (rest (%py-io-cell v))) 0)))))

; Reads on, keeping nothing, until the buffer reaches the position or the
; file ends.
(def %py-io-forward!
  (fn (self v)
    (%seq (%py-io-trim! v)
      (if (match
            ((%py-io-st v 2) #t)
            (#t (>= (+ (%py-io-base v) (python-length (%py-io-buf v))) (%py-io-pos v))))
        ()
        (%seq (%py-io-buf! v (%py-io-chunk! v)) (self v))))))

; The position the file ends at, reading to it and keeping nothing.
(def %py-io-end!
  (fn (self v)
    (let ((end (+ (%py-io-base v) (python-length (%py-io-buf v)))))
      (if (%py-io-st v 2)
        end
        (%seq (%py-io-st! v 3 end)
          (%seq (%py-io-buf! v (%py-io-chunk! v)) (self v)))))))

; A position in bytes is the descriptor's offset, so a byte file seeks there
; and reads nothing.  A position in text is a count of code points, which
; only reading finds: backwards is from the start again.  A text file that
; does not read has only its descriptor to go by, and its positions are bytes.
(def %py-io-file-seek!
  (fn (_ v off whence)
    (if (if (python-io-text? v) (%py-io-st v 7) #f)
      (let ((p (+ off (match
                        ((= whence 1) (%py-io-pos v))
                        ((= whence 2) (%py-io-end! v))
                        (#t 0)))))
        (if (< p 0)
          (Err raise (lit value) "negative seek value" ())
          (%seq (if (< p (%py-io-base v)) (%py-io-restart! v 0 0) ())
            (%seq (%py-io-pos! v p)
              (%seq (%py-io-forward! v) p)))))
      (let ((p (if (= whence 2)
                 (%py-io-lseek! v off (lit end))
                 (%py-io-lseek! v (+ off (if (= whence 1) (%py-io-pos v) 0)) (lit set)))))
        (%seq (%py-io-restart! v p p)
          (%seq (%py-io-pos! v p) p))))))

(def %py-io-close!
  (fn (_ v)
    (%seq
      (if (if (%py-io-file? v) (not (%py-io-closed? v)) #f)
        (File close (%py-io-st v 0))
        ())
      (%seq (%set-first! (List ref 3 (first v)) #t) ()))))

(python-sweep!)
; --- writing a file ---------------------------------------------------------------
; A write goes to the descriptor as it is made: nothing waits in a buffer, so
; a file that is never closed has what was written to it.

; BS written, all of it.
(def %py-io-put!
  (fn (self v bs)
    (if (null? bs)
      ()
      (let ((n (ps-write-bytes-to (%py-io-st v 0) bs)))
        (match
          ((< n 0) (%py-os-raise! (Err errno-of n) (first (%py-io-info v))))
          ((< n (python-length bs)) (self v (python-drop bs n)))
          (#t ()))))))

; What a write takes: a str for text, bytes or a bytearray for bytes.
(def %py-io-written
  (fn (_ v x)
    (match
      ((python-io-text? v)
        (if (python-str-is x)
          (python-str-cps x)
          (Err raise (lit type)
            (Str8 append "write() argument must be str, not "
              (python-class-name (python-type-of x))) ())))
      ((python-bytes-is x) (python-bytes-list x))
      (#t
        (Err raise (lit type)
          (Str8 append "a bytes-like object is required, not '"
            (Str8 append (python-class-name (python-type-of x)) "'")) ())))))

; The bytes text goes out as: each \n as the newline argument when that is
; \r or \r\n, and the whole in the file's encoding -- with its BOM only when
; the write is at the file's first byte.
(def %py-io-encoded
  (fn (_ v cps)
    (let ((d (%py-io-st v 5)))
      (let ((nl (first (rest (rest d)))))
        (%py-io-encode-for v
          (if (null? nl) cps
            (let ((to (python-str-cps nl)))
              (if (%py-io-member? 13 to) (%py-io-turn cps to ()) cps)))
          (first d) (first (rest d)))))))
(def %py-io-encode-for
  (fn (_ v cps enc errors)
    (if (%py-io-bom-now? v)
      (ps-encode-as cps enc errors)
      (ps-encode-rest cps enc errors))))

; A descriptor that cannot say where it is owes the BOM to its first write.
(def %py-io-bom-now?
  (fn (_ v)
    (if (ps-bom-codec? (first (%py-io-st v 5)))
      (let ((p (File seek (%py-io-st v 0) 0 (lit cur))) (c (%py-io-cell v)))
        (let ((now (if (< p 0) (first (rest c)) (= p 0))))
          (%seq (%set-first! (rest c) #f) now)))
      #f)))

(def %py-io-turn
  (fn (self cps to acc)
    (match
      ((null? cps) (python-reverse acc))
      ((= (first cps) 10) (self (rest cps) to (python-rev-onto to acc)))
      (#t (self (rest cps) to (pair (first cps) acc))))))

; What was read ahead of the position is let go before a write.  In bytes
; the descriptor's offset is brought back to the position, which is that
; offset.  In text the write lands where the descriptor is, past what was
; read ahead, and what was read and not taken is dropped: CPython's text
; files do the same, and a program that means the position seeks to it.
(def %py-io-sync!
  (fn (_ v)
    (%seq (%py-io-trim! v)
      (match
        ((not (%py-io-st v 7)) ())
        ((python-io-text? v)
          (%py-io-restart! v (%py-io-lseek! v 0 (lit cur)) (%py-io-pos v)))
        (#t (%py-io-restart! v (%py-io-pos v) (%py-io-pos v)))))))

(def %py-io-file-write!
  (fn (_ v x)
    (if (not (%py-io-st v 8))
      (%py-io-refuse! "not writable")
      (let ((new (%py-io-written v x)))
        (%seq (%py-io-sync! v)
          (%seq (%py-io-put! v (if (python-io-text? v) (%py-io-encoded v new) new))
            (%seq (%py-io-wrote! v (python-length new))
              (python-length new))))))))

; After a write the position is past it; in bytes that is where the
; descriptor is, which for a file that appends is its end.
(def %py-io-wrote!
  (fn (_ v n)
    (let ((p (if (python-io-text? v)
               (+ (%py-io-pos v) n)
               (%py-io-lseek! v 0 (lit cur)))))
      (%seq (%py-io-pos! v p)
        (%seq (%py-io-buf! v ())
          (%seq (%py-io-st! v 3 p) (%py-io-st! v 2 #f)))))))

; truncate(), truncate(None): at the position; truncate(n): at n bytes.  The
; position stays.  A text file's position is not a count of bytes, so with
; text read and not taken there is no saying where it is, and truncate()
; wants its size.
(def %py-io-truncate!
  (fn (_ v . more)
    (%seq (%py-io-shut! v)
      (if (not (if (%py-io-file? v) (%py-io-st v 8) #f))
        (%py-io-refuse! "truncate")
        (%seq
          (if (match
                ((not (python-io-text? v)) #f)
                ((not (null? more)) (null? (first more)))
                (#t #t))
            (%seq (%py-io-trim! v)
              (if (if (null? (%py-io-buf v)) (null? (%py-io-st v 1)) #f)
                ()
                (%py-io-refuse! "truncate() after a read wants a size")))
            ())
          (%seq (%py-io-sync! v)
            (let ((n (match
                       ((null? more) (%py-io-lseek! v 0 (lit cur)))
                       ((null? (first more)) (%py-io-lseek! v 0 (lit cur)))
                       (#t (python-boolnorm (first more))))))
              (let ((r (File truncate (%py-io-st v 0) n)))
                (if (< r 0)
                  (%py-os-raise! (Err errno-of r) (first (%py-io-info v)))
                  n)))))))))

; --- the operations ---------------------------------------------------------------

(def %py-io-write!
  (fn (_ v x)
    (%seq (%py-io-shut! v)
      (if (%py-io-file? v)
        (%py-io-file-write! v x)
        (let ((new (%py-io-elems-of v x)))
          (%seq
            (%py-io-buf! v (%py-io-lay (%py-io-buf v) (%py-io-pos v) new))
            (%seq (%py-io-pos! v (+ (%py-io-pos v) (python-length new)))
              (python-length new))))))))

; GOT is taken: the position moves past it and a file's buffer lets it go.
(def %py-io-took!
  (fn (_ v got)
    (%seq (%py-io-pos! v (+ (%py-io-pos v) (python-length got)))
      (%seq (%py-io-trim! v) got))))

; read(), read(None) and read(-1) are all there is; read(n) at most n.
(def %py-io-read
  (fn (_ v . more)
    (%seq (%py-io-reads! v)
      (let ((n (match
                 ((null? more) ())
                 ((null? (first more)) ())
                 ((< (python-boolnorm (first more)) 0) ())
                 (#t (python-boolnorm (first more))))))
        (%seq (%py-io-need! v n)
          (%py-io-value-of v
            (%py-io-took! v
              (if (null? n) (%py-io-rest v) (%py-io-take (%py-io-rest v) n ())))))))))

(def %py-io-getvalue
  (fn (_ v) (%seq (%py-io-shut! v) (%py-io-value-of v (%py-io-buf v)))))

; seek(n), seek(n, 0|1|2): from the start, from here, from the end.  A
; position past the end is allowed; it is the write that fills the gap.
(def %py-io-seek!
  (fn (_ v n . more)
    (%seq (%py-io-shut! v)
      (let ((whence (if (null? more) 0 (python-boolnorm (first more)))))
        (if (%py-io-file? v)
          (%py-io-file-seek! v (python-boolnorm n) whence)
          (let ((base (match
                        ((= whence 1) (%py-io-pos v))
                        ((= whence 2) (python-length (%py-io-buf v)))
                        (#t 0))))
            (let ((p (+ base (python-boolnorm n))))
              (if (< p 0)
                (Err raise (lit value) "negative seek value" ())
                (%seq (%py-io-pos! v p) p)))))))))

(def %py-io-readinto!
  (fn (_ v arr)
    (%seq (%py-io-reads! v)
      (if (not (python-barr-is arr))
        (Err raise (lit type) "readinto() wants a bytearray" ())
        (let ((room (python-length (python-bytes-list arr))))
          (%seq (%py-io-need! v room)
            (let ((got (%py-io-took! v (%py-io-take (%py-io-rest v) room ()))))
              (%seq (python-barr-set! arr (%py-io-lay (python-bytes-list arr) 0 got))
                (python-length got)))))))))

; Iterating a stream answers its remaining LINES, each keeping its newline.
(def %py-io-lines
  (fn (self v el acc cur)
    (if (null? el)
      (python-reverse (if (null? cur) acc (pair (%py-io-value-of v (python-reverse cur)) acc)))
      (if (= (first el) 10)
        (self v (rest el) (pair (%py-io-value-of v (python-reverse (pair 10 cur))) acc) ())
        (self v (rest el) acc (pair (first el) cur))))))

(def %py-io-elems
  (fn (_ v) (%py-io-lines v (%py-io-rest v) () ())))

; All the lines left, for what wants the whole of them -- list(f),
; readlines() -- with the position where the last of them ended.
(def python-io-drain!
  (fn (_ v)
    (%seq (%py-io-reads! v)
      (%seq (%py-io-need! v ())
        (let ((ls (%py-io-elems v)))
          (%seq (%py-io-pos! v (+ (%py-io-base v) (python-length (%py-io-buf v))))
            (%seq (%py-io-trim! v) ls)))))))

(def %py-io-iter! (fn (_ v) (python-list-new (python-io-drain! v))))

; The elements up to and with the next \n.
(def %py-io-line-take
  (fn (self l acc)
    (match
      ((null? l) (python-reverse acc))
      ((= (first l) 10) (python-reverse (pair 10 acc)))
      (#t (self (rest l) (pair (first l) acc))))))

; The next line, None when there is none: what a for loop and next() pull, so
; a file is read as far as the loop has come.
(def python-io-line!
  (fn (_ v)
    (%seq (%py-io-reads! v)
      (%seq (%py-io-need! v (lit line))
        (let ((got (%py-io-took! v (%py-io-line-take (%py-io-rest v) ()))))
          (if (null? got) () (%py-io-value-of v got)))))))

(def %py-io-each
  (fn (self f l) (if (null? l) () (%seq (f (first l)) (self f (rest l))))))

(def %py-io-readline
  (fn (_ v)
    (let ((l (python-io-line! v)))
      (if (null? l) (%py-io-value-of v ()) l))))

(python-sweep!)
; --- the surfaces -----------------------------------------------------------------

(def python-io-attr
  (fn (_ v name)
    (match
      ((Str8 =? name "write") (fn (_ x) (%py-io-write! v x)))
      ((Str8 =? name "read") (fn (_ . a) (apply %py-io-read (pair v a))))
      ((if (%py-io-file? v) #f (Str8 =? name "getvalue")) (fn (_) (%py-io-getvalue v)))
      ((if (%py-io-file? v) (Str8 =? name "fileno") #f)
        (fn (_)
          (if (%py-io-closed? v)
            (Err raise (lit value) "I/O operation on closed file" ())
            (%py-io-st v 0))))
      ((Str8 =? name "tell") (fn (_) (%py-io-pos v)))
      ((Str8 =? name "seek") (fn (_ n . a) (apply %py-io-seek! (pair v (pair n a)))))
      ((Str8 =? name "readinto") (fn (_ arr) (%py-io-readinto! v arr)))
      ((Str8 =? name "readline") (fn (_) (%py-io-readline v)))
      ((Str8 =? name "flush") (fn (_) (%py-io-shut! v)))
      ((Str8 =? name "close") (fn (_) (%py-io-close! v)))
      ((Str8 =? name "__enter__") (fn (_) (%seq (%py-io-shut! v) v)))
      ((Str8 =? name "__exit__") (fn (_ . a) (%py-io-close! v)))
      ((Str8 =? name "__iter__") (fn (_) (%seq (%py-io-shut! v) v)))
      ((Str8 =? name "__next__")
        (fn (_) (let ((l (python-io-line! v))) (if (null? l) (python-raise-stop ()) l))))
      ((Str8 =? name "readlines") (fn (_) (%py-io-iter! v)))
      ((Str8 =? name "closed") (%py-io-closed? v))
      ((Str8 =? name "readable")
        (fn (_) (%seq (%py-io-shut! v) (if (%py-io-file? v) (%py-io-st v 7) #t))))
      ((Str8 =? name "writable")
        (fn (_) (%seq (%py-io-shut! v) (if (%py-io-file? v) (%py-io-st v 8) #t))))
      ((Str8 =? name "writelines")
        (fn (_ lines)
          (%seq (%py-io-each (fn (_ x) (%py-io-write! v x)) (python-iter-elems lines)) ())))
      ((Str8 =? name "truncate") (fn (_ . a) (apply %py-io-truncate! (pair v a))))
      ((Str8 =? name "seekable")
        (fn (_)
          (%seq (%py-io-shut! v)
            (if (%py-io-file? v) (>= (File seek (%py-io-st v 0) 0 (lit cur)) 0) #t))))
      ; what a file was opened as
      ((if (null? (%py-io-info v)) #f (Str8 =? name "name"))
        (python-str-of-x (first (%py-io-info v))))
      ((if (null? (%py-io-info v)) #f (Str8 =? name "mode"))
        (python-str-of-x (first (rest (%py-io-info v)))))
      ((if (null? (%py-io-info v)) #f (if (python-io-text? v) (Str8 =? name "encoding") #f))
        (python-str-of-x (first (rest (rest (%py-io-info v))))))
      (#t
        (Err raise (lit attribute)
          (Str8 append (Str8 append "'" (%py-io-name v))
            (Str8 append "' object has no attribute '" (Str8 append name "'"))) ())))))

(def %py-io-methods
  (fn (_ text?)
    (list
      (pair "%ctor"
        (fn (_ . a)
          (%py-io-new text?
            (if (null? a) ()
              (if (null? (first a)) ()
                (%py-io-elems-of (%py-io-new text? ()) (first a)))))))
      (pair "write" (python-sig! (fn (_ o x) (%py-io-write! (python-native-of o) x))
                      "write" (list "self" "s") 2 #f () () #t))
      (pair "read" (python-sig! (fn (_ o . a) (apply %py-io-read (pair (python-native-of o) a)))
                     "read" (list "self") 1 #t () () #t))
      (pair "getvalue" (python-sig! (fn (_ o) (%py-io-getvalue (python-native-of o)))
                         "getvalue" (list "self") 1 #f () () #t))
      (pair "tell" (python-sig! (fn (_ o) (%py-io-pos (python-native-of o)))
                     "tell" (list "self") 1 #f () () #t))
      (pair "seek" (python-sig! (fn (_ o n . a) (apply %py-io-seek! (pair (python-native-of o) (pair n a))))
                     "seek" (list "self" "pos") 2 #t () () #t))
      (pair "readinto" (python-sig! (fn (_ o arr) (%py-io-readinto! (python-native-of o) arr))
                         "readinto" (list "self" "buf") 2 #f () () #t))
      (pair "readline" (python-sig! (fn (_ o) (%py-io-readline (python-native-of o)))
                         "readline" (list "self") 1 #f () () #t))
      (pair "flush" (python-sig! (fn (_ o) ()) "flush" (list "self") 1 #f () () #t))
      (pair "close"
        (python-sig! (fn (_ o) (%py-io-close! (python-native-of o)))
          "close" (list "self") 1 #f () () #t))
      (pair "__enter__" (fn (_ o) o))
      (pair "__exit__"
        (fn (_ o . a) (%py-io-close! (python-native-of o))))
      (pair "__iter__" (fn (_ o) (%py-io-iter! (python-native-of o))))
      (pair "__repr__" (fn (_ o) (Str8 append "<" (Str8 append (%py-io-name (python-native-of o)) " object>"))))
      (pair "__str__" (fn (_ o) (Str8 append "<" (Str8 append (%py-io-name (python-native-of o)) " object>")))))))

; IOBase carries no behaviour of its own: it is the base a program writes its
; own stream against, and `print(..., file=x)` asks that object for write.
(def %py-cls-IOBase (python-class-new "IOBase" python-cls-object () "io.IOBase"))
(def python-cls-StringIO
  (python-class-new "StringIO" %py-cls-IOBase (%py-io-methods #t) "io.StringIO"))
(def python-cls-BytesIO
  (python-class-new "BytesIO" %py-cls-IOBase (%py-io-methods #f) "io.BytesIO"))

; What a write to a stream that cannot take one raises: an OSError, and a
; ValueError too, so either handler catches it.
(def %py-exc-UnsupportedOperation
  (python-class-new "UnsupportedOperation" (list python-exc-OSError python-exc-ValueError) ()
    "io.UnsupportedOperation"))

; --- the standard streams ---------------------------------------------------------
; sys.stdin, sys.stdout and sys.stderr: a text stream over a file descriptor,
; with the byte stream beneath it as `buffer`.  Each is an ordinary instance
; carrying name, mode and encoding as attributes, as CPython's do, and its
; descriptor under "%fd" and whether it writes under "%out?" -- keys no Python
; identifier can spell.
;
; Text written to stdout takes print's own door, and to any other descriptor
; goes out as its utf-8 bytes; bytes go straight to the descriptor.  Reading
; stdin is not offered: the interpreter's own reader takes its input from that
; descriptor, at the REPL and under the spec harness alike, and a read here
; would take from underneath it.

(def %py-io-row
  (fn (_ o k)
    (let ((e (python-alist-find k (python-obj-attrs o))))
      (if (null? e)
        (Err raise (lit value) "I/O operation on uninitialized object" ())
        (rest e)))))

; sys.stdout and sys.stderr name descriptors 1 and 2, and what is written to
; them goes to the streams the session is on: the top of the output stack and
; of the error stack (x/sys/stream), which a caller may have pushed a
; descriptor on.  Any other descriptor is written as it is.
(def %py-io-live-fd
  (fn (_ fd)
    (if (= fd 1) (Stream output-fd) (if (= fd 2) (Stream error-fd) fd))))

(def %py-io-put-text
  (fn (_ fd cps)
    (if (= fd 1) (python-str-display cps)
      (ps-write-bytes-to (%py-io-live-fd fd) (ps-encode cps ())))))

(def %py-io-writable!
  (fn (_ o)
    (if (%py-io-row o "%out?")
      ()
      (python-raise
        (python-instantiate %py-exc-UnsupportedOperation (list (python-str-of-x "not writable")))))))

(def %py-io-std-write
  (fn (_ o s)
    (%seq (%py-io-writable! o)
      (if (python-str-is s)
        (%seq (%py-io-put-text (%py-io-row o "%fd") (python-str-cps s))
          (python-length (python-str-cps s)))
        (Err raise (lit type)
          (Str8 append "write() argument must be str, not "
            (python-class-name (python-type-of s))) ())))))

(def %py-io-std-write-bytes
  (fn (_ o b)
    (%seq (%py-io-writable! o)
      (if (python-bytes-is b)
        (let ((bs (python-bytes-list b)))
          (%seq (ps-write-bytes-to (%py-io-live-fd (%py-io-row o "%fd")) bs)
            (python-length bs)))
        (Err raise (lit type)
          (Str8 append "a bytes-like object is required, not '"
            (Str8 append (python-class-name (python-type-of b)) "'")) ())))))

; <_io.TextIOWrapper name='<stdout>' mode='w' encoding='utf-8'>, and the byte
; stream beneath it as <_io.BufferedWriter name='<stdout>'>.
(def %py-io-std-repr
  (fn (_ o)
    (let ((head (Str8 append "<"
                  (Str8 append (python-class-qualname (python-obj-class o))
                    (Str8 append " name=" (python-repr-of (%py-io-row o "name")))))))
      (if (python-subclass? (python-obj-class o) %py-cls-TextIOWrapper)
        (Str8 append head
          (Str8 append " mode="
            (Str8 append (python-repr-of (%py-io-row o "mode"))
              (Str8 append " encoding="
                (Str8 append (python-repr-of (%py-io-row o "encoding")) ">")))))
        (Str8 append head ">")))))

(def %py-io-std-methods
  (fn (_ write)
    (list
      (pair "write" (python-sig! write "write" (list "self" "s") 2 #f () () #t))
      (pair "flush" (python-sig! (fn (_ o) ()) "flush" (list "self") 1 #f () () #t))
      (pair "fileno"
        (python-sig! (fn (_ o) (%py-io-row o "%fd")) "fileno" (list "self") 1 #f () () #t))
      (pair "__repr__" %py-io-std-repr)
      (pair "__str__" %py-io-std-repr))))

(def %py-cls-TextIOWrapper
  (python-class-new "TextIOWrapper" %py-cls-IOBase (%py-io-std-methods %py-io-std-write)
    "_io.TextIOWrapper"))
(def %py-cls-BufferedWriter
  (python-class-new "BufferedWriter" %py-cls-IOBase (%py-io-std-methods %py-io-std-write-bytes)
    "_io.BufferedWriter"))
(def %py-cls-BufferedReader
  (python-class-new "BufferedReader" %py-cls-IOBase (%py-io-std-methods %py-io-std-write-bytes)
    "_io.BufferedReader"))
(def %py-cls-BufferedRandom
  (python-class-new "BufferedRandom" %py-cls-IOBase (%py-io-std-methods %py-io-std-write-bytes)
    "_io.BufferedRandom"))

; One standard stream: fd, its name as CPython spells it, and whether it writes.
(def python-io-std
  (fn (_ fd name out?)
    (let ((raw (python-obj-new (if out? %py-cls-BufferedWriter %py-cls-BufferedReader)))
          (text (python-obj-new %py-cls-TextIOWrapper)))
      (%seq
        (python-obj-set-attrs! raw
          (list (pair "%fd" fd) (pair "%out?" out?)
            (pair "name" (python-str-of-x name))
            (pair "mode" (python-str-of-x (if out? "wb" "rb")))))
        (%seq
          (python-obj-set-attrs! text
            (list (pair "%fd" fd) (pair "%out?" out?)
              (pair "name" (python-str-of-x name))
              (pair "mode" (python-str-of-x (if out? "w" "r")))
              (pair "encoding" (python-str-of-x "utf-8"))
              (pair "buffer" raw)))
          text)))))

(python-sweep!)
; --- files --------------------------------------------------------------------------
; open(file, mode='r', buffering, encoding, errors, newline, closefd, opener): a
; file opened as the mode says -- r to read, w to write from empty, a to
; write at the end, x to write a file that must not exist yet, each with a +
; to do both.  Opening one reads nothing: what is asked of it is read from its
; descriptor a chunk at a time -- the text the bytes decode to, or, with a b
; in the mode, the bytes themselves -- a write goes to the descriptor as it
; is made, and close() closes it.  A text read turns \r\n and \r into \n
; unless the newline argument asks otherwise, as CPython's universal newlines
; do.  A relative path is the working directory's, as the process has it.
(def python-open
  (python-sig!
    (fn (_ file . a)
      (def mode (%py-open-text (python-opt a 0 ()) "r"))
      (def encoding (python-opt a 2 ()))
      (def binary? (%py-open-has? mode "b"))
      (%py-open-mode! mode binary? encoding)
      (def path
        (if (python-str-is file)
          (python-text->x file)
          (Err raise (lit type) "open() takes a path as a str here" ())))
      (def enc (%py-open-text encoding "utf-8"))
      ; an encoding nothing here knows is refused before the file is opened
      (if binary? () (ps-codec enc))
      (def both? (%py-open-has? mode "+"))
      (def reads? (if both? #t (%py-open-has? mode "r")))
      (def writes? (if both? #t (not (%py-open-has? mode "r"))))
      (def fd (%py-open-fd path (%py-open-flags mode both?)))
      ; a file that appends starts at its end
      (def at (if (%py-open-has? mode "a") (File seek fd 0 (lit end)) 0))
      (if binary?
        (%py-io-file-new #f (list path (%py-open-bytes-mode mode both?) ()) fd ()
          reads? writes? at)
        (%py-io-file-new #t (list path mode enc) fd
          (list enc (%py-open-text (python-opt a 3 ()) "strict") (python-opt a 4 ())
            (list (if (if (= at 0) (ps-bom-codec? enc) #f) () (ps-stream-plain enc)) #t 0))
          reads? writes? at)))
    "open" (list "file" "mode" "buffering" "encoding" "errors" "newline" "closefd" "opener")
    1 #f))

(def %py-open-has?
  (fn (_ mode c) (not (null? (Str8 index-of c mode)))))

; What the platform's open is asked for.
(def %py-open-flags
  (fn (_ mode both?)
    (pair (if both? (lit rdwr) (if (%py-open-has? mode "r") (lit rdonly) (lit wronly)))
      (match
        ((%py-open-has? mode "w") (list (lit creat) (lit trunc)))
        ((%py-open-has? mode "a") (list (lit creat) (lit append)))
        ((%py-open-has? mode "x") (list (lit creat) (lit excl)))
        (#t ())))))

; The mode a byte file answers, which is CPython's spelling and not the one
; it was opened with: xb, ab, rb+ for any that reads and writes, wb, rb.
(def %py-open-bytes-mode
  (fn (_ mode both?)
    (match
      ((%py-open-has? mode "x") (if both? "xb+" "xb"))
      ((%py-open-has? mode "a") (if both? "ab+" "ab"))
      (both? "rb+")
      ((%py-open-has? mode "w") "wb")
      (#t "rb"))))

; The descriptor, or the OSError that says why there is none.  A directory
; opens to read as a descriptor nothing can be read from, so it is refused
; here, as CPython refuses it.  A file made here is made readable and
; writable by all, less what the process's umask takes away.
(def %py-open-fd
  (fn (_ path flags)
    (if (%py-open-dir? path)
      (%py-os-raise! 21 path)
      (let ((fd (File open path flags 438)))
        (if (< fd 0) (%py-os-raise! (Err errno-of fd) path) fd)))))
; the file type bits of the mode say directory
(def %py-open-dir?
  (fn (_ path)
    (let ((mode (guard (_ ()) (Assoc get (lit mode) (File stat path)))))
      (if (null? mode) #f (= (Num quotient (% mode 65536) 4096) 4)))))

; OSError(errno, strerror, filename), as the class CPython has for the errno.
(def %py-os-raise!
  (fn (_ en path)
    (python-raise
      (python-instantiate
        (match
          ((= en 2) python-exc-FileNotFoundError)
          ((= en 13) python-exc-PermissionError)
          ((= en 17) python-exc-FileExistsError)
          ((= en 20) python-exc-NotADirectoryError)
          ((= en 21) python-exc-IsADirectoryError)
          (#t python-exc-OSError))
        (list en (python-str-of-x (%py-os-text en)) (python-str-of-x path))))))
; the platform's message for an errno, without the operation it leads with
(def %py-os-text
  (fn (_ en)
    (let ((m ((Err from-errno en (lit io)) msg)))
      (Str8 sub 4 (- (Str8 length m) 4) m))))

; A text argument or its default when None.
(def %py-open-text
  (fn (_ v dflt)
    (match
      ((null? v) dflt)
      ((python-str-is v) (python-text->x v))
      (#t (Err raise (lit type) "open() takes its mode, encoding and errors as strs" ())))))

; What CPython refuses in a mode is refused here, in its words and its order.
(def %py-open-mode!
  (fn (_ mode binary? encoding)
    (let ((n (%py-open-count mode (list "r" "w" "a" "x") 0)))
      (match
        ((not (%py-open-only? mode 0 ""))
          (Err raise (lit value) (Str8 append "invalid mode: '" (Str8 append mode "'")) ()))
        ((if binary? (%py-open-has? mode "t") #f)
          (Err raise (lit value) "can't have text and binary mode at once" ()))
        ((> n 1)
          (Err raise (lit value) "must have exactly one of create/read/write/append mode" ()))
        ((= n 0)
          (Err raise (lit value)
            "Must have exactly one of create/read/write/append mode and at most one plus"
            ()))
        ((if binary? (not (null? encoding)) #f)
          (Err raise (lit value) "binary mode doesn't take an encoding argument" ()))
        (#t ())))))
(def %py-open-count
  (fn (self mode cs n)
    (if (null? cs) n
      (self mode (rest cs) (if (%py-open-has? mode (first cs)) (+ n 1) n)))))
; every character one a mode may hold, and none of them twice
(def %py-open-only?
  (fn (self mode i seen)
    (if (>= i (Str8 length mode))
      #t
      (let ((c (Str8 sub i 1 mode)))
        (match
          ((not (%py-open-has? "rwaxbt+" c)) #f)
          ((%py-open-has? seen c) #f)
          (#t (self mode (+ i 1) (Str8 append seen c))))))))

; \r\n and a lone \r read as \n when NEWLINE is None, the default.
(def %py-universal
  (fn (_ cps newline)
    (if (null? newline) (%py-universal-go cps ()) cps)))
(def %py-universal-go
  (fn (self cps acc)
    (if (null? cps)
      (python-reverse acc)
      (if (= (first cps) 13)
        (if (if (null? (rest cps)) #f (= (first (rest cps)) 10))
          (self (rest (rest cps)) (pair 10 acc))
          (self (rest cps) (pair 10 acc)))
        (self (rest cps) (pair (first cps) acc))))))

(def python-io-module
  (fn (_)
    (python-module-new "io"
      (list
        (pair "StringIO" python-cls-StringIO)
        (pair "BytesIO" python-cls-BytesIO)
        (pair "IOBase" %py-cls-IOBase)
        (pair "UnsupportedOperation" %py-exc-UnsupportedOperation)
        (pair "open" python-open)))))

; The row in the table of built-in modules (python/modules).
(PyModule def-static! (lit io) (fn (_ cls) (python-io-module)))

(def python-os-raise! %py-os-raise!)

(provide python/io
  python-os-raise! python-cls-BytesIO python-cls-StringIO python-io-attr python-io-class python-io-drain! python-io-is
  python-io-line! python-io-module python-io-std python-io-text? python-open)
