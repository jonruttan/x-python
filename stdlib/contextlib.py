"""contextlib -- tools for the with statement.

x-python's own, written to CPython 3.14's interface: contextmanager and its
async twin, closing, suppress, redirect_stdout, nullcontext, chdir, the
exit stacks, and the abstract classes that say what a context manager is.

Where it differs from CPython: there is no abc module here yet, so the two
abstract classes answer isinstance() and issubclass() and refuse to be
instantiated by themselves, but have no register(), and they take no type
arguments.  asynccontextmanager is written but needs async generators, which
this runtime does not have yet.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import builtins
import os
import sys
from functools import wraps
from types import MethodType

__all__ = [
    'asynccontextmanager', 'contextmanager', 'closing', 'nullcontext',
    'AbstractContextManager', 'AbstractAsyncContextManager',
    'AsyncExitStack', 'ContextDecorator', 'ExitStack', 'redirect_stdout',
    'redirect_stderr', 'suppress', 'aclosing', 'chdir',
]


# --- what a context manager is ----------------------------------------------

class _Protocol(type):
    # A class whose own _protocol is (enter, exit) has every class with both
    # methods for a subclass.  A class derived from it inherits plainly, and can
    # be instantiated once it has an exit method of its own.

    def __subclasscheck__(cls, sub):
        if type.__subclasscheck__(cls, sub):
            return True
        names = cls.__dict__.get('_protocol')
        if names is None:
            return False
        # a method set to None is one the class says it does not have
        return (getattr(sub, names[0], None) is not None
                and getattr(sub, names[1], None) is not None)

    def __instancecheck__(cls, obj):
        return cls.__subclasscheck__(type(obj))

    def __call__(cls, *args, **kwds):
        for base in (AbstractContextManager, AbstractAsyncContextManager):
            name = base._protocol[1]
            if getattr(cls, name, None) is base.__dict__[name]:
                raise TypeError(
                    f"Can't instantiate abstract class {cls.__name__} without "
                    f"an implementation for abstract method {name!r}")
        return super().__call__(*args, **kwds)


class AbstractContextManager(metaclass=_Protocol):
    """A class with __enter__ and __exit__; __enter__ answers self unless
    it is overridden."""

    __slots__ = ()
    _protocol = ('__enter__', '__exit__')

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, traceback):
        return None


class AbstractAsyncContextManager(metaclass=_Protocol):
    """A class with __aenter__ and __aexit__; __aenter__ answers self unless
    it is overridden."""

    __slots__ = ()
    _protocol = ('__aenter__', '__aexit__')

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc_value, traceback):
        return None


# --- a context manager as a decorator ---------------------------------------

class ContextDecorator:
    "Lets a context manager decorate a function, which then runs inside it."

    def _recreate_cm(self):
        # a manager that works once answers a new one for each call
        return self

    def __call__(self, func):
        @wraps(func)
        def inner(*args, **kwds):
            with self._recreate_cm():
                return func(*args, **kwds)
        return inner


class AsyncContextDecorator:
    "Lets an async context manager decorate a coroutine function."

    def _recreate_cm(self):
        return self

    def __call__(self, func):
        @wraps(func)
        async def inner(*args, **kwds):
            async with self._recreate_cm():
                return await func(*args, **kwds)
        return inner


# --- generators as context managers -----------------------------------------

def _restore(exc, traceback):
    # exc is on its way back out of the with statement it came from, which is
    # not a line its traceback should gain
    if traceback is not None:
        exc.__traceback__ = traceback


class _GeneratorBase:
    _stop = StopIteration

    def __init__(self, func, args, kwds):
        self.gen = func(*args, **kwds)
        self.func, self.args, self.kwds = func, args, kwds
        # help() on an instance shows the function's own words
        doc = getattr(func, '__doc__', None)
        if doc is None:
            doc = getattr(type(self), '__doc__', None)
        self.__doc__ = doc

    def _recreate_cm(self):
        return self.__class__(self.func, self.args, self.kwds)

    def _forget(self):
        # the arguments are only for a decorator's sake, and would be kept
        # alive for as long as the body runs
        del self.args, self.kwds, self.func

    def _came_back(self, raised, value, traceback):
        # Is RAISED, out of the generator, only the VALUE thrown in?  A stop
        # thrown in comes out as the cause of a RuntimeError.
        if raised is not value:
            if not (isinstance(raised, RuntimeError)
                    and isinstance(value, self._stop)
                    and raised.__cause__ is value):
                return False
        _restore(value, traceback)
        return True


class _GeneratorContextManager(
        _GeneratorBase, AbstractContextManager, ContextDecorator):
    """What contextmanager's functions answer."""

    def __enter__(self):
        self._forget()
        try:
            return next(self.gen)
        except StopIteration:
            raise RuntimeError("generator didn't yield") from None

    def __exit__(self, typ, value, traceback):
        if typ is None:
            try:
                next(self.gen)
            except StopIteration:
                return False
            try:
                raise RuntimeError("generator didn't stop")
            finally:
                self.gen.close()
        if value is None:
            # only the class was given; the instance is what comes back
            value = typ()
        try:
            self.gen.throw(value)
        except StopIteration as exc:
            # the generator ended, so it dealt with the exception, unless this
            # is the very one thrown in
            return exc is not value
        except BaseException as exc:
            if self._came_back(exc, value, traceback):
                return False
            raise
        try:
            raise RuntimeError("generator didn't stop after throw()")
        finally:
            self.gen.close()


