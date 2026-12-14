"""Clocks, civil time and its formatting, as CPython's time module has them.

The clocks and the zone are the platform's, through the module _time
(lib/python/_time.x); the calendar arithmetic and the formatting are here.

Divergences: there is no monotonic clock among the platform's doors, so
monotonic() and perf_counter() read the wall clock and can step when it is
set.  The clocks tick in microseconds, so the _ns readings end in three
zeros.  mktime() lets the C library decide whether daylight time is in
force and does not read tm_isdst.  strftime() and strptime() work in the C
locale.  strptime() matches one directive at a time and does not go back to
try a shorter match for an earlier one, and gives no warning for a day of
the month parsed without a year.  tzset() and get_clock_info() are not here
yet.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import _time

__all__ = ["altzone", "asctime", "ctime", "daylight", "gmtime", "localtime",
           "mktime", "monotonic", "monotonic_ns", "perf_counter",
           "perf_counter_ns", "process_time", "process_time_ns", "sleep",
           "strftime", "strptime", "struct_time",
           "time", "time_ns", "timezone", "tzname"]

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
    year = 1970 + days // (366 if days >= 0 else 365)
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
        if z is not None and z[0] is not None:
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


# --- strptime ---------------------------------------------------------------

# A numeric directive: the widest run of digits it may take, and the range
# the value has to fall in.  A narrower run is tried when a wider one is out
# of range, so "24" under %H is the hour 2 with a 4 left over.
_NUMBERS = {
    "d": (2, 1, 31), "e": (2, 1, 31), "H": (2, 0, 23), "I": (2, 1, 12),
    "j": (3, 1, 366), "m": (2, 1, 12), "M": (2, 0, 59), "S": (2, 0, 61),
    "U": (2, 0, 53), "W": (2, 0, 53), "V": (2, 0, 53), "w": (1, 0, 6),
    "u": (1, 1, 7), "f": (6, 0, 999999),
}
_EXPANSIONS = {"c": "%a %b %d %H:%M:%S %Y", "x": "%m/%d/%y",
               "X": "%H:%M:%S", "T": "%H:%M:%S"}
_KNOWN = "aAbBcdefGHIjmMpSTuUVwWxXyYzZ%"
_DIGITS = "0123456789"
_BLANKS = " \t\n\r\x0b\x0c"


def _digits(data, i, most):
    """How many of the next MOST characters of DATA at I are digits."""
    n = 0
    while n < most and i + n < len(data) and data[i + n] in _DIGITS:
        n += 1
    return n


def _number(data, i, c):
    """(value, next index, text) for the numeric directive C at I, or None."""
    most, low, high = _NUMBERS[c]
    width = _digits(data, i, most)
    while width > 0:
        value = int(data[i:i + width])
        if low <= value <= high:
            return value, i + width, data[i:i + width]
        width -= 1
    if c in "deI" and data[i:i + 1] == " " and data[i + 1:i + 2] in "123456789" and data[i + 1:i + 2]:
        return int(data[i + 1]), i + 2, data[i:i + 2]
    return None


def _fixed(data, i, width):
    """(value, next index) for exactly WIDTH digits at I, or None."""
    if _digits(data, i, width) != width:
        return None
    return int(data[i:i + width]), i + width


def _name(data, i, names):
    """(index in NAMES, next index) for the longest name at I, any case."""
    best = None
    for k in range(len(names)):
        name = names[k]
        if name and data[i:i + len(name)].lower() == name.lower():
            if best is None or len(name) > len(names[best]):
                best = k
    if best is None:
        return None
    return best, i + len(names[best])


def _utc_offset(data, i):
    """(seconds east, next index) for a %z offset at I, or None."""
    if data[i:i + 1] == "Z":
        return 0, i + 1
    sign = data[i:i + 1]
    if sign not in ("+", "-") or _digits(data, i + 1, 2) != 2:
        return None
    hours = int(data[i + 1:i + 3])
    j = i + 3
    if data[j:j + 1] == ":":
        j += 1
    if _digits(data, j, 2) != 2 or data[j] > "5":
        return None
    total = hours * 3600 + int(data[j:j + 2]) * 60
    j += 2
    k = j + 1 if data[j:j + 1] == ":" else j
    if _digits(data, k, 2) == 2 and data[k] <= "5":
        total += int(data[k:k + 2])
        j = k + 2
        if data[j:j + 1] == "." and _digits(data, j + 1, 6) > 0:
            j += 1 + _digits(data, j + 1, 6)
    return (-total if sign == "-" else total), j


def _expand(format):
    """FORMAT with %c, %x, %X and %T written out, checked for bad directives."""
    out = []
    i = 0
    while i < len(format):
        ch = format[i]
        if ch != "%":
            out.append(ch)
            i += 1
            continue
        if i + 1 >= len(format):
            raise ValueError("stray %% in format '%s'" % format)
        c = format[i + 1]
        if c not in _KNOWN:
            raise ValueError("'%s' is a bad directive in format '%s'" % (c, format))
        out.append(_EXPANSIONS.get(c, "%" + c))
        i += 2
    return "".join(out)


def _ordinal(year, month, day):
    """Days from 1970-01-01 to the date, which has to exist."""
    length = (31, 29 if _leap(year) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)[month - 1]
    if day < 1 or day > length:
        raise ValueError("day %d must be in range 1..%d for month %d in year %d"
                         % (day, length, month, year))
    before = _BEFORE[month - 1] + (1 if month > 2 and _leap(year) else 0)
    return _days_before_year(year) + before + day - 1


def _iso_start(year):
    """Days from 1970-01-01 to the Monday that opens ISO year YEAR."""
    jan4 = _days_before_year(year) + 3
    return jan4 - (jan4 + 3) % 7


def _strptime(data, format):
    """(nine fields, zone name, seconds east, microseconds) parsed from DATA."""
    args = (data, format)
    for k in range(2):
        if not isinstance(args[k], str):
            raise TypeError("strptime() argument %d must be str, not %s"
                            % (k, type(args[k])))
    fmt = _expand(format)
    found = {}
    i = 0
    j = 0
    bad = False
    while j < len(fmt):
        ch = fmt[j]
        if ch in _BLANKS:
            while j < len(fmt) and fmt[j] in _BLANKS:
                j += 1
            start = i
            while i < len(data) and data[i] in _BLANKS:
                i += 1
            if i == start:
                bad = True
                break
            continue
        if ch != "%":
            if data[i:i + 1].lower() != ch.lower():
                bad = True
                break
            i += 1
            j += 1
            continue
        c = fmt[j + 1]
        j += 2
        got = None
        if c == "%":
            if data[i:i + 1] == "%":
                got = (None, i + 1)
        elif c in _NUMBERS:
            got = _number(data, i, c)
        elif c == "Y" or c == "G":
            got = _fixed(data, i, 4)
        elif c == "y":
            got = _fixed(data, i, 2)
        elif c == "a":
            got = _name(data, i, [d[:3] for d in _DAYS])
        elif c == "A":
            got = _name(data, i, _DAYS)
        elif c == "b":
            got = _name(data, i, [m[:3] for m in _MONTHS])
        elif c == "B":
            got = _name(data, i, _MONTHS)
        elif c == "p":
            got = _name(data, i, ("AM", "PM"))
        elif c == "z":
            got = _utc_offset(data, i)
        elif c == "Z":
            zones = ("UTC", "GMT", tzname[0], tzname[1])
            got = _name(data, i, zones)
            if got is not None:
                got = ((got[0], data[i:got[1]]), got[1])
        if got is None:
            bad = True
            break
        if c == "f":
            found[c] = int((got[2] + "000000")[:6])
        elif c != "%":
            found[c] = got[0]
        i = got[1]
    if bad:
        raise ValueError("time data %r does not match format %r" % (data, format))
    if i != len(data):
        raise ValueError("unconverted data remains: %s" % data[i:])

    year = found.get("Y")
    if year is None and "y" in found:
        year = found["y"] + (2000 if found["y"] <= 68 else 1900)
    month = found.get("m", 1)
    if "b" in found:
        month = found["b"] + 1
    if "B" in found:
        month = found["B"] + 1
    day = found.get("d", found.get("e", 1))
    hour = found.get("H", 0)
    if "I" in found:
        hour = found["I"]
        half = found.get("p")
        if half == 0 and hour == 12:
            hour = 0
        elif half == 1 and hour != 12:
            hour += 12
    weekday = None
    if "a" in found:
        weekday = found["a"]
    if "A" in found:
        weekday = found["A"]
    if "w" in found:
        weekday = (found["w"] + 6) % 7
    if "u" in found:
        weekday = found["u"] - 1
    julian = found.get("j")
    iso_year = found.get("G")
    iso_week = found.get("V")
    week = None
    monday_first = True
    if "U" in found:
        week = found["U"]
        monday_first = False
    if "W" in found:
        week = found["W"]
        monday_first = True

    if iso_year is not None:
        if julian is not None:
            raise ValueError("Day of the year directive '%j' is not compatible with "
                             "ISO year directive '%G'. Use '%Y' instead.")
        if iso_week is None or weekday is None:
            raise ValueError("ISO year directive '%G' must be used with the ISO week "
                             "directive '%V' and a weekday directive ('%A', '%a', "
                             "'%w', or '%u').")
    elif iso_week is not None:
        if year is None or weekday is None:
            raise ValueError("ISO week directive '%V' must be used with the ISO year "
                             "directive '%G' and a weekday directive ('%A', '%a', "
                             "'%w', or '%u').")
        raise ValueError("ISO week directive '%V' is incompatible with the year "
                         "directive '%Y'. Use the ISO year '%G' instead.")

    leap_default = False
    if year is None:
        if month == 2 and day == 29:
            year = 1904
            leap_default = True
        else:
            year = 1900

    days = None
    if julian is None and weekday is not None:
        if week is not None:
            first = (_days_before_year(year) + 3) % 7
            wd = weekday
            if not monday_first:
                first = (first + 1) % 7
                wd = (wd + 1) % 7
            if week == 0:
                julian = 1 + wd - first
            else:
                julian = 1 + (7 - first) % 7 + 7 * (week - 1) + wd
        elif iso_year is not None:
            if iso_week < 1 or iso_week > (_iso_start(iso_year + 1) - _iso_start(iso_year)) // 7:
                raise ValueError("Invalid week: %d" % iso_week)
            days = _iso_start(iso_year) + 7 * (iso_week - 1) + weekday
    if days is None:
        if julian is None:
            days = _ordinal(year, month, day)
        else:
            days = _days_before_year(year) + julian - 1
            if julian <= 0:
                julian += 366 if _leap(year - 1) else 365
    civil = _civil(days * 86400, -1)
    year, month, day = civil[0], civil[1], civil[2]
    if weekday is None:
        weekday = civil[6]
    isdst = -1
    zone = None
    if "Z" in found:
        which, zone = found["Z"]
        if which < 2 or not (tzname[0] == tzname[1] and daylight):
            isdst = 1 if which == 3 and tzname[0].lower() != tzname[1].lower() else 0
    if leap_default:
        year = 1900
    return ((year, month, day, hour, found.get("M", 0), found.get("S", 0),
             weekday, civil[7] if julian is None else julian, isdst), zone, found.get("z"), found.get("f", 0))


def strptime(data_string, format="%a %b %d %H:%M:%S %Y"):
    """The struct_time that DATA_STRING spells when read by FORMAT."""
    fields, zone, offset, _ = _strptime(data_string, format)
    t = struct_time(fields)
    t._zone = (zone, offset)
    return t
