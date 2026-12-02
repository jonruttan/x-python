"""dataclasses -- classes that are mostly their fields.

x-python's own, written to CPython 3.14's interface.  @dataclass reads a
class's annotated names, in the order its body wrote them, as fields, and
gives the class the methods those fields imply: __init__, __repr__ and
__eq__, and on request the orderings, __hash__, and frozen instances that
refuse assignment.  field() says how one field is made, fields() lists
them, asdict(), astuple() and replace() take an instance apart or copy it
with changes, and make_dataclass() builds such a class from a list.

Here an annotation is evaluated when the class body runs, where CPython
3.14 defers it until it is read; so one naming a class not yet defined
fails at once here.  The generated methods are closures over the field
list, not source text compiled for each class.  A Field's metadata is a
read-only copy, not a mapping proxy.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import copy
import keyword
import sys

__all__ = ['dataclass', 'field', 'Field', 'FrozenInstanceError', 'InitVar',
           'KW_ONLY', 'MISSING', 'fields', 'asdict', 'astuple',
           'make_dataclass', 'replace', 'is_dataclass']


class FrozenInstanceError(AttributeError):
    pass


class _MISSING_TYPE:
    pass

MISSING = _MISSING_TYPE()


class _KW_ONLY_TYPE:
    pass

KW_ONLY = _KW_ONLY_TYPE()


class _FIELD_BASE:
    def __init__(self, name):
        self.name = name

    def __repr__(self):
        return self.name

_FIELD = _FIELD_BASE('_FIELD')
_FIELD_CLASSVAR = _FIELD_BASE('_FIELD_CLASSVAR')
_FIELD_INITVAR = _FIELD_BASE('_FIELD_INITVAR')

_FIELDS = '__dataclass_fields__'
_PARAMS = '__dataclass_params__'
_POST_INIT_NAME = '__post_init__'


def _type_text(t):
    """How an annotation reads in a signature."""
    if isinstance(t, str):
        return t
    if isinstance(t, type):
        name = getattr(t, '__qualname__', None) or t.__name__
        module = getattr(t, '__module__', None)
        if module in (None, 'builtins'):
            return name
        return module + '.' + name
    return repr(t)


class _InitVarType(type):
    # InitVar[int] is a subscript of the class, answered here
    def __getitem__(cls, type):
        return InitVar(type)


class InitVar(metaclass=_InitVarType):
    """An argument to __init__ that is handed on to __post_init__ and not kept."""

    def __init__(self, type):
        self.type = type

    def __repr__(self):
        return 'dataclasses.InitVar[%s]' % _type_text(self.type)


class _ReadOnly(dict):
    """A field's metadata: a dict that refuses to change."""

    def _refuse(self, *args, **kwds):
        raise TypeError("'mappingproxy' object does not support item assignment")

    __setitem__ = _refuse
    __delitem__ = _refuse
    clear = _refuse
    pop = _refuse
    popitem = _refuse
    setdefault = _refuse
    update = _refuse

    def __repr__(self):
        return 'mappingproxy(%s)' % dict.__repr__(self)

_EMPTY_METADATA = _ReadOnly()


class Field:
    __slots__ = ('name', 'type', 'default', 'default_factory', 'repr',
                 'hash', 'init', 'compare', 'metadata', 'kw_only', 'doc',
                 '_field_type')

    def __init__(self, default, default_factory, init, repr, hash, compare,
                 metadata, kw_only, doc):
        self.name = None
        self.type = None
        self.default = default
        self.default_factory = default_factory
        self.init = init
        self.repr = repr
        self.hash = hash
        self.compare = compare
        self.metadata = (_EMPTY_METADATA if metadata is None
                         else _ReadOnly(metadata))
        self.kw_only = kw_only
        self.doc = doc
        self._field_type = None

    def __repr__(self):
        return ('Field(name=%r,type=%r,default=%r,default_factory=%r,'
                'init=%r,repr=%r,hash=%r,compare=%r,metadata=%r,'
                'kw_only=%r,doc=%r,_field_type=%r)'
                % (self.name, self.type, self.default, self.default_factory,
                   self.init, self.repr, self.hash, self.compare,
                   self.metadata, self.kw_only, self.doc, self._field_type))