class _AsyncGeneratorContextManager(
        _GeneratorBase, AbstractAsyncContextManager, AsyncContextDecorator):
    """What asynccontextmanager's functions answer."""

    _stop = (StopIteration, StopAsyncIteration)

    async def __aenter__(self):
        self._forget()
        try:
            return await anext(self.gen)
        except StopAsyncIteration:
            raise RuntimeError("generator didn't yield") from None

    async def __aexit__(self, typ, value, traceback):
        if typ is None:
            try:
                await anext(self.gen)
            except StopAsyncIteration:
                return False
            try:
                raise RuntimeError("generator didn't stop")
            finally:
                await self.gen.aclose()
        if value is None:
            value = typ()
        try:
            await self.gen.athrow(value)
        except StopAsyncIteration as exc:
            return exc is not value
        except BaseException as exc:
            if self._came_back(exc, value, traceback):
                return False
            raise
        try:
            raise RuntimeError("generator didn't stop after athrow()")
        finally:
            await self.gen.aclose()


def contextmanager(func):
    """Make a context manager of a generator function that yields once.

    What it yields is the with statement's value.  The code before the yield
    runs on the way in and the code after it on the way out; an exception
    from the body is raised at the yield."""
    @wraps(func)
    def helper(*args, **kwds):
        return _GeneratorContextManager(func, args, kwds)
    return helper


def asynccontextmanager(func):
    """Make an async context manager of an async generator function that
    yields once, as contextmanager does of a generator function."""
    @wraps(func)
    def helper(*args, **kwds):
        return _AsyncGeneratorContextManager(func, args, kwds)
    return helper


# --- small managers ---------------------------------------------------------

class closing(AbstractContextManager):
    "Calls thing.close() on the way out."

    def __init__(self, thing):
        self.thing = thing

    def __enter__(self):
        return self.thing

    def __exit__(self, *exc_info):
        self.thing.close()


class aclosing(AbstractAsyncContextManager):
    "Awaits thing.aclose() on the way out."

    def __init__(self, thing):
        self.thing = thing

    async def __aenter__(self):
        return self.thing

    async def __aexit__(self, *exc_info):
        await self.thing.aclose()


class _RedirectStream(AbstractContextManager):
    _stream = None

    def __init__(self, new_target):
        self._new_target = new_target
        # a list, so that one instance can be entered again inside itself
        self._old_targets = []

    def __enter__(self):
        self._old_targets.append(getattr(sys, self._stream))
        setattr(sys, self._stream, self._new_target)
        return self._new_target

    def __exit__(self, exctype, excinst, exctb):
        setattr(sys, self._stream, self._old_targets.pop())


class redirect_stdout(_RedirectStream):
    "Sends what is written to sys.stdout to another file."

    _stream = "stdout"


class redirect_stderr(_RedirectStream):
    "Sends what is written to sys.stderr to another file."

    _stream = "stderr"


class suppress(AbstractContextManager):
    """Ends the with statement quietly when its body raises one of the given
    exceptions; of an exception group, only the rest is raised."""

    def __init__(self, *exceptions):
        self._exceptions = exceptions

    def __enter__(self):
        pass

    def __exit__(self, exctype, excinst, exctb):
        if exctype is None:
            return None
        if issubclass(exctype, self._exceptions):
            return True
        group = getattr(builtins, 'BaseExceptionGroup', None)
        if group is not None and issubclass(exctype, group):
            rest = excinst.split(self._exceptions)[1]
            if rest is None:
                return True
            raise rest
        return False


class nullcontext(AbstractContextManager, AbstractAsyncContextManager):
    "Does nothing but answer enter_result, in a with or an async with."

    def __init__(self, enter_result=None):
        self.enter_result = enter_result

    def __enter__(self):
        return self.enter_result

    def __exit__(self, *excinfo):
        pass

    async def __aenter__(self):
        return self.enter_result

    async def __aexit__(self, *excinfo):
        pass


class chdir(AbstractContextManager):
    "Changes the working directory, and changes it back on the way out."

    def __init__(self, path):
        self.path = path
        self._old_cwd = []

    def __enter__(self):
        self._old_cwd.append(os.getcwd())
        os.chdir(self.path)

    def __exit__(self, *excinfo):
        os.chdir(self._old_cwd.pop())


# --- exit stacks ------------------------------------------------------------

