"""Exact rational numbers.

A Fraction is a pair of ints in lowest terms with the sign on the numerator.
Arithmetic between fractions and ints is exact; a float or a complex operand
turns the result into that type, as it does for an int.

Differences from CPython's module:

- There is no `numbers` module here yet, so Fraction's only base is object.
  Where CPython asks for a numbers.Rational, this asks for an int, a Fraction,
  or an instance whose numerator and denominator are both ints.
- There is no `decimal` module here yet, so from_decimal takes only ints and
  fractions have no Decimal to convert.  from_decimal looks for the module each
  time, so it will take Decimals once there is one.
- A ratio from as_integer_ratio() is reduced if it was not in lowest terms;
  CPython keeps it as it came.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import math
import operator
import sys

__all__ = ["Fraction"]

_HASH_MODULUS = sys.hash_info.modulus
_HASH_INF = sys.hash_info.inf


def _is_rational(x):
    """Whether x is an exact ratio of two ints."""
    if isinstance(x, (int, Fraction)):
        return True
    if isinstance(x, (type, float, complex, str)):
        return False
    return (isinstance(getattr(x, "numerator", None), int)
            and isinstance(getattr(x, "denominator", None), int))


def _has_ratio(x):
    return not isinstance(x, type) and hasattr(x, "as_integer_ratio")


# --- reading a string -------------------------------------------------------

def _digits(s, i):
    """The end of the run of digits at s[i], where single underscores may
    stand between two digits; i itself when there is no digit there."""
    n = len(s)
    end = i
    while i < n and s[i].isdecimal():
        i += 1
        end = i
        if i < n and s[i] == "_":
            i += 1
    return end


def _parse(text):
    """The (numerator, denominator) text spells, not reduced, or None."""
    s = text.strip()
    n = len(s)
    i = 0
    negative = False
    if i < n and s[i] in "+-":
        negative = s[i] == "-"
        i += 1
    j = _digits(s, i)
    whole = s[i:j]
    num = int(whole) if whole else 0
    den = 1
    rest = s[j:].lstrip()
    if whole and rest[:1] == "/":
        rest = rest[1:].lstrip()
        if not rest or _digits(rest, 0) != len(rest):
            return None
        den = int(rest)
    else:
        i = j
        if i < n and s[i] == ".":
            j = _digits(s, i + 1)
            places = s[i + 1:j].replace("_", "")
            if places:
                den = 10 ** len(places)
                num = num * den + int(places)
            elif not whole:
                return None
            i = j
        elif not whole:
            return None
        if i < n and s[i] in "eE":
            i += 1
            down = False
            if i < n and s[i] in "+-":
                down = s[i] == "-"
                i += 1
            j = _digits(s, i)
            if j == i:
                return None
            power = 10 ** int(s[i:j])
            if down:
                den *= power
            else:
                num *= power
            i = j
        if i != n:
            return None
    return (-num if negative else num), den


# --- formatting -------------------------------------------------------------

def _div_half_even(n, d):
    """n / d to the nearest int, a tie going to the even one; d > 0."""
    q, r = divmod(n, d)
    r *= 2
    if r > d or (r == d and q % 2):
        q += 1
    return q


def _round_to_exponent(n, d, exponent):
    """n / d, both positive or n zero, as a count of 10**exponent."""
    if exponent >= 0:
        return _div_half_even(n, d * 10 ** exponent)
    return _div_half_even(n * 10 ** -exponent, d)


def _round_to_figures(n, d, figures):
    """n / d as (count, exponent) where count has exactly figures digits."""
    if n == 0:
        return 0, 1 - figures
    size = len(str(n)) - len(str(d))
    # n / d lies between 10**(size-1) and 10**(size+1); find which decade.
    if size >= 0:
        reaches = n >= d * 10 ** size
    else:
        reaches = n * 10 ** -size >= d
    exponent = size - figures + (1 if reaches else 0)
    count = _round_to_exponent(n, d, exponent)
    if len(str(count)) > figures:
        count //= 10
        exponent += 1
    return count, exponent


def _group(digits, sep):
    """digits with sep between threes, counted from the right."""
    first = len(digits) % 3 or 3
    parts = [digits[:first]]
    for i in range(first, len(digits), 3):
        parts.append(digits[i:i + 3])
    return sep.join(parts)


def _read_spec(spec):
    """The fields of a format spec as a dict, or None if it is malformed.

    type is "" for the n/d style, which takes no zero padding, no z and no
    precision; otherwise it is one of eEfFgG%."""
    n = len(spec)
    i = 0
    fill, align = " ", ""
    if n > 1 and spec[1] in "<>=^":
        fill, align = spec[0], spec[1]
        i = 2
    elif n and spec[0] in "<>=^":
        align = spec[0]
        i = 1
    kind = spec[-1] if n > i and spec[-1] in "eEfFgG%" else ""
    end = n - 1 if kind else n

    sign = "-"
    if i < end and spec[i] in "-+ ":
        sign = spec[i]
        i += 1
    no_neg_zero = False
    if kind and i < end and spec[i] == "z":
        no_neg_zero = True
        i += 1
    alt = False
    if i < end and spec[i] == "#":
        alt = True
        i += 1
    zeropad = False
    if i + 1 < end and spec[i] == "0" and spec[i + 1] in "0123456789":
        if not kind or align:
            return None
        zeropad = True
        i += 1
    start = i
    while i < end and spec[i] in "0123456789":
        i += 1
    width = int(spec[start:i]) if i > start else 0
    sep = ""
    if i < end and spec[i] in ",_":
        sep = spec[i]
        i += 1
    precision, frac_sep = 6, ""
    if kind and i < end and spec[i] == ".":
        i += 1
        start = i
        while i < end and spec[i] in "0123456789":
            i += 1
        if i > start:
            precision = int(spec[start:i])
        if i < end and spec[i] in ",_":
            frac_sep = spec[i]
            i += 1
        elif i == start:
            return None
    if i != end:
        return None
    return {"fill": fill, "align": align or ">", "sign": sign,
            "no_neg_zero": no_neg_zero, "alt": alt, "zeropad": zeropad,
            "width": width, "sep": sep, "precision": precision,
            "frac_sep": frac_sep, "type": kind}


def _pad(sign, body, f):
    """sign and body, filled out to the spec's width."""
    room = f["width"] - len(sign) - len(body)
    if room <= 0:
        return sign + body
    fill, align = f["fill"], f["align"]
    if align == "<":
        return sign + body + fill * room
    if align == "=":
        return sign + fill * room + body
    if align == "^":
        left = room // 2
        return fill * left + sign + body + fill * (room - left)
    return fill * room + sign + body