def field(*, default=MISSING, default_factory=MISSING, init=True, repr=True,
          hash=None, compare=True, metadata=None, kw_only=MISSING, doc=None):
    """Say how one field of a dataclass is made, shown, compared and hashed."""
    if default is not MISSING and default_factory is not MISSING:
        raise ValueError('cannot specify both default and default_factory')
    return Field(default, default_factory, init, repr, hash, compare,
                 metadata, kw_only, doc)


class _DataclassParams:
    __slots__ = ('init', 'repr', 'eq', 'order', 'unsafe_hash', 'frozen',
                 'match_args', 'kw_only', 'slots', 'weakref_slot')

    def __init__(self, init, repr, eq, order, unsafe_hash, frozen,
                 match_args, kw_only, slots, weakref_slot):
        self.init = init
        self.repr = repr
        self.eq = eq
        self.order = order
        self.unsafe_hash = unsafe_hash
        self.frozen = frozen
        self.match_args = match_args
        self.kw_only = kw_only
        self.slots = slots
        self.weakref_slot = weakref_slot

    def __repr__(self):
        return '_DataclassParams(' + ','.join(
            '%s=%r' % (n, getattr(self, n)) for n in self.__slots__) + ')'


# --- reading the class ---------------------------------------------------

def _lineage(cls):
    """CLS and the classes it derives from, each once, nearest first."""
    out = []
    todo = [cls]
    while todo:
        c = todo.pop(0)
        if c not in out:
            out.append(c)
            todo.extend(c.__bases__)
    return out


def _is_classvar(a):
    typing = sys.modules.get('typing')
    if isinstance(a, str):
        return a.startswith('ClassVar') or a.startswith('typing.ClassVar')
    if typing is not None:
        cv = getattr(typing, 'ClassVar', None)
        return a is cv or getattr(a, '__origin__', None) is cv
    return False


def _own_annotations(cls):
    """The annotations CLS's own body wrote, in order; not its bases'."""
    own = cls.__dict__
    if '__annotations__' in own:
        return own['__annotations__'] or {}
    if '__annotate_func__' in own or '__annotate__' in own:
        return cls.__annotations__
    return {}


def _unhashable_type(t):
    """Whether instances of T cannot be hashed, so make a shared default."""
    h = getattr(t, '__hash__', MISSING)
    if h is MISSING:
        # a builtin type here may keep no __hash__ attribute at all
        return issubclass(t, (list, dict, set, bytearray))
    return h is None


def _get_field(cls, name, a_type, default_kw_only):
    default = cls.__dict__.get(name, MISSING)
    if isinstance(default, Field):
        f = default
    else:
        f = field(default=default)
    f.name = name
    f.type = a_type
    f._field_type = _FIELD
    if _is_classvar(a_type):
        f._field_type = _FIELD_CLASSVAR
    elif isinstance(a_type, InitVar) or a_type is InitVar:
        f._field_type = _FIELD_INITVAR
    if f._field_type is not _FIELD:
        if f.default_factory is not MISSING:
            raise TypeError('field %s cannot have a default factory' % name)
    if f._field_type in (_FIELD, _FIELD_INITVAR):
        if f.kw_only is MISSING:
            f.kw_only = default_kw_only
    else:
        if f.kw_only is not MISSING:
            raise TypeError('field %s is a ClassVar but specifies kw_only'
                            % name)
    if f._field_type is _FIELD and f.default is not MISSING:
        if _unhashable_type(type(f.default)):
            raise ValueError('mutable default %s for field %s is not allowed:'
                             ' use default_factory' % (type(f.default), name))
    return f


def _set_new_attribute(cls, name, value):
    """Give CLS the attribute unless its body wrote one; True when it did."""
    if name in cls.__dict__:
        return True
    setattr(cls, name, value)
    return False


def _qualname(cls):
    return getattr(cls, '__qualname__', None) or cls.__name__


def _named(fn, cls, name):
    fn.__name__ = name
    try:
        fn.__qualname__ = '%s.%s' % (_qualname(cls), name)
    except (AttributeError, TypeError):
        pass
    return fn


# --- the methods ---------------------------------------------------------

def _and_list(names, word):
    quoted = ['%r' % n for n in names]
    if len(quoted) == 1:
        return quoted[0]
    if len(quoted) == 2:
        return '%s and %s' % (quoted[0], quoted[1])
    return ', '.join(quoted[:-1]) + ', and ' + quoted[-1]


