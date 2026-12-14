"""Clocks, civil time and its formatting, as CPython's time module has them.

The clocks and the zone are the platform's, through the module _time
(lib/python/_time.x); the calendar arithmetic and the formatting are here.

Divergences: there is no monotonic clock among the platform's doors, so
monotonic() and perf_counter() read the wall clock and can step when it is
set.  The clocks tick in microseconds, so the _ns readings end in three
zeros.  mktime() lets the C library decide whether daylight time is in
force and does not read tm_isdst.  strftime() formats in the C locale.
strptime(), tzset() and get_clock_info() are not here yet.
"""

import _time

__all__ = ["altzone", "asctime", "ctime", "daylight", "gmtime", "localtime",
           "mktime", "monotonic", "monotonic_ns", "perf_counter",
           "perf_counter_ns", "process_time", "process_time_ns", "sleep",
           "strftime", "struct_time", "time", "time_ns", "timezone", "tzname"]

_FIELDS = ("tm_year", "tm_mon", "tm_mday", "tm_hour", "tm_min", "tm_sec",
           "tm_wday", "tm_yday", "tm_isdst")
_DAYS = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
         "Sunday")
_MONTHS = ("January", "February", "March", "April", "May", "June", "July",
           "August", "September", "October", "November", "December")
_BEFORE = (0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)


class struct_time(tuple):
    """Nine civil fields, read by index or by name."""

    def __new__(cls, fields):
        fields = tuple(fields)
        if len(fields) != 9:
            raise TypeError("time.struct_time() takes an at least 9-sequence (%d-sequence given)" % len(fields)
                            if len(fields) < 9 else
                            "time.struct_time() takes an at most 11-sequence (%d-sequence given)" % len(fields))
        self = tuple.__new__(cls, fields)
        self._zone = None
        return self

    def __repr__(self):
        parts = []
        for i in range(9):
            parts.append("%s=%r" % (_FIELDS[i], self[i]))
        return "time.struct_time(" + ", ".join(parts) + ")"

    # str() of a tuple subclass does not reach its __repr__ here yet
    def __str__(self):
        return self.__repr__()


def _field(i):
    return property(lambda self: self[i])


for _i in range(9):
    setattr(struct_time, _FIELDS[_i], _field(_i))
del _i

# The zone a struct_time was made in rides on it as (name, seconds east).
def _zone_of(t):
    return getattr(t, "_zone", None)


def _tm_zone(self):
    z = _zone_of(self)
    return None if z is None else z[0]


def _tm_gmtoff(self):
    z = _zone_of(self)
    return None if z is None else z[1]


struct_time.tm_zone = property(_tm_zone)
struct_time.tm_gmtoff = property(_tm_gmtoff)


def _leap(year):
    return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)


def _days_before_year(year):
    # days from 1970-01-01 to January 1 of YEAR
    y = year - 1
    return y * 365 + y // 4 - y // 100 + y // 400 - 719162


def _civil(secs, isdst):
    """The nine fields of SECS seconds past the epoch, read as UTC."""
    days = secs // 86400
    rem = secs - days * 86400
    year = 1970 + days // 366
    while _days_before_year(year + 1) <= days:
        year += 1
    yday = days - _days_before_year(year)
    leap = _leap(year)
    month = 12
    while True:
        before = _BEFORE[month - 1]
        if leap and month > 2:
            before += 1
        if before <= yday:
            break
        month -= 1
    return (year, month, yday - before + 1, rem // 3600, rem % 3600 // 60,
            rem % 60, (days + 3) % 7, yday + 1, isdst)