def _sign_of(negative, f):
    if negative:
        return "-"
    return "" if f["sign"] == "-" else f["sign"]


def _format_ratio(n, d, f):
    """The n/d style."""
    sep = f["sep"]
    body = str(abs(n))
    if sep:
        body = _group(body, sep)
    if d > 1 or f["alt"]:
        below = str(d)
        body += "/" + (_group(below, sep) if sep else below)
    return _pad(_sign_of(n < 0, f), body, f)


def _format_decimal(n, d, f):
    """The styles a float has, with every digit exact."""
    kind = f["type"]
    precision = f["precision"]
    negative = n < 0
    n = abs(n)
    general = kind in "gG"
    scientific = False
    if kind in "fF%":
        if kind == "%":
            n *= 100
        exponent = -precision
        count = _round_to_exponent(n, d, exponent)
        point = precision
    else:
        figures = max(precision, 1) if general else precision + 1
        count, exponent = _round_to_figures(n, d, figures)
        top = exponent + figures - 1        # the leading digit's power of ten
        scientific = not general or top < -4 or top >= figures
        point = figures - 1 if scientific else -exponent
    if count == 0 and f["no_neg_zero"]:
        negative = False

    digits = str(count).zfill(point + 1)
    cut = len(digits) - point
    whole, places = digits[:cut], digits[cut:]
    if general and not f["alt"]:
        places = places.rstrip("0")
    if f["frac_sep"]:
        places = f["frac_sep"].join(
            [places[i:i + 3] for i in range(0, len(places), 3)])

    tail = "." + places if places or f["alt"] else ""
    if scientific:
        letter = "E" if kind in "EG" else "e"
        tail += letter + ("-" if top < 0 else "+") + str(abs(top)).zfill(2)
    elif kind == "%":
        tail += "%"

    sign = _sign_of(negative, f)
    sep = f["sep"]
    if f["zeropad"]:
        room = f["width"] - len(sign) - len(tail)
        # With separators, three digits take four columns, and the number may
        # not begin with a separator.
        whole = whole.zfill(3 * room // 4 + 1 if sep else room)
    if sep:
        whole = _group(whole, sep)
    return _pad(sign, whole + tail, f)


# --- the operators ----------------------------------------------------------

def _make(n, d):
    """The Fraction n/d, which must be in lowest terms already, with d > 0."""
    self = object.__new__(Fraction)
    self._numerator = n
    self._denominator = d
    return self


def _reduced(n, d):
    """The Fraction n/d in lowest terms; d is not zero."""
    g = math.gcd(n, d)
    if d < 0:
        g = -g
    return _make(n // g, d // g)


def _add(a, b):
    da, db = a._denominator, b._denominator
    return _reduced(a._numerator * db + b._numerator * da, da * db)


def _sub(a, b):
    da, db = a._denominator, b._denominator
    return _reduced(a._numerator * db - b._numerator * da, da * db)


def _mul(a, b):
    return _reduced(a._numerator * b._numerator,
                    a._denominator * b._denominator)


def _truediv(a, b):
    n = a._numerator * b._denominator
    d = a._denominator * b._numerator
    if d == 0:
        raise ZeroDivisionError("Fraction(1, 0)")
    return _reduced(n, d)


def _floordiv(a, b):
    return ((a._numerator * b._denominator)
            // (a._denominator * b._numerator))


def _divmod(a, b):
    da, db = a._denominator, b._denominator
    q, r = divmod(a._numerator * db, da * b._numerator)
    return q, _reduced(r, da * db)


def _mod(a, b):
    da, db = a._denominator, b._denominator
    return _reduced((a._numerator * db) % (b._numerator * da), da * db)


def _forward(a, b, exact, loose, takes_complex):
    """a OP b for a Fraction a."""
    if isinstance(b, Fraction):
        return exact(a, b)
    if isinstance(b, int):
        return exact(a, _make(int(b), 1))
    if isinstance(b, float) or (takes_complex and isinstance(b, complex)):
        return loose(float(a), b)
    return NotImplemented


def _reverse(b, a, exact, loose, takes_complex):
    """a OP b for a Fraction b, when a could not do it."""
    if _is_rational(a):
        return exact(Fraction(a), b)
    if isinstance(a, float):
        return loose(float(a), float(b))
    if takes_complex and isinstance(a, complex):
        return loose(complex(a), float(b))
    return NotImplemented


class Fraction:
    """A rational number, kept exactly.

    Fraction(n, d) is n/d for two rationals; Fraction(x) converts an int, a
    fraction, a float, anything with as_integer_ratio(), or a string such as
    "3/4", "-0.25" or "1e-3"."""

    __slots__ = ("_numerator", "_denominator")

    def __new__(cls, numerator=0, denominator=None):
        if denominator is None:
            if type(numerator) is int:
                n, d = numerator, 1
            elif _is_rational(numerator):
                n, d = numerator.numerator, numerator.denominator
            elif isinstance(numerator, str):
                pair = _parse(numerator)
                if pair is None:
                    raise ValueError("Invalid literal for Fraction: %r"
                                     % (numerator,))
                n, d = pair
            elif _has_ratio(numerator):
                n, d = numerator.as_integer_ratio()
            else:
                raise TypeError("argument should be a string or a Rational "
                                "instance or have the as_integer_ratio() "
                                "method")
        elif type(numerator) is int and type(denominator) is int:
            n, d = numerator, denominator
        elif _is_rational(numerator) and _is_rational(denominator):
            n = numerator.numerator * denominator.denominator
            d = denominator.numerator * numerator.denominator
        else:
            raise TypeError("both arguments should be Rational instances")
        if d == 0:
            raise ZeroDivisionError("Fraction(%s, 0)" % n)
        if d != 1:
            g = math.gcd(n, d)
            if d < 0:
                g = -g
            n //= g
            d //= g
        self = super(Fraction, cls).__new__(cls)
        self._numerator = n
        self._denominator = d
        return self

    @classmethod
    def from_number(cls, number):
        """number converted exactly; unlike the constructor, no strings."""
        if _is_rational(number):
            return cls(number.numerator, number.denominator)
        if _has_ratio(number):
            n, d = number.as_integer_ratio()
            return cls(n, d)
        raise TypeError("argument should be a Rational instance or have the "
                        "as_integer_ratio() method")

    @classmethod
    def from_float(cls, f):
        """The exact value of a float, or an int."""
        if isinstance(f, int):
            return cls(f)
        if not isinstance(f, float):
            raise TypeError("%s.from_float() only takes floats, not %r (%s)"
                            % (cls.__name__, f, type(f).__name__))
        n, d = f.as_integer_ratio()
        return cls(n, d)

    @classmethod
    def from_decimal(cls, dec):
        """The exact value of a Decimal, or an int."""
        if isinstance(dec, int):
            return cls(dec)
        try:
            from decimal import Decimal
        except ImportError:
            Decimal = ()
        if not isinstance(dec, Decimal):
            raise TypeError(
                "%s.from_decimal() only takes Decimals, not %r (%s)"
                % (cls.__name__, dec, type(dec).__name__))
        n, d = dec.as_integer_ratio()
        return cls(n, d)

    @property
    def numerator(self):
        return self._numerator

    @property
    def denominator(self):
        return self._denominator

    @property
    def real(self):
        return +self

    @property
    def imag(self):
        return 0

    def conjugate(self):
        return +self

    def is_integer(self):
        """Whether the value is a whole number."""
        return self._denominator == 1

    def as_integer_ratio(self):
        """The (numerator, denominator) pair."""
        return (self._numerator, self._denominator)

    def limit_denominator(self, max_denominator=1000000):
        """The closest Fraction whose denominator is at most max_denominator."""
        if max_denominator < 1:
            raise ValueError("max_denominator should be at least 1")
        if self._denominator <= max_denominator:
            return Fraction(self)
        # Walk the continued fraction, keeping the last two convergents, until
        # the next one's denominator would be too big.
        n, d = self._numerator, self._denominator
        p0, q0, p1, q1 = 0, 1, 1, 0
        while True:
            a = n // d
            q2 = q0 + a * q1
            if q2 > max_denominator:
                break
            p0, q0, p1, q1 = p1, q1, p0 + a * p1, q2
            n, d = d, n - a * d
        # The answer is the last convergent or the furthest step allowed
        # towards the next; they lie on either side of the value.
        k = (max_denominator - q0) // q1
        # 1/(q1*(q0+k*q1)) is the gap between the two, and d/(q1*D) is how far
        # the convergent is from the value; a tie goes to the convergent.
        if 2 * d * (q0 + k * q1) <= self._denominator:
            return _make(p1, q1)
        return _make(p0 + k * p1, q0 + k * q1)

    def __repr__(self):
        return "%s(%s, %s)" % (self.__class__.__name__,
                               self._numerator, self._denominator)

    def __str__(self):
        if self._denominator == 1:
            return str(self._numerator)
        return "%s/%s" % (self._numerator, self._denominator)

    def __format__(self, format_spec):
        fields = _read_spec(format_spec)
        if fields is None:
            raise ValueError("Invalid format specifier %r for object of "
                             "type %r" % (format_spec, type(self).__name__))
        if fields["type"]:
            return _format_decimal(self._numerator, self._denominator, fields)
        return _format_ratio(self._numerator, self._denominator, fields)

    def __add__(a, b):
        return _forward(a, b, _add, operator.add, True)

    def __radd__(b, a):
        return _reverse(b, a, _add, operator.add, True)

    def __sub__(a, b):
        return _forward(a, b, _sub, operator.sub, True)

    def __rsub__(b, a):
        return _reverse(b, a, _sub, operator.sub, True)

    def __mul__(a, b):
        return _forward(a, b, _mul, operator.mul, True)

    def __rmul__(b, a):
        return _reverse(b, a, _mul, operator.mul, True)

    def __truediv__(a, b):
        return _forward(a, b, _truediv, operator.truediv, True)

    def __rtruediv__(b, a):
        return _reverse(b, a, _truediv, operator.truediv, True)

    def __floordiv__(a, b):
        return _forward(a, b, _floordiv, operator.floordiv, False)

    def __rfloordiv__(b, a):
        return _reverse(b, a, _floordiv, operator.floordiv, False)

    def __mod__(a, b):
        return _forward(a, b, _mod, operator.mod, False)

    def __rmod__(b, a):
        return _reverse(b, a, _mod, operator.mod, False)

    def __divmod__(a, b):
        return _forward(a, b, _divmod, divmod, False)

    def __rdivmod__(b, a):
        return _reverse(b, a, _divmod, divmod, False)

    def __pow__(a, b, modulo=None):
        """Exact when b is a whole number, a float or complex otherwise."""
        if modulo is not None:
            return NotImplemented
        if _is_rational(b):
            if b.denominator != 1:
                return float(a) ** float(b)
            n, d, power = a._numerator, a._denominator, b.numerator
            if power < 0:
                if n == 0:
                    raise ZeroDivisionError("Fraction(%s, 0)" % d ** -power)
                n, d, power = d, n, -power
                if d < 0:
                    n, d = -n, -d
            return _make(n ** power, d ** power)
        if isinstance(b, (float, complex)):
            return float(a) ** b
        return NotImplemented

    def __rpow__(b, a, modulo=None):
        if modulo is not None:
            return NotImplemented
        if b._denominator == 1 and b._numerator >= 0:
            return a ** b._numerator
        if _is_rational(a):
            return Fraction(a) ** b
        if b._denominator == 1:
            return a ** b._numerator
        return a ** float(b)

    def __pos__(a):
        return _make(a._numerator, a._denominator)

    def __neg__(a):
        return _make(-a._numerator, a._denominator)

    def __abs__(a):
        return _make(abs(a._numerator), a._denominator)

    def __int__(a):
        return a.__trunc__()

    def __float__(a):
        return a._numerator / a._denominator

    def __complex__(a):
        return complex(float(a))

    def __trunc__(a):
        if a._numerator < 0:
            return -(-a._numerator // a._denominator)
        return a._numerator // a._denominator

    def __floor__(a):
        return a._numerator // a._denominator

    def __ceil__(a):
        return -(-a._numerator // a._denominator)

    def __round__(self, ndigits=None):
        """The nearest int, or with ndigits the nearest multiple of
        10**-ndigits as a Fraction; a tie goes to the even one."""
        if ndigits is None:
            return _div_half_even(self._numerator, self._denominator)
        shift = 10 ** abs(ndigits)
        if ndigits > 0:
            return Fraction(_div_half_even(self._numerator * shift,
                                           self._denominator), shift)
        return Fraction(_div_half_even(self._numerator,
                                       self._denominator * shift) * shift)

    def __hash__(self):
        """The hash of any int or float that equals this."""
        # A number's hash is its value modulo a prime, so n/d hashes to n times
        # the inverse of d; a multiple of the prime has none, and hashes as inf.
        if self._denominator % _HASH_MODULUS == 0:
            h = _HASH_INF
        else:
            inverse = pow(self._denominator, -1, _HASH_MODULUS)
            h = hash(hash(abs(self._numerator)) * inverse)
        if self._numerator < 0:
            h = -h
        return -2 if h == -1 else h

    def __eq__(a, b):
        if type(b) is int:
            return a._denominator == 1 and a._numerator == b
        if _is_rational(b):
            return (a._numerator == b.numerator
                    and a._denominator == b.denominator)
        if isinstance(b, complex) and b.imag == 0:
            b = b.real
        if isinstance(b, float):
            if math.isnan(b) or math.isinf(b):
                return False
            return a.as_integer_ratio() == b.as_integer_ratio()
        return NotImplemented

    def _compare(self, other, op):
        if _is_rational(other):
            return op(self._numerator * other.denominator,
                      self._denominator * other.numerator)
        if isinstance(other, float):
            if math.isnan(other) or math.isinf(other):
                return op(0.0, other)
            n, d = other.as_integer_ratio()
            return op(self._numerator * d, self._denominator * n)
        return NotImplemented

    def __lt__(a, b):
        return a._compare(b, operator.lt)

    def __gt__(a, b):
        return a._compare(b, operator.gt)

    def __le__(a, b):
        return a._compare(b, operator.le)

    def __ge__(a, b):
        return a._compare(b, operator.ge)

    def __bool__(a):
        return a._numerator != 0

    def __reduce__(self):
        return (self.__class__, (self._numerator, self._denominator))

    def __copy__(self):
        if type(self) is Fraction:
            return self
        return self.__class__(self._numerator, self._denominator)

    def __deepcopy__(self, memo):
        return self.__copy__()