def _make_init(cls, flds, frozen, has_post_init):
    init_fields = [f for f in flds
                   if f._field_type in (_FIELD, _FIELD_INITVAR)]
    positional = [f for f in init_fields if f.init and not f.kw_only]
    keyword_only = [f for f in init_fields if f.init and f.kw_only]
    taken = set(f.name for f in positional) | set(f.name for f in keyword_only)
    where = '%s.__init__()' % _qualname(cls)
    least = 1 + len([f for f in positional
                     if f.default is MISSING and f.default_factory is MISSING])
    most = 1 + len(positional)

    def __init__(self, *args, **kwargs):
        given = {}
        for f, v in zip(positional, args):
            given[f.name] = v
        for k in kwargs:
            if k not in taken:
                raise TypeError('%s got an unexpected keyword argument %r'
                                % (where, k))
            if k in given:
                raise TypeError('%s got multiple values for argument %r'
                                % (where, k))
            given[k] = kwargs[k]
        if len(args) > len(positional):
            if least == most:
                says = '%d positional argument%s' % (
                    most, '' if most == 1 else 's')
            else:
                says = 'from %d to %d positional arguments' % (least, most)
            raise TypeError('%s takes %s but %d %s given'
                            % (where, says, len(args) + 1,
                               'was' if len(args) == 0 else 'were'))
        for group, kind in ((positional, 'positional'),
                            (keyword_only, 'keyword-only')):
            lack = [f.name for f in group
                    if f.name not in given and f.default is MISSING
                    and f.default_factory is MISSING]
            if lack:
                raise TypeError('%s missing %d required %s argument%s: %s'
                                % (where, len(lack), kind,
                                   '' if len(lack) == 1 else 's',
                                   _and_list(lack, 'and')))
        initvars = []
        for f in init_fields:
            if f.init:
                if f.name in given:
                    v = given[f.name]
                elif f.default_factory is not MISSING:
                    v = f.default_factory()
                else:
                    v = f.default
            elif f.default_factory is not MISSING:
                v = f.default_factory()
            else:
                continue
            if f._field_type is _FIELD_INITVAR:
                initvars.append(v)
            elif frozen:
                object.__setattr__(self, f.name, v)
            else:
                setattr(self, f.name, v)
        if has_post_init:
            self.__post_init__(*initvars)

    return _named(__init__, cls, '__init__')


def _make_repr(cls, flds):
    shown = [f.name for f in flds if f._field_type is _FIELD and f.repr]
    busy = set()

    def __repr__(self):
        key = id(self)
        if key in busy:
            return '...'
        busy.add(key)
        try:
            return '%s(%s)' % (_qualname(self.__class__), ', '.join(
                '%s=%r' % (n, getattr(self, n)) for n in shown))
        finally:
            busy.discard(key)

    return _named(__repr__, cls, '__repr__')


def _compare_tuple(flds):
    names = [f.name for f in flds if f._field_type is _FIELD and f.compare]
    return lambda obj: tuple(getattr(obj, n) for n in names)


def _make_eq(cls, flds):
    key = _compare_tuple(flds)

    def __eq__(self, other):
        if self is other:
            return True
        if other.__class__ is self.__class__:
            return key(self) == key(other)
        return NotImplemented

    return _named(__eq__, cls, '__eq__')


def _make_order(cls, flds, name, test):
    key = _compare_tuple(flds)

    def compare(self, other):
        if other.__class__ is self.__class__:
            return test(key(self), key(other))
        return NotImplemented

    return _named(compare, cls, name)


def _make_hash(cls, flds):
    names = [f.name for f in flds if f._field_type is _FIELD and
             (f.compare if f.hash is None else f.hash)]

    def __hash__(self):
        return hash(tuple(getattr(self, n) for n in names))

    return _named(__hash__, cls, '__hash__')


def _make_frozen(cls, flds):
    names = set(f.name for f in flds if f._field_type is _FIELD)

    def __setattr__(self, name, value):
        if type(self) is cls or name in names:
            raise FrozenInstanceError('cannot assign to field %r' % name)
        object.__setattr__(self, name, value)

    def __delattr__(self, name):
        if type(self) is cls or name in names:
            raise FrozenInstanceError('cannot delete field %r' % name)
        object.__delattr__(self, name)

    return (_named(__setattr__, cls, '__setattr__'),
            _named(__delattr__, cls, '__delattr__'))


