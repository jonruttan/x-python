; # x-python -- Python on x-lang
;
; ## lib/python/_time.x -- the _time module
;
; @description The clocks and the time zone that time.py reads: the wall
;   clock, the process's CPU clock, a wait, the local zone at an instant, and
;   local civil fields back to seconds.
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;     ., .,
;     {O,O}
;     (   )
;      " "
;
; THE SPLIT IS random's: what Python cannot reach is here, and stdlib/time.py
; builds the module a program imports on it.  Each function is one of the
; platform's Sys doors, which are libc's, and each answers ints and strs
; only -- the floats a program sees are time.py's arithmetic on them.
;
;   now()                    (seconds, microseconds) since the epoch, UTC
;   clock()                  the process's CPU time, in microseconds
;   usleep(n)                wait n microseconds
;   zone(secs)               (seconds east of UTC, abbreviation, 1 if daylight
;                            time else 0) for the local zone at that instant
;   mktime(y, mo, d, h, mi, s)   the instant those local fields name
;
; There is no monotonic clock among the doors, so time.py's monotonic and
; perf_counter read the wall clock; time.py says so where it defines them.

(module python/_time)
(import python/modules PyModule)
(import python/core python-module-new python-str-of-x python-tuple-new)

(def %py-time-now
  (fn (_)
    ((fn (_ t) (python-tuple-new (list (first t) (rest t)))) (Sys time-of-day))))

(def %py-time-zone
  (fn (_ secs)
    ((fn (_ z)
       (python-tuple-new
         (list (Assoc get (lit offset) z)
               (python-str-of-x (Assoc get (lit name) z))
               (match ((Assoc get (lit dst) z) 1) (#t 0)))))
     (Sys zone secs))))

(def python-_time-module
  (fn (_)
    (python-module-new "_time"
      (list
        (pair "now" (fn (_) (%py-time-now)))
        (pair "clock" (fn (_) (Sys clock)))
        (pair "usleep" (fn (_ n) (Sys usleep n) ()))
        (pair "zone" (fn (_ secs) (%py-time-zone secs)))
        (pair "mktime" (fn (_ y mo d h mi s) (Sys local->unix y mo d h mi s)))))))

; The row in the table of built-in modules (python/modules).
(PyModule def-static! (lit _time) (fn (_ cls) (python-_time-module)))

(provide python/_time python-_time-module)