def _method_of(cm, name, kind):
    # The protocol asks an object's class, not the object.
    cls = type(cm)
    try:
        return getattr(cls, name)
    except AttributeError:
        raise TypeError(
            f"'{cls.__module__}.{cls.__qualname__}' object does not support "
            f"the {kind} protocol") from None


def _link_context(new, old, outside):
    # NEW came from an exit method called while OUTSIDE was being handled.  In
    # nested with statements it would be OLD, what the exit method was told of
    # (or None, once suppressed), so the chain of contexts ends with that.
    link = new
    while (context := link.__context__) is not None and context is not old:
        if context is outside:
            link.__context__ = old
            return
        link = context


class _BaseExitStack:
    # _exit_callbacks holds (is_sync, callback), the last in first out.

    def __init__(self):
        self._exit_callbacks = []

    def _push(self, callback, is_sync=True):
        self._exit_callbacks.append((is_sync, callback))

    def pop_all(self):
        "Hand every callback to a new stack, leaving this one empty."
        new_stack = type(self)()
        new_stack._exit_callbacks = self._exit_callbacks
        self._exit_callbacks = []
        return new_stack

    def push(self, exit):
        """Add an object's __exit__ method, or a function called as one.

        Answers what it was given, so it can be a decorator."""
        try:
            method = type(exit).__exit__
        except AttributeError:
            self._push(exit)
        else:
            self._push(MethodType(method, exit))
        return exit

    def enter_context(self, cm):
        "Enter a context manager, to be left when the stack is."
        enter = _method_of(cm, '__enter__', 'context manager')
        leave = _method_of(cm, '__exit__', 'context manager')
        result = enter(cm)
        self._push(MethodType(leave, cm))
        return result

    def callback(*args, **kwds):
        """Add a function to call with these arguments; it is not told of an
        exception and can't suppress one."""
        # every keyword is the function's, self= and callback= among them
        self, callback, *args = args
        def leave(exc_type, exc, tb):
            callback(*args, **kwds)
        leave.__wrapped__ = callback
        self._push(leave)
        return callback


class _Unwinding:
    # What an exit stack keeps track of while its callbacks run: the exception
    # now on its way out, if any, and whether there is one to raise.

    def __init__(self, exc):
        self.received = exc is not None
        self.exc = exc
        self.outside = sys.exception()
        self.suppressed = False
        self.pending = False

    def details(self):
        exc = self.exc
        if exc is None:
            return None, None, None
        return type(exc), exc, exc.__traceback__

    def answered(self, answer):
        if answer:
            self.suppressed = True
            self.pending = False
            self.exc = None

    def raised(self, new):
        _link_context(new, self.exc, self.outside)
        self.pending = True
        self.exc = new

    def finish(self):
        if self.pending:
            exc = self.exc
            # raising sets the context afresh, and what was worked out is kept
            context = exc.__context__
            try:
                raise exc
            except BaseException:
                exc.__context__ = context
                raise
        return self.received and self.suppressed


class ExitStack(_BaseExitStack, AbstractContextManager):
    """A stack of things to do on the way out of one with statement, done as
    nested with statements would do them."""

    def __enter__(self):
        return self

    def __exit__(self, *exc_details):
        state = _Unwinding(exc_details[1])
        while self._exit_callbacks:
            _, leave = self._exit_callbacks.pop()
            try:
                state.answered(leave(*state.details()))
            except BaseException as new:
                state.raised(new)
        return state.finish()

    def close(self):
        "Run the callbacks now."
        self.__exit__(None, None, None)


class AsyncExitStack(_BaseExitStack, AbstractAsyncContextManager):
    """An ExitStack for async with, which also takes async context managers
    and coroutine functions."""

    def push_async_exit(self, exit):
        "Add an object's __aexit__ method, or a coroutine function."
        try:
            method = type(exit).__aexit__
        except AttributeError:
            self._push(exit, False)
        else:
            self._push(MethodType(method, exit), False)
        return exit

    async def enter_async_context(self, cm):
        "Enter an async context manager, to be left when the stack is."
        enter = _method_of(cm, '__aenter__', 'asynchronous context manager')
        leave = _method_of(cm, '__aexit__', 'asynchronous context manager')
        result = await enter(cm)
        self._push(MethodType(leave, cm), False)
        return result

    def push_async_callback(*args, **kwds):
        "Add a coroutine function to call with these arguments."
        self, callback, *args = args
        async def leave(exc_type, exc, tb):
            await callback(*args, **kwds)
        leave.__wrapped__ = callback
        self._push(leave, False)
        return callback

    async def __aenter__(self):
        return self

    async def __aexit__(self, *exc_details):
        state = _Unwinding(exc_details[1])
        while self._exit_callbacks:
            is_sync, leave = self._exit_callbacks.pop()
            try:
                answer = leave(*state.details())
                if not is_sync:
                    answer = await answer
                state.answered(answer)
            except BaseException as new:
                state.raised(new)
        return state.finish()

    async def aclose(self):
        "Run the callbacks now."
        await self.__aexit__(None, None, None)