def _signature_text(cls, flds):
    params = []
    starred = False
    init_fields = [f for f in flds
                   if f._field_type in (_FIELD, _FIELD_INITVAR) and f.init]
    for f in ([f for f in init_fields if not f.kw_only] +
              [f for f in init_fields if f.kw_only]):
        if f.kw_only and not starred:
            params.append('*')
            starred = True
        t = f.type.type if isinstance(f.type, InitVar) else f.type
        text = '%s: %s' % (f.name, _type_text(t))
        if f.default_factory is not MISSING:
            text += ' = <factory>'
        elif f.default is not MISSING:
            text += ' = %r' % (f.default,)
        params.append(text)
    return '%s(%s)' % (cls.__name__, ', '.join(params))


_ORDERS = (('__lt__', lambda a, b: a < b), ('__le__', lambda a, b: a <= b),
           ('__gt__', lambda a, b: a > b), ('__ge__', lambda a, b: a >= b))


def _process_class(cls, init, repr, eq, order, unsafe_hash, frozen,
                   match_args, kw_only, slots, weakref_slot):
    flds = {}
    setattr(cls, _PARAMS, _DataclassParams(init, repr, eq, order, unsafe_hash,
                                           frozen, match_args, kw_only, slots,
                                           weakref_slot))

    any_frozen_base = False
    all_frozen_bases = None
    has_dataclass_bases = False
    for b in reversed(_lineage(cls)[1:]):
        base_fields = b.__dict__.get(_FIELDS)
        if base_fields is not None:
            has_dataclass_bases = True
            for f in base_fields.values():
                flds[f.name] = f
            if all_frozen_bases is None:
                all_frozen_bases = True
            base_frozen = b.__dict__[_PARAMS].frozen
            any_frozen_base = any_frozen_base or base_frozen
            all_frozen_bases = all_frozen_bases and base_frozen

    annotations = _own_annotations(cls)
    own = []
    kw_only_seen = False
    for name, a_type in annotations.items():
        if a_type is KW_ONLY or a_type is _KW_ONLY_TYPE:
            if kw_only_seen:
                raise TypeError('%r is KW_ONLY, but KW_ONLY has already been '
                                'specified' % name)
            kw_only_seen = True
            kw_only = True
        else:
            own.append(_get_field(cls, name, a_type, kw_only))

    for f in own:
        flds[f.name] = f
        if isinstance(cls.__dict__.get(f.name), Field):
            if f.default is MISSING:
                delattr(cls, f.name)
            else:
                setattr(cls, f.name, f.default)

    for name, value in cls.__dict__.items():
        if isinstance(value, Field) and name not in annotations:
            raise TypeError('%r is a field but has no type annotation' % name)

    if has_dataclass_bases:
        if any_frozen_base and not frozen:
            raise TypeError('cannot inherit non-frozen dataclass from a '
                            'frozen one')
        if all_frozen_bases is False and frozen:
            raise TypeError('cannot inherit frozen dataclass from a '
                            'non-frozen one')

    setattr(cls, _FIELDS, flds)

    class_hash = cls.__dict__.get('__hash__', MISSING)
    has_explicit_hash = not (class_hash is MISSING or
                             (class_hash is None and '__eq__' in cls.__dict__))

    if order and not eq:
        raise ValueError('eq must be true if order is true')

    all_fields = list(flds.values())
    std_init = [f for f in all_fields
                if f._field_type in (_FIELD, _FIELD_INITVAR) and f.init
                and not f.kw_only]

    if init:
        seen_default = None
        for f in std_init:
            if f.default is MISSING and f.default_factory is MISSING:
                if seen_default is not None:
                    raise TypeError('non-default argument %r follows default '
                                    'argument %r' % (f.name, seen_default))
            elif seen_default is None:
                seen_default = f.name
        _set_new_attribute(cls, '__init__',
                           _make_init(cls, all_fields, frozen,
                                      hasattr(cls, _POST_INIT_NAME)))

    if repr:
        _set_new_attribute(cls, '__repr__', _make_repr(cls, all_fields))

    if eq:
        _set_new_attribute(cls, '__eq__', _make_eq(cls, all_fields))

    if order:
        for name, test in _ORDERS:
            if _set_new_attribute(cls, name,
                                  _make_order(cls, all_fields, name, test)):
                raise TypeError('Cannot overwrite attribute %s in class %s '
                                'Consider using functools.total_ordering'
                                % (name, cls.__name__))

    if frozen:
        setter, deleter = _make_frozen(cls, all_fields)
        for name, fn in (('__setattr__', setter), ('__delattr__', deleter)):
            if _set_new_attribute(cls, name, fn):
                raise TypeError('Cannot overwrite attribute %s in class %s'
                                % (name, cls.__name__))

    if unsafe_hash:
        if has_explicit_hash:
            raise TypeError('Cannot overwrite attribute __hash__ in class %s'
                            % cls.__name__)
        cls.__hash__ = _make_hash(cls, all_fields)
    elif eq and not has_explicit_hash:
        if frozen:
            cls.__hash__ = _make_hash(cls, all_fields)
        else:
            cls.__hash__ = None

    if not cls.__dict__.get('__doc__'):
        try:
            cls.__doc__ = _signature_text(cls, all_fields)
        except (AttributeError, TypeError, ValueError):
            pass

    if match_args:
        _set_new_attribute(cls, '__match_args__',
                           tuple(f.name for f in std_init))

    if weakref_slot and not slots:
        raise TypeError('weakref_slot is True but slots is False')
    if slots:
        cls = _add_slots(cls, frozen, weakref_slot)

    setattr(cls, '__replace__', _replace)
    return cls


