"""Dates, times of day, instants and the spans between them, as CPython's
datetime module has them.

The calendar is the proleptic Gregorian one, in integer arithmetic here; the
clock, the local zone and the directive formatting are the time module's
(stdlib/time.py).

Divergences: fold is kept and printed but never consulted, since the C
library alone decides which side of a repeated local hour a naive time
falls on.  The objects are ordinary instances, so nothing stops a program
assigning to their private fields, and they have no pickle support.
timezone(timedelta(0)) equals timezone.utc and prints as it, but is not the
same object.
fromisoformat() reads the calendar, week and ordinal date forms and the
clock forms with colons or without, which is most of ISO 8601 but not all
of what CPython takes.  strftime() and strptime() work in the C locale.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import time as _time

__all__ = ("date", "datetime", "time", "timedelta", "timezone", "tzinfo",
           "MINYEAR", "MAXYEAR", "UTC")

MINYEAR = 1
MAXYEAR = 9999

_MAXORDINAL = 3652059
_DAY_US = 86400000000
_BEFORE = (0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)
_LENGTHS = (31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)


def _leap(year):
    return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)


def _before_year(year):
    """Days before January 1 of YEAR, counting 0001-01-01 as day 1."""
    y = year - 1
    return y * 365 + y // 4 - y // 100 + y // 400


def _month_length(year, month):
    if month == 2 and _leap(year):
        return 29
    return _LENGTHS[month - 1]


def _before_month(year, month):
    return _BEFORE[month - 1] + (1 if month > 2 and _leap(year) else 0)


def _to_ordinal(year, month, day):
    return _before_year(year) + _before_month(year, month) + day


def _from_ordinal(n):
    """(year, month, day) of ordinal N."""
    year = (n - 1) // 366 + 1
    while _before_year(year + 1) < n:
        year += 1
    rest = n - _before_year(year)
    month = 12
    while _before_month(year, month) >= rest:
        month -= 1
    return year, month, rest - _before_month(year, month)


def _iso_start(year):
    """The ordinal of the Monday that opens ISO year YEAR."""
    jan4 = _before_year(year) + 4
    return jan4 - (jan4 + 6) % 7


def _int(value):
    if isinstance(value, int):
        return int(value)
    raise TypeError("'%s' object cannot be interpreted as an integer"
                    % type(value).__name__)


def _check_date(year, month, day):
    year, month, day = _int(year), _int(month), _int(day)
    if year < MINYEAR or year > MAXYEAR:
        raise ValueError("year must be in %d..%d, not %d" % (MINYEAR, MAXYEAR, year))
    if month < 1 or month > 12:
        raise ValueError("month must be in 1..12, not %d" % month)
    length = _month_length(year, month)
    if day < 1 or day > length:
        raise ValueError("day %d must be in range 1..%d for month %d in year %d"
                         % (day, length, month, year))
    return year, month, day


def _check_tz(tz):
    if tz is not None and not isinstance(tz, tzinfo):
        raise TypeError("tzinfo argument must be None or of a tzinfo subclass, "
                        "not type '%s'" % type(tz).__name__)
    return tz


def _check_time(hour, minute, second, microsecond, fold):
    hour, minute, second, microsecond = _int(hour), _int(minute), _int(second), _int(microsecond)
    if hour < 0 or hour > 23:
        raise ValueError("hour must be in 0..23, not %d" % hour)
    if minute < 0 or minute > 59:
        raise ValueError("minute must be in 0..59, not %d" % minute)
    if second < 0 or second > 59:
        raise ValueError("second must be in 0..59, not %d" % second)
    if microsecond < 0 or microsecond > 999999:
        raise ValueError("microsecond must be in 0..999999, not %d" % microsecond)
    if fold not in (0, 1):
        raise ValueError("fold must be either 0 or 1, not %d" % fold)
    return hour, minute, second, microsecond


def _half_even(n, d):
    """N / D to the nearest int, a tie going to the even one; D is positive."""
    q, r = divmod(n, d)
    twice = 2 * r
    if twice > d or (twice == d and q % 2 == 1):
        q += 1
    return q


def _offset_text(off, colon):
    """An offset as +HH:MM, with seconds and microseconds when it has them."""
    if off is None:
        return ""
    sign = "+"
    if off._days < 0:
        sign = "-"
        off = -off
    total = off._seconds
    out = "%s%02d%s%02d" % (sign, total // 3600, colon, total % 3600 // 60)
    if total % 60 or off._microseconds:
        out += "%s%02d" % (colon, total % 60)
        if off._microseconds:
            out += ".%06d" % off._microseconds
    return out


def _clock_text(hour, minute, second, microsecond, timespec):
    if timespec == "auto":
        timespec = "microseconds" if microsecond else "seconds"
    if timespec == "hours":
        return "%02d" % hour
    if timespec == "minutes":
        return "%02d:%02d" % (hour, minute)
    if timespec == "seconds":
        return "%02d:%02d:%02d" % (hour, minute, second)
    if timespec == "milliseconds":
        return "%02d:%02d:%02d.%03d" % (hour, minute, second, microsecond // 1000)
    if timespec == "microseconds":
        return "%02d:%02d:%02d.%06d" % (hour, minute, second, microsecond)
    raise ValueError("Unknown timespec value")


def _strftime(obj, format, fields):
    """FORMAT filled from FIELDS; %f, %z, %:z and %Z are OBJ's to answer."""
    if not isinstance(format, str):
        raise TypeError("strftime() argument 1 must be str, not %s"
                        % type(format).__name__)
    out = []
    i = 0
    n = len(format)
    while i < n:
        ch = format[i]
        if ch != "%" or i + 1 >= n:
            out.append(ch)
            i += 1
            continue
        c = format[i + 1]
        i += 2
        if c == "f":
            out.append("%06d" % getattr(obj, "microsecond", 0))
        elif c == "z" or (c == ":" and format[i:i + 1] == "z"):
            if c == ":":
                i += 1
            off = obj.utcoffset() if hasattr(obj, "utcoffset") else None
            out.append(_offset_text(off, ":" if c == ":" else ""))
        elif c == "Y":
            out.append("%04d" % fields[0])
        elif c == "Z":
            name = obj.tzname() if hasattr(obj, "tzname") else None
            if name is not None:
                out.append(name.replace("%", "%%"))
        else:
            out.append("%" + c)
    return _time.strftime("".join(out), fields)