def _whole(secs):
    if isinstance(secs, float):
        if secs != secs or secs in (float("inf"), float("-inf")):
            raise ValueError("Invalid value NaN (not a number)" if secs != secs
                             else "cannot convert float infinity to integer")
        return int(secs // 1)
    if isinstance(secs, int):
        return int(secs)
    raise TypeError("'%s' object cannot be interpreted as an integer"
                    % type(secs).__name__)


def _wall():
    return _time.now()


def time():
    """Seconds since the epoch, as a float."""
    s, u = _wall()
    return s + u / 1000000


def time_ns():
    """Nanoseconds since the epoch, as an int."""
    s, u = _wall()
    return (s * 1000000 + u) * 1000


def monotonic():
    """The wall clock: the platform offers no clock that cannot step."""
    return time()


def monotonic_ns():
    return time_ns()


def perf_counter():
    """The wall clock, the finest this runtime can read."""
    return time()


def perf_counter_ns():
    return time_ns()


def process_time():
    """CPU seconds this process has used."""
    return _time.clock() / 1000000


def process_time_ns():
    return _time.clock() * 1000


def sleep(seconds):
    """Wait for SECONDS, which may be a fraction."""
    if isinstance(seconds, bool) or not isinstance(seconds, (int, float)):
        if not isinstance(seconds, bool):
            raise TypeError("'%s' object cannot be interpreted as an integer or float"
                            % type(seconds).__name__)
    if seconds != seconds:
        raise ValueError("Invalid value NaN (not a number)")
    if seconds < 0:
        raise ValueError("sleep length must be non-negative")
    micros = int(seconds * 1000000)
    while micros > 0:
        step = micros if micros < 1000000 else 1000000
        _time.usleep(step)
        micros -= step


def gmtime(secs=None):
    """The fields of SECS, or of now, in UTC."""
    if secs is None:
        secs = _wall()[0]
    t = struct_time(_civil(_whole(secs), 0))
    t._zone = ("UTC", 0)
    return t


def localtime(secs=None):
    """The fields of SECS, or of now, in the local zone."""
    if secs is None:
        secs = _wall()[0]
    secs = _whole(secs)
    offset, name, dst = _time.zone(secs)
    t = struct_time(_civil(secs + offset, dst))
    t._zone = (name, offset)
    return t


def _nine(t, who):
    if not isinstance(t, tuple):
        raise TypeError("Tuple or struct_time argument required")
    if len(t) != 9:
        raise TypeError("%s(): illegal time tuple argument" % who)
    for v in t:
        if not isinstance(v, int):
            raise TypeError("'%s' object cannot be interpreted as an integer"
                            % type(v).__name__)
    return t


def mktime(t):
    """Seconds since the epoch for fields in the local zone, as a float."""
    t = _nine(t, "mktime")
    return float(_time.mktime(t[0], t[1], t[2], t[3], t[4], t[5]))


def _checked(t, who):
    """T's fields as a list, the way strftime and asctime accept them."""
    f = list(_nine(t, who))
    if f[1] == 0:
        f[1] = 1
    elif f[1] < 0 or f[1] > 12:
        raise ValueError("month out of range")
    if f[2] == 0:
        f[2] = 1
    elif f[2] < 0 or f[2] > 31:
        raise ValueError("day of month out of range")
    if f[3] < 0 or f[3] > 23:
        raise ValueError("hour out of range")
    if f[4] < 0 or f[4] > 59:
        raise ValueError("minute out of range")
    if f[5] < 0 or f[5] > 61:
        raise ValueError("seconds out of range")
    if f[6] < -1:
        raise ValueError("day of week out of range")
    f[6] = f[6] % 7
    if f[7] == 0:
        f[7] = 1
    elif f[7] < 0 or f[7] > 366:
        raise ValueError("day of year out of range")
    if f[8] < -1:
        f[8] = -1
    elif f[8] > 1:
        f[8] = 1
    return f


def _asc(f):
    return "%s %s %2d %02d:%02d:%02d %d" % (
        _DAYS[f[6]][:3], _MONTHS[f[1] - 1][:3], f[2], f[3], f[4], f[5], f[0])


def asctime(t=None):
    """'Sun Jun 20 23:21:05 1993', of T or of the local time now."""
    if t is None:
        t = localtime()
    return _asc(_checked(t, "asctime"))


def ctime(secs=None):
    """asctime of SECS, or of now, in the local zone."""
    return _asc(list(localtime(secs)))


def _year_zones():
    year = _civil(_wall()[0], 0)[0]
    jan = _time.zone(_time.mktime(year, 1, 1, 0, 0, 0))
    jul = _time.zone(_time.mktime(year, 7, 1, 0, 0, 0))
    if jan[0] < jul[0]:
        return jan, jul
    if jul[0] < jan[0]:
        return jul, jan
    return jan, None


_std, _dst = _year_zones()
timezone = -_std[0]
altzone = timezone if _dst is None else -_dst[0]
daylight = 0 if _dst is None else 1
tzname = (_std[1], _std[1] if _dst is None else _dst[1])
del _std, _dst


def _offset(seconds):
    sign = "-" if seconds < 0 else "+"
    seconds = abs(seconds)
    return "%s%02d%02d" % (sign, seconds // 3600, seconds % 3600 // 60)


def _iso(f):
    """The ISO 8601 year and week of the fields F."""
    year = f[0]
    wday = f[6]
    week = (f[7] - 1 - wday + 10) // 7
    if week < 1:
        year -= 1
        last = 366 if _leap(year) else 365
        week = (f[7] - 1 + last - wday + 10) // 7
    elif week == 53:
        last = 366 if _leap(year) else 365
        if f[7] - 1 - wday + 3 >= last:
            year += 1
            week = 1
    return year, week


def _directive(c, f, t):
    if c == "a":
        return _DAYS[f[6]][:3]
    if c == "A":
        return _DAYS[f[6]]
    if c == "b" or c == "h":
        return _MONTHS[f[1] - 1][:3]
    if c == "B":
        return _MONTHS[f[1] - 1]
    if c == "c":
        return _asc(f)
    if c == "C":
        return "%02d" % (f[0] // 100)
    if c == "d":
        return "%02d" % f[2]
    if c == "D" or c == "x":
        return "%02d/%02d/%02d" % (f[1], f[2], f[0] % 100)
    if c == "e":
        return "%2d" % f[2]
    if c == "F":
        return "%d-%02d-%02d" % (f[0], f[1], f[2])
    if c == "g":
        return "%02d" % (_iso(f)[0] % 100)
    if c == "G":
        return "%d" % _iso(f)[0]
    if c == "H":
        return "%02d" % f[3]
    if c == "I":
        return "%02d" % ((f[3] + 11) % 12 + 1)
    if c == "j":
        return "%03d" % f[7]
    if c == "m":
        return "%02d" % f[1]
    if c == "M":
        return "%02d" % f[4]
    if c == "n":
        return "\n"
    if c == "p":
        return "AM" if f[3] < 12 else "PM"
    if c == "r":
        return "%02d:%02d:%02d %s" % ((f[3] + 11) % 12 + 1, f[4], f[5],
                                      "AM" if f[3] < 12 else "PM")
    if c == "R":
        return "%02d:%02d" % (f[3], f[4])
    if c == "S":
        return "%02d" % f[5]
    if c == "t":
        return "\t"
    if c == "T" or c == "X":
        return "%02d:%02d:%02d" % (f[3], f[4], f[5])
    if c == "u":
        return "%d" % (f[6] + 1)
    if c == "U":
        return "%02d" % ((f[7] - 1 + 7 - (f[6] + 1) % 7) // 7)
    if c == "V":
        return "%02d" % _iso(f)[1]
    if c == "w":
        return "%d" % ((f[6] + 1) % 7)
    if c == "W":
        return "%02d" % ((f[7] - 1 + 7 - f[6]) // 7)
    if c == "y":
        return "%02d" % (f[0] % 100)
    if c == "Y":
        return "%d" % f[0]
    if c == "z":
        # CPython reads the offset from the daylight flag alone, so a gmtime()
        # result prints the local zone's offset here, as it does there.
        return _offset(-(altzone if f[8] > 0 else timezone))
    if c == "Z":
        z = _zone_of(t)
        if z is not None:
            return z[0]
        if f[8] < 0:
            return ""
        return tzname[f[8]]
    if c == "%":
        return "%"
    return None


def strftime(format, t=None):
    """FORMAT with its % directives filled from T, or from the local time now."""
    if not isinstance(format, str):
        raise TypeError("strftime() argument 1 must be str, not %s"
                        % type(format).__name__)
    if t is None:
        t = localtime()
    f = _checked(t, "strftime")
    out = []
    i = 0
    n = len(format)
    while i < n:
        j = format.find("%", i)
        if j < 0:
            out.append(format[i:])
            break
        out.append(format[i:j])
        if j + 1 >= n:
            out.append("%")
            break
        c = format[j + 1]
        piece = _directive(c, f, t)
        out.append("%" + c if piece is None else piece)
        i = j + 2
    return "".join(out)