def _add_slots(cls, is_frozen, weakref_slot):
    names = tuple(f.name for f in fields(cls))
    cls_dict = dict(cls.__dict__)
    for name in names:
        cls_dict.pop(name, None)
    cls_dict.pop('__dict__', None)
    cls_dict.pop('__weakref__', None)
    cls_dict['__slots__'] = names + (('__weakref__',) if weakref_slot else ())
    qualname = getattr(cls, '__qualname__', None)
    made = type(cls)(cls.__name__, cls.__bases__, cls_dict)
    if qualname is not None:
        made.__qualname__ = qualname
    return made


def dataclass(cls=None, *, init=True, repr=True, eq=True, order=False,
              unsafe_hash=False, frozen=False, match_args=True,
              kw_only=False, slots=False, weakref_slot=False):
    """Make CLS a dataclass: its annotated names become fields, and it gets
    the methods they imply.  With arguments, answer the decorator."""

    def wrap(cls):
        return _process_class(cls, init, repr, eq, order, unsafe_hash,
                              frozen, match_args, kw_only, slots,
                              weakref_slot)

    if cls is None:
        return wrap
    return wrap(cls)


# --- reading and copying instances ----------------------------------------

def fields(class_or_instance):
    """The fields of a dataclass or one of its instances, as a tuple."""
    flds = getattr(class_or_instance, _FIELDS, None)
    if flds is None:
        raise TypeError('must be called with a dataclass type or instance')
    return tuple(f for f in flds.values() if f._field_type is _FIELD)


def _is_dataclass_instance(obj):
    return hasattr(type(obj), _FIELDS)


def is_dataclass(obj):
    """Whether OBJ is a dataclass or an instance of one."""
    cls = obj if isinstance(obj, type) else type(obj)
    return hasattr(cls, _FIELDS)


def _asdict_inner(obj, dict_factory):
    if _is_dataclass_instance(obj):
        return dict_factory([(f.name, _asdict_inner(getattr(obj, f.name),
                                                    dict_factory))
                             for f in fields(obj)])
    if isinstance(obj, tuple) and hasattr(obj, '_fields'):
        return type(obj)(*[_asdict_inner(v, dict_factory) for v in obj])
    if isinstance(obj, (list, tuple)):
        return type(obj)(_asdict_inner(v, dict_factory) for v in obj)
    if isinstance(obj, dict):
        return type(obj)((_asdict_inner(k, dict_factory),
                          _asdict_inner(v, dict_factory))
                         for k, v in obj.items())
    return copy.deepcopy(obj)