def _ctime(fields):
    """asctime's layout, with the year at four digits."""
    return _time.strftime("%a %b %e %H:%M:%S ", fields) + "%04d" % fields[0]


def _weekday_fields(year, month, day):
    ordinal = _to_ordinal(year, month, day)
    return (ordinal + 6) % 7, ordinal - _before_year(year)


# --- timedelta ---------------------------------------------------------------

class timedelta:
    """A span of time: days, seconds and microseconds, kept normalized."""

    def __init__(self, days=0, seconds=0, microseconds=0, milliseconds=0,
                 minutes=0, hours=0, weeks=0):
        whole = 0
        part = 0.0
        for value, unit in ((days, _DAY_US), (seconds, 1000000), (microseconds, 1),
                            (milliseconds, 1000), (minutes, 60000000),
                            (hours, 3600000000), (weeks, 7 * _DAY_US)):
            if isinstance(value, int):
                whole += int(value) * unit
            elif isinstance(value, float):
                near = int(value)
                whole += near * unit
                part += (value - near) * unit
            else:
                raise TypeError("unsupported type for timedelta %s component: %s"
                                % ("days" if unit == _DAY_US else "seconds",
                                   type(value).__name__))
        if part:
            # the tie goes to the even total, not to the even fraction
            low = int(part // 1)
            rest = part - low
            whole += low
            if rest > 0.5 or (rest == 0.5 and whole % 2 == 1):
                whole += 1
        self._set(whole)

    def _set(self, us):
        days, rest = divmod(us, _DAY_US)
        if days < -999999999 or days > 999999999:
            raise OverflowError("days=%d; must have magnitude <= 999999999" % days)
        self._days = days
        self._seconds = rest // 1000000
        self._microseconds = rest % 1000000

    def _us(self):
        return (self._days * 86400 + self._seconds) * 1000000 + self._microseconds

    @property
    def days(self):
        return self._days

    @property
    def seconds(self):
        return self._seconds

    @property
    def microseconds(self):
        return self._microseconds

    def total_seconds(self):
        return self._us() / 1000000

    def __repr__(self):
        parts = []
        if self._days:
            parts.append("days=%d" % self._days)
        if self._seconds:
            parts.append("seconds=%d" % self._seconds)
        if self._microseconds:
            parts.append("microseconds=%d" % self._microseconds)
        return "datetime.timedelta(%s)" % (", ".join(parts) if parts else "0")

    def __str__(self):
        text = "%d:%02d:%02d" % (self._seconds // 3600, self._seconds % 3600 // 60,
                                 self._seconds % 60)
        if self._days:
            text = "%d day%s, %s" % (self._days, "" if abs(self._days) == 1 else "s", text)
        if self._microseconds:
            text += ".%06d" % self._microseconds
        return text

    def __add__(self, other):
        if isinstance(other, timedelta):
            return _span(self._us() + other._us())
        return NotImplemented

    def __radd__(self, other):
        return self.__add__(other)

    def __sub__(self, other):
        if isinstance(other, timedelta):
            return _span(self._us() - other._us())
        return NotImplemented

    def __rsub__(self, other):
        if isinstance(other, timedelta):
            return _span(other._us() - self._us())
        return NotImplemented

    def __neg__(self):
        return _span(-self._us())

    def __pos__(self):
        return self

    def __abs__(self):
        return _span(abs(self._us()))

    def __mul__(self, other):
        if isinstance(other, int):
            return _span(self._us() * int(other))
        if isinstance(other, float):
            return _span(round(self._us() * other))
        return NotImplemented

    def __rmul__(self, other):
        return self.__mul__(other)

    def __truediv__(self, other):
        if isinstance(other, timedelta):
            return self._us() / other._us()
        if isinstance(other, int):
            other = int(other)
            if other == 0:
                raise ZeroDivisionError("division by zero")
            if other < 0:
                return _span(_half_even(-self._us(), -other))
            return _span(_half_even(self._us(), other))
        if isinstance(other, float):
            return _span(round(self._us() / other))
        return NotImplemented

    def __floordiv__(self, other):
        if isinstance(other, timedelta):
            return self._us() // other._us()
        if isinstance(other, int):
            return _span(self._us() // int(other))
        return NotImplemented

    def __mod__(self, other):
        if isinstance(other, timedelta):
            return _span(self._us() % other._us())
        return NotImplemented

    def __divmod__(self, other):
        if isinstance(other, timedelta):
            q, r = divmod(self._us(), other._us())
            return q, _span(r)
        return NotImplemented

    def __eq__(self, other):
        if isinstance(other, timedelta):
            return self._us() == other._us()
        return NotImplemented

    def __ne__(self, other):
        if isinstance(other, timedelta):
            return self._us() != other._us()
        return NotImplemented

    def __lt__(self, other):
        if isinstance(other, timedelta):
            return self._us() < other._us()
        return NotImplemented

    def __le__(self, other):
        if isinstance(other, timedelta):
            return self._us() <= other._us()
        return NotImplemented

    def __gt__(self, other):
        if isinstance(other, timedelta):
            return self._us() > other._us()
        return NotImplemented

    def __ge__(self, other):
        if isinstance(other, timedelta):
            return self._us() >= other._us()
        return NotImplemented

    def __hash__(self):
        return hash((self._days, self._seconds, self._microseconds))

    def __bool__(self):
        return self._us() != 0


def _span(us):
    """The timedelta of US microseconds."""
    return timedelta(microseconds=us)


timedelta.min = timedelta(-999999999)
timedelta.max = timedelta(days=999999999, hours=23, minutes=59, seconds=59,
                          microseconds=999999)
timedelta.resolution = timedelta(microseconds=1)


# --- tzinfo and timezone ------------------------------------------------------

class tzinfo:
    """What a time zone answers; a subclass supplies the answers."""

    def tzname(self, dt):
        raise NotImplementedError("a tzinfo subclass must implement tzname()")

    def utcoffset(self, dt):
        raise NotImplementedError("a tzinfo subclass must implement utcoffset()")

    def dst(self, dt):
        raise NotImplementedError("a tzinfo subclass must implement dst()")

    def fromutc(self, dt):
        if not isinstance(dt, datetime):
            raise TypeError("fromutc() requires a datetime argument")
        if dt.tzinfo is not self:
            raise ValueError("dt.tzinfo is not self")
        offset = dt.utcoffset()
        if offset is None:
            raise ValueError("fromutc() requires a non-None utcoffset() result")
        saving = dt.dst()
        if saving is None:
            raise ValueError("fromutc() requires a non-None dst() result")
        standard = offset - saving
        if standard:
            dt = dt + standard
            saving = dt.dst()
            if saving is None:
                raise ValueError("fromutc(): dt.dst gave inconsistent results; "
                                 "cannot convert")
        return dt + saving


class timezone(tzinfo):
    """A zone that is one fixed offset from UTC, with an optional name."""

    def __init__(self, offset, name=None):
        if not isinstance(offset, timedelta):
            raise TypeError("timezone() argument 1 must be datetime.timedelta, not %s"
                            % type(offset).__name__)
        if name is not None and not isinstance(name, str):
            raise TypeError("timezone() argument 2 must be str, not %s"
                            % type(name).__name__)
        if not -_DAY_US < offset._us() < _DAY_US:
            raise ValueError("offset must be a timedelta strictly between "
                             "-timedelta(hours=24) and timedelta(hours=24), not %r"
                             % (offset,))
        self._offset = offset
        self._name = name

    def utcoffset(self, dt):
        return self._offset

    def dst(self, dt):
        return None

    def tzname(self, dt):
        if self._name is not None:
            return self._name
        if not self._offset:
            return "UTC"
        return "UTC" + _offset_text(self._offset, ":")

    def fromutc(self, dt):
        if not isinstance(dt, datetime):
            raise TypeError("fromutc() requires a datetime argument")
        if dt.tzinfo is not self:
            raise ValueError("fromutc: dt.tzinfo is not self")
        return dt + self._offset

    def __eq__(self, other):
        if isinstance(other, timezone):
            return self._offset == other._offset
        return NotImplemented

    def __ne__(self, other):
        if isinstance(other, timezone):
            return self._offset != other._offset
        return NotImplemented

    def __hash__(self):
        return hash(self._offset)

    def __repr__(self):
        if self._name is None and not self._offset:
            return "datetime.timezone.utc"
        if self._name is None:
            return "datetime.timezone(%r)" % (self._offset,)
        return "datetime.timezone(%r, %r)" % (self._offset, self._name)

    def __str__(self):
        return self.tzname(None)


UTC = timezone(timedelta(0))
timezone.utc = UTC
timezone.min = timezone(timedelta(hours=-23, minutes=-59))
timezone.max = timezone(timedelta(hours=23, minutes=59))


# --- ISO 8601 text ------------------------------------------------------------

def _all_digits(text):
    if not text:
        return False
    for ch in text:
        if ch not in "0123456789":
            return False
    return True


def _iso_date(text):
    """(year, month, day) for an ISO date, or None when TEXT is not one."""
    if len(text) < 7 or not _all_digits(text[:4]):
        return None
    year = int(text[:4])
    rest = text[4:]
    dashed = rest[:1] == "-"
    if dashed:
        rest = rest[1:]
    if rest[:1] == "W":
        if not _all_digits(rest[1:3]) or len(rest[1:3]) != 2:
            return None
        week = int(rest[1:3])
        rest = rest[3:]
        weekday = 1
        if rest:
            if dashed:
                if rest[:1] != "-":
                    return None
                rest = rest[1:]
            if len(rest) != 1 or not _all_digits(rest):
                return None
            weekday = int(rest)
        try:
            return _from_iso_week(year, week, weekday)
        except ValueError:
            return None
    if dashed:
        if len(rest) != 5 or rest[2] != "-":
            return None
        rest = rest[:2] + rest[3:]
    if len(rest) != 4 or not _all_digits(rest):
        return None
    return year, int(rest[:2]), int(rest[2:])


def _from_iso_week(year, week, weekday):
    if week < 1 or week > (_iso_start(year + 1) - _iso_start(year)) // 7:
        raise ValueError("Invalid week: %d" % week)
    if weekday < 1 or weekday > 7:
        raise ValueError("Invalid weekday: %d (range is [1, 7])" % weekday)
    return _from_ordinal(_iso_start(year) + 7 * (week - 1) + weekday - 1)


def _iso_clock(text):
    """[hour, minute, second, microsecond] for an ISO clock, or None."""
    fields = [0, 0, 0, 0]
    if len(text) < 2 or not _all_digits(text[:2]):
        return None
    fields[0] = int(text[:2])
    rest = text[2:]
    colons = rest[:1] == ":"
    k = 1
    while rest and k < 3:
        if rest[0] in ".,":
            break
        if colons:
            if rest[0] != ":":
                return None
            rest = rest[1:]
        if len(rest) < 2 or not _all_digits(rest[:2]):
            return None
        fields[k] = int(rest[:2])
        rest = rest[2:]
        k += 1
    if rest:
        if rest[0] not in ".," or k != 3 or not _all_digits(rest[1:]):
            return None
        fields[3] = int((rest[1:] + "000000")[:6])
    return fields


def _iso_time(text):
    """(hour, minute, second, microsecond, tzinfo) for an ISO time, or None."""
    zone = None
    cut = -1
    for i in range(len(text)):
        if text[i] in "+-Zz":
            cut = i
            break
    if cut >= 0:
        tail = text[cut:]
        text = text[:cut]
        if tail in ("Z", "z"):
            zone = UTC
        else:
            fields = _iso_clock(tail[1:])
            if fields is None:
                return None
            span = timedelta(hours=fields[0], minutes=fields[1], seconds=fields[2],
                             microseconds=fields[3])
            if tail[0] == "-":
                span = -span
            zone = UTC if not span else timezone(span)
    fields = _iso_clock(text)
    if fields is None:
        return None
    return fields[0], fields[1], fields[2], fields[3], zone


# --- date -----------------------------------------------------------------------

class _IsoCalendarDate(tuple):
    """What isocalendar() answers: the ISO year, week and weekday."""

    def __new__(cls, year, week, weekday):
        return tuple.__new__(cls, (year, week, weekday))

    @property
    def year(self):
        return self[0]

    @property
    def week(self):
        return self[1]

    @property
    def weekday(self):
        return self[2]

    def __repr__(self):
        return "datetime.IsoCalendarDate(year=%d, week=%d, weekday=%d)" % (
            self[0], self[1], self[2])

    def __str__(self):
        return self.__repr__()


class date:
    """A day of the calendar."""

    def __init__(self, year, month, day):
        self._year, self._month, self._day = _check_date(year, month, day)

    @classmethod
    def today(cls):
        t = _time.localtime()
        return cls(t[0], t[1], t[2])

    @classmethod
    def fromtimestamp(cls, timestamp):
        t = _time.localtime(timestamp)
        return cls(t[0], t[1], t[2])

    @classmethod
    def fromordinal(cls, n):
        n = _int(n)
        if n < 1:
            raise ValueError("ordinal must be >= 1")
        if n > _MAXORDINAL:
            raise ValueError("year must be in %d..%d, not %d"
                             % (MINYEAR, MAXYEAR, _from_ordinal(n)[0]))
        year, month, day = _from_ordinal(n)
        return cls(year, month, day)

    @classmethod
    def fromisoformat(cls, date_string):
        if not isinstance(date_string, str):
            raise TypeError("fromisoformat: argument must be str")
        parts = _iso_date(date_string)
        if parts is None:
            raise ValueError("Invalid isoformat string: %r" % date_string)
        return cls(parts[0], parts[1], parts[2])

    @classmethod
    def fromisocalendar(cls, year, week, day):
        if year < MINYEAR or year > MAXYEAR:
            raise ValueError("year must be in %d..%d, not %d" % (MINYEAR, MAXYEAR, year))
        parts = _from_iso_week(year, week, day)
        return cls(parts[0], parts[1], parts[2])

    @classmethod
    def strptime(cls, date_string, format):
        fields = _time._strptime(date_string, format)[0]
        return cls(fields[0], fields[1], fields[2])

    @property
    def year(self):
        return self._year

    @property
    def month(self):
        return self._month

    @property
    def day(self):
        return self._day

    def replace(self, year=None, month=None, day=None):
        return type(self)(self._year if year is None else year,
                          self._month if month is None else month,
                          self._day if day is None else day)

    def toordinal(self):
        return _to_ordinal(self._year, self._month, self._day)

    def weekday(self):
        return (self.toordinal() + 6) % 7

    def isoweekday(self):
        return self.weekday() + 1

    def isocalendar(self):
        ordinal = self.toordinal()
        year = self._year
        if ordinal >= _iso_start(year + 1):
            year += 1
        elif ordinal < _iso_start(year):
            year -= 1
        return _IsoCalendarDate(year, (ordinal - _iso_start(year)) // 7 + 1,
                               self.isoweekday())

    def timetuple(self):
        weekday, yearday = _weekday_fields(self._year, self._month, self._day)
        return _time.struct_time((self._year, self._month, self._day, 0, 0, 0,
                                  weekday, yearday, -1))

    def isoformat(self):
        return "%04d-%02d-%02d" % (self._year, self._month, self._day)

    def ctime(self):
        return _ctime(self.timetuple())

    def strftime(self, format):
        return _strftime(self, format, self.timetuple())

    def __format__(self, spec):
        if not isinstance(spec, str):
            raise TypeError("must be str, not %s" % type(spec).__name__)
        if spec:
            return self.strftime(spec)
        return str(self)

    def __str__(self):
        return self.isoformat()

    def __repr__(self):
        return "datetime.%s(%d, %d, %d)" % (type(self).__name__, self._year,
                                            self._month, self._day)

    def _plain(self, other):
        return isinstance(other, date) and not isinstance(other, datetime)

    def __eq__(self, other):
        if self._plain(other):
            return self.toordinal() == other.toordinal()
        return NotImplemented

    def __ne__(self, other):
        if self._plain(other):
            return self.toordinal() != other.toordinal()
        return NotImplemented

    def __lt__(self, other):
        if self._plain(other):
            return self.toordinal() < other.toordinal()
        return NotImplemented

    def __le__(self, other):
        if self._plain(other):
            return self.toordinal() <= other.toordinal()
        return NotImplemented

    def __gt__(self, other):
        if self._plain(other):
            return self.toordinal() > other.toordinal()
        return NotImplemented

    def __ge__(self, other):
        if self._plain(other):
            return self.toordinal() >= other.toordinal()
        return NotImplemented

    def __hash__(self):
        return hash((self._year, self._month, self._day))

    def __add__(self, other):
        if isinstance(other, timedelta):
            n = self.toordinal() + other._days
            if n < 1 or n > _MAXORDINAL:
                raise OverflowError("date value out of range")
            year, month, day = _from_ordinal(n)
            return type(self)(year, month, day)
        return NotImplemented

    def __radd__(self, other):
        return self.__add__(other)

    def __sub__(self, other):
        if isinstance(other, timedelta):
            return self.__add__(timedelta(-other._days))
        if self._plain(other):
            return timedelta(self.toordinal() - other.toordinal())
        return NotImplemented


date.min = date(1, 1, 1)
date.max = date(9999, 12, 31)
date.resolution = timedelta(days=1)


# --- time -----------------------------------------------------------------------

class time:
    """A time of day, with an optional zone."""

    def __init__(self, hour=0, minute=0, second=0, microsecond=0, tzinfo=None,
                 *, fold=0):
        self._hour, self._minute, self._second, self._microsecond = _check_time(
            hour, minute, second, microsecond, fold)
        self._tzinfo = _check_tz(tzinfo)
        self._fold = fold

    @classmethod
    def fromisoformat(cls, time_string):
        if not isinstance(time_string, str):
            raise TypeError("fromisoformat: argument must be str")
        text = time_string[1:] if time_string[:1] == "T" else time_string
        parts = _iso_time(text)
        if parts is None:
            raise ValueError("Invalid isoformat string: %r" % time_string)
        hour = parts[0]
        if hour == 24:
            if parts[1] or parts[2] or parts[3]:
                raise ValueError("minute, second, and microsecond must be 0 when hour is 24")
            hour = 0
        return cls(hour, parts[1], parts[2], parts[3], parts[4])

    @classmethod
    def strptime(cls, date_string, format):
        fields, zone, offset, fraction = _time._strptime(date_string, format)
        return cls(fields[3], fields[4], fields[5], fraction, _parsed_zone(zone, offset))

    @property
    def hour(self):
        return self._hour

    @property
    def minute(self):
        return self._minute

    @property
    def second(self):
        return self._second

    @property
    def microsecond(self):
        return self._microsecond

    @property
    def tzinfo(self):
        return self._tzinfo

    @property
    def fold(self):
        return self._fold

    def utcoffset(self):
        return None if self._tzinfo is None else self._tzinfo.utcoffset(None)

    def dst(self):
        return None if self._tzinfo is None else self._tzinfo.dst(None)

    def tzname(self):
        return None if self._tzinfo is None else self._tzinfo.tzname(None)

    def replace(self, hour=None, minute=None, second=None, microsecond=None,
                tzinfo=True, *, fold=None):
        return type(self)(self._hour if hour is None else hour,
                          self._minute if minute is None else minute,
                          self._second if second is None else second,
                          self._microsecond if microsecond is None else microsecond,
                          self._tzinfo if tzinfo is True else tzinfo,
                          fold=self._fold if fold is None else fold)

    def isoformat(self, timespec="auto"):
        return (_clock_text(self._hour, self._minute, self._second,
                            self._microsecond, timespec)
                + _offset_text(self.utcoffset(), ":"))

    def strftime(self, format):
        return _strftime(self, format, (1900, 1, 1, self._hour, self._minute,
                                        self._second, 0, 1, -1))

    def __format__(self, spec):
        if not isinstance(spec, str):
            raise TypeError("must be str, not %s" % type(spec).__name__)
        if spec:
            return self.strftime(spec)
        return str(self)

    def __str__(self):
        return self.isoformat()

    def __repr__(self):
        if self._microsecond:
            text = "%d, %d, %d, %d" % (self._hour, self._minute, self._second,
                                       self._microsecond)
        elif self._second:
            text = "%d, %d, %d" % (self._hour, self._minute, self._second)
        else:
            text = "%d, %d" % (self._hour, self._minute)
        if self._tzinfo is not None:
            text += ", tzinfo=%r" % (self._tzinfo,)
        if self._fold:
            text += ", fold=1"
        return "datetime.%s(%s)" % (type(self).__name__, text)

    def _us(self):
        return ((self._hour * 60 + self._minute) * 60 + self._second) * 1000000 + self._microsecond

    def _compare(self, other, ordering):
        """Negative, zero or positive; None when one has a zone and one has not."""
        mine = self.utcoffset()
        theirs = other.utcoffset()
        if (mine is None) != (theirs is None):
            if ordering:
                raise TypeError("can't compare offset-naive and offset-aware times")
            return None
        a = self._us()
        b = other._us()
        if mine is not None:
            a -= mine._us()
            b -= theirs._us()
        return (a > b) - (a < b)

    def __eq__(self, other):
        if isinstance(other, time):
            return self._compare(other, False) == 0
        return NotImplemented

    def __ne__(self, other):
        if isinstance(other, time):
            return self._compare(other, False) != 0
        return NotImplemented

    def __lt__(self, other):
        if isinstance(other, time):
            return self._compare(other, True) < 0
        return NotImplemented

    def __le__(self, other):
        if isinstance(other, time):
            return self._compare(other, True) <= 0
        return NotImplemented

    def __gt__(self, other):
        if isinstance(other, time):
            return self._compare(other, True) > 0
        return NotImplemented

    def __ge__(self, other):
        if isinstance(other, time):
            return self._compare(other, True) >= 0
        return NotImplemented

    def __hash__(self):
        offset = self.utcoffset()
        if offset is None:
            return hash((self._hour, self._minute, self._second, self._microsecond))
        return hash(self._us() - offset._us())


time.min = time(0, 0, 0)
time.max = time(23, 59, 59, 999999)
time.resolution = timedelta(microseconds=1)


def _parsed_zone(zone, offset):
    """The tzinfo strptime's %z and %Z found, or None for a naive result."""
    if offset is None:
        return None
    span = timedelta(seconds=offset)
    if zone is not None:
        return timezone(span, zone)
    return timezone(span)


# --- datetime -----------------------------------------------------------------

class datetime(date):
    """A day and a time of day together, with an optional zone."""

    def __init__(self, year, month, day, hour=0, minute=0, second=0,
                 microsecond=0, tzinfo=None, *, fold=0):
        self._year, self._month, self._day = _check_date(year, month, day)
        self._hour, self._minute, self._second, self._microsecond = _check_time(
            hour, minute, second, microsecond, fold)
        self._tzinfo = _check_tz(tzinfo)
        self._fold = fold

    @classmethod
    def _from_us(cls, us, tz):
        """The datetime US microseconds after the start of ordinal 0."""
        days, rest = divmod(us, _DAY_US)
        if days < 1 or days > _MAXORDINAL:
            raise OverflowError("date value out of range")
        year, month, day = _from_ordinal(days)
        seconds = rest // 1000000
        return cls(year, month, day, seconds // 3600, seconds % 3600 // 60,
                   seconds % 60, rest % 1000000, tz)

    def _us(self):
        """Microseconds from the start of ordinal 0 to this wall time."""
        return (self.toordinal() * _DAY_US
                + ((self._hour * 60 + self._minute) * 60 + self._second) * 1000000
                + self._microsecond)

    @classmethod
    def _split(cls, timestamp):
        """(whole seconds, microseconds) of a timestamp, rounded half to even."""
        if isinstance(timestamp, int):
            return int(timestamp), 0
        if not isinstance(timestamp, float):
            raise TypeError("argument must be int or float, not %s"
                            % type(timestamp).__name__)
        whole = int(timestamp // 1)
        us = round((timestamp - whole) * 1000000)
        if us >= 1000000:
            whole += 1
            us -= 1000000
        return whole, us

    @classmethod
    def fromtimestamp(cls, timestamp, tz=None):
        _check_tz(tz)
        whole, us = cls._split(timestamp)
        if tz is None:
            t = _time.localtime(whole)
            return cls(t[0], t[1], t[2], t[3], t[4], min(t[5], 59), us)
        t = _time.gmtime(whole)
        return tz.fromutc(cls(t[0], t[1], t[2], t[3], t[4], min(t[5], 59), us, tz))

    @classmethod
    def utcfromtimestamp(cls, timestamp):
        whole, us = cls._split(timestamp)
        t = _time.gmtime(whole)
        return cls(t[0], t[1], t[2], t[3], t[4], min(t[5], 59), us)

    @classmethod
    def now(cls, tz=None):
        return cls.fromtimestamp(_time.time(), tz)

    @classmethod
    def today(cls):
        return cls.fromtimestamp(_time.time())

    @classmethod
    def utcnow(cls):
        return cls.utcfromtimestamp(_time.time())

    @classmethod
    def combine(cls, date, time, tzinfo=True):
        if not hasattr(date, "toordinal") or not hasattr(date, "year"):
            raise TypeError("combine() argument 1 must be datetime.date, not %s"
                            % type(date).__name__)
        if not hasattr(time, "isoformat") or hasattr(time, "toordinal"):
            raise TypeError("combine() argument 2 must be datetime.time, not %s"
                            % type(time).__name__)
        return cls(date.year, date.month, date.day, time.hour, time.minute,
                   time.second, time.microsecond,
                   time.tzinfo if tzinfo is True else tzinfo, fold=time.fold)

    @classmethod
    def fromordinal(cls, n):
        n = _int(n)
        if n < 1:
            raise ValueError("ordinal must be >= 1")
        year, month, day = _from_ordinal(n)
        return cls(year, month, day)

    @classmethod
    def fromisoformat(cls, date_string):
        if not isinstance(date_string, str):
            raise TypeError("fromisoformat: argument must be str")
        text = date_string
        cut = len(text)
        if len(text) > 7:
            # the date part is 7, 8 or 10 characters; one separator follows it
            for width in (10, 8, 7):
                if len(text) == width or (len(text) > width and _iso_date(text[:width]) is not None
                                          and not text[width].isdigit()):
                    cut = width
                    break
        day = _iso_date(text[:cut])
        if day is None:
            raise ValueError("Invalid isoformat string: %r" % date_string)
        if cut >= len(text):
            return cls(day[0], day[1], day[2])
        clock = _iso_time(text[cut + 1:])
        if clock is None:
            raise ValueError("Invalid isoformat string: %r" % date_string)
        if clock[0] == 24:
            if clock[1] or clock[2] or clock[3]:
                raise ValueError("minute, second, and microsecond must be 0 when hour is 24")
            # 24:00 is the midnight that ends the day
            return cls(day[0], day[1], day[2], 0, 0, 0, 0, clock[4]) + timedelta(1)
        return cls(day[0], day[1], day[2], clock[0], clock[1], clock[2], clock[3],
                   clock[4])

    @classmethod
    def fromisocalendar(cls, year, week, day):
        if year < MINYEAR or year > MAXYEAR:
            raise ValueError("year must be in %d..%d, not %d" % (MINYEAR, MAXYEAR, year))
        parts = _from_iso_week(year, week, day)
        return cls(parts[0], parts[1], parts[2])

    @classmethod
    def strptime(cls, date_string, format):
        fields, zone, offset, fraction = _time._strptime(date_string, format)
        return cls(fields[0], fields[1], fields[2], fields[3], fields[4],
                   fields[5], fraction, _parsed_zone(zone, offset))

    @property
    def hour(self):
        return self._hour

    @property
    def minute(self):
        return self._minute

    @property
    def second(self):
        return self._second

    @property
    def microsecond(self):
        return self._microsecond

    @property
    def tzinfo(self):
        return self._tzinfo

    @property
    def fold(self):
        return self._fold

    def utcoffset(self):
        return None if self._tzinfo is None else self._tzinfo.utcoffset(self)

    def dst(self):
        return None if self._tzinfo is None else self._tzinfo.dst(self)

    def tzname(self):
        return None if self._tzinfo is None else self._tzinfo.tzname(self)

    def date(self):
        return date(self._year, self._month, self._day)

    def time(self):
        return time(self._hour, self._minute, self._second, self._microsecond,
                    fold=self._fold)

    def timetz(self):
        return time(self._hour, self._minute, self._second, self._microsecond,
                    self._tzinfo, fold=self._fold)

    def replace(self, year=None, month=None, day=None, hour=None, minute=None,
                second=None, microsecond=None, tzinfo=True, *, fold=None):
        return type(self)(self._year if year is None else year,
                          self._month if month is None else month,
                          self._day if day is None else day,
                          self._hour if hour is None else hour,
                          self._minute if minute is None else minute,
                          self._second if second is None else second,
                          self._microsecond if microsecond is None else microsecond,
                          self._tzinfo if tzinfo is True else tzinfo,
                          fold=self._fold if fold is None else fold)

    def timetuple(self):
        weekday, yearday = _weekday_fields(self._year, self._month, self._day)
        saving = self.dst()
        flag = -1 if saving is None else (1 if saving else 0)
        return _time.struct_time((self._year, self._month, self._day, self._hour,
                                  self._minute, self._second, weekday, yearday, flag))

    def utctimetuple(self):
        offset = self.utcoffset()
        moment = self if offset is None else self.replace(tzinfo=None) - offset
        weekday, yearday = _weekday_fields(moment._year, moment._month, moment._day)
        return _time.struct_time((moment._year, moment._month, moment._day,
                                  moment._hour, moment._minute, moment._second,
                                  weekday, yearday, 0))

    def timestamp(self):
        if self._tzinfo is None:
            whole = _time.mktime((self._year, self._month, self._day, self._hour,
                                  self._minute, self._second, 0, 1, -1))
            return whole + self._microsecond / 1000000
        return (self - _EPOCH).total_seconds()

    def astimezone(self, tz=None):
        if tz is None:
            stamp = int(self.timestamp() // 1)
            local = _time.localtime(stamp)
            tz = timezone(timedelta(seconds=local.tm_gmtoff), local.tm_zone)
        elif not isinstance(tz, tzinfo):
            raise TypeError("tzinfo argument must be None or of a tzinfo subclass, "
                            "not type '%s'" % type(tz).__name__)
        mine = self._tzinfo
        if mine is None:
            stamp = int(self.timestamp() // 1)
            local = _time.localtime(stamp)
            mine = timezone(timedelta(seconds=local.tm_gmtoff), local.tm_zone)
            offset = mine.utcoffset(None)
        else:
            offset = self.utcoffset()
            if offset is None:
                mine = None
        if tz is mine:
            return self
        utc = (self.replace(tzinfo=None) - offset).replace(tzinfo=tz)
        return tz.fromutc(utc)

    def isoformat(self, sep="T", timespec="auto"):
        return ("%04d-%02d-%02d%s" % (self._year, self._month, self._day, sep)
                + _clock_text(self._hour, self._minute, self._second,
                              self._microsecond, timespec)
                + _offset_text(self.utcoffset(), ":"))

    def ctime(self):
        return _ctime(self.timetuple())

    def strftime(self, format):
        return _strftime(self, format, self.timetuple())

    def __str__(self):
        return self.isoformat(" ")

    def __repr__(self):
        text = "%d, %d, %d, %d, %d" % (self._year, self._month, self._day,
                                       self._hour, self._minute)
        if self._microsecond:
            text += ", %d, %d" % (self._second, self._microsecond)
        elif self._second:
            text += ", %d" % self._second
        if self._tzinfo is not None:
            text += ", tzinfo=%r" % (self._tzinfo,)
        if self._fold:
            text += ", fold=1"
        return "datetime.%s(%s)" % (type(self).__name__, text)

    def _compare(self, other, ordering):
        """Negative, zero or positive; None when one has a zone and one has not."""
        a = self._us()
        b = other._us()
        if self._tzinfo is not other._tzinfo:
            mine = self.utcoffset()
            theirs = other.utcoffset()
            if (mine is None) != (theirs is None):
                if ordering:
                    raise TypeError("can't compare offset-naive and offset-aware datetimes")
                return None
            if mine is not None:
                a -= mine._us()
                b -= theirs._us()
        return (a > b) - (a < b)

    def __eq__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, False) == 0
        return NotImplemented

    def __ne__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, False) != 0
        return NotImplemented

    def __lt__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, True) < 0
        return NotImplemented

    def __le__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, True) <= 0
        return NotImplemented

    def __gt__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, True) > 0
        return NotImplemented

    def __ge__(self, other):
        if isinstance(other, datetime):
            return self._compare(other, True) >= 0
        return NotImplemented

    def __hash__(self):
        offset = self.utcoffset()
        if offset is None:
            return hash((self._year, self._month, self._day, self._hour,
                         self._minute, self._second, self._microsecond))
        return hash(self._us() - offset._us())

    def __add__(self, other):
        if isinstance(other, timedelta):
            return type(self)._from_us(self._us() + other._us(), self._tzinfo)
        return NotImplemented

    def __radd__(self, other):
        return self.__add__(other)

    def __sub__(self, other):
        if isinstance(other, timedelta):
            return type(self)._from_us(self._us() - other._us(), self._tzinfo)
        if isinstance(other, datetime):
            a = self._us()
            b = other._us()
            if self._tzinfo is not other._tzinfo:
                mine = self.utcoffset()
                theirs = other.utcoffset()
                if (mine is None) != (theirs is None):
                    raise TypeError("can't subtract offset-naive and offset-aware datetimes")
                if mine is not None:
                    a -= mine._us()
                    b -= theirs._us()
            return _span(a - b)
        return NotImplemented


datetime.min = datetime(1, 1, 1)
datetime.max = datetime(9999, 12, 31, 23, 59, 59, 999999)
datetime.resolution = timedelta(microseconds=1)
_EPOCH = datetime(1970, 1, 1, tzinfo=UTC)