def asdict(obj, *, dict_factory=dict):
    """A dataclass instance as a dict of its fields, recursively."""
    if not _is_dataclass_instance(obj):
        raise TypeError('asdict() should be called on dataclass instances')
    return _asdict_inner(obj, dict_factory)


def _astuple_inner(obj, tuple_factory):
    if _is_dataclass_instance(obj):
        return tuple_factory([_astuple_inner(getattr(obj, f.name),
                                             tuple_factory)
                              for f in fields(obj)])
    if isinstance(obj, tuple) and hasattr(obj, '_fields'):
        return type(obj)(*[_astuple_inner(v, tuple_factory) for v in obj])
    if isinstance(obj, (list, tuple)):
        return type(obj)(_astuple_inner(v, tuple_factory) for v in obj)
    if isinstance(obj, dict):
        return type(obj)((_astuple_inner(k, tuple_factory),
                          _astuple_inner(v, tuple_factory))
                         for k, v in obj.items())
    return copy.deepcopy(obj)


def astuple(obj, *, tuple_factory=tuple):
    """A dataclass instance as a tuple of its fields, recursively."""
    if not _is_dataclass_instance(obj):
        raise TypeError('astuple() should be called on dataclass instances')
    return _astuple_inner(obj, tuple_factory)


def _replace(self, **changes):
    for f in getattr(self, _FIELDS).values():
        if f._field_type is _FIELD_CLASSVAR:
            continue
        if not f.init:
            if f.name in changes:
                raise TypeError('field %s is declared with init=False, it '
                                'cannot be specified with replace()' % f.name)
            continue
        if f.name not in changes:
            if f._field_type is _FIELD_INITVAR and f.default is MISSING:
                raise TypeError('InitVar %r must be specified with replace()'
                                % f.name)
            # an InitVar is not kept on the instance; what the class holds
            # under its name is its default
            changes[f.name] = (f.default if f._field_type is _FIELD_INITVAR
                               else getattr(self, f.name))
    return self.__class__(**changes)


def replace(obj, **changes):
    """A new instance of OBJ's class, with OBJ's fields but for CHANGES."""
    if not _is_dataclass_instance(obj):
        raise TypeError('replace() should be called on dataclass instances')
    return _replace(obj, **changes)


def _is_identifier(name):
    """Whether NAME could be written as a Python name."""
    if not name or not (name[0].isalpha() or name[0] == '_'):
        return False
    for c in name[1:]:
        if not (c.isalnum() or c == '_'):
            return False
    return True


def make_dataclass(cls_name, fields, *, bases=(), namespace=None, init=True,
                   repr=True, eq=True, order=False, unsafe_hash=False,
                   frozen=False, match_args=True, kw_only=False, slots=False,
                   weakref_slot=False, module=None, decorator=dataclass):
    """A dataclass named CLS_NAME, with FIELDS: each a name, a (name, type)
    or a (name, type, field())."""
    ns = dict(namespace) if namespace is not None else {}
    seen = set()
    annotations = {}
    for item in fields:
        if isinstance(item, str):
            name, tp = item, 'typing.Any'
        elif len(item) == 2:
            name, tp = item
        elif len(item) == 3:
            name, tp, spec = item
            ns[name] = spec
        else:
            raise TypeError('Invalid field: %r' % (item,))
        if not isinstance(name, str) or not _is_identifier(name):
            raise TypeError('Field names must be valid identifiers: %r'
                            % (name,))
        if keyword.iskeyword(name):
            raise TypeError('Field names must not be keywords: %r' % (name,))
        if name in seen:
            raise TypeError('Field name duplicated: %r' % (name,))
        seen.add(name)
        annotations[name] = tp
    ns['__annotations__'] = annotations
    if module is None:
        try:
            module = sys._getframe(1).f_globals.get('__name__', '__main__')
        except (AttributeError, ValueError):
            module = '__main__'
    ns['__module__'] = module
    meta = type(bases[0]) if bases else type
    cls = meta(cls_name, tuple(bases), ns)
    return decorator(cls, init=init, repr=repr, eq=eq, order=order,
                     unsafe_hash=unsafe_hash, frozen=frozen,
                     match_args=match_args, kw_only=kw_only, slots=slots,
                     weakref_slot=weakref_slot)
