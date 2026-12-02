"""unittest -- test cases, suites, a text runner and main(), after CPython's.

x-python's own, one module where CPython has a package, written to CPython's
interface for what a test file uses: TestCase with setUp/tearDown,
setUpClass/tearDownClass, the assert* methods, assertRaises and its kin as a
context manager or a call, subTest, skipTest and addCleanup; the skip,
skipIf, skipUnless and expectedFailure decorators; TestSuite, TestLoader,
TestResult, TextTestRunner and main().  main() runs the TestCase classes of
the module it is called from (__main__ by default), each class's test_*
methods in name order, writes the report to stderr as CPython does -- a dot,
s, x, F or E a test, then its failures, the count and OK or FAILED -- and
exits with 0 when every test passed, 1 when one did not and 5 when there
were none to run.

Divergences: no test discovery from the file system (discover() and the
command line's test names are not here), no -v/-b/-f/-k options, and no mock
or async test cases.  A failed assertEqual of two lists or strings says only
that they differ, without CPython's line-by-line diff.  A failure's traceback
is what traceback prints here, and it keeps this module's own frames: CPython
leaves them out by a frame's globals, which tracebacks here do not carry.
With no clock to read, a run reports taking 0.000s.

@author [Jon Ruttan](jonruttan@gmail.com)
@copyright 2026 Jon Ruttan
@license MIT No Attribution (MIT-0)
"""

import sys
import traceback

try:
    from time import perf_counter as _clock
except ImportError:
    # no clock here yet: a run reports taking no time
    def _clock():
        return 0.0

__unittest = True

__all__ = ['TestCase', 'TestSuite', 'TestLoader', 'TestResult',
           'TextTestRunner', 'TextTestResult', 'SkipTest', 'main',
           'skip', 'skipIf', 'skipUnless', 'expectedFailure',
           'defaultTestLoader']


def _modname(cls):
    # the module a class was defined in, as its test ids name it; a class
    # here does not carry __module__ yet, and a test file is its __main__
    return getattr(cls, '__module__', None) or '__main__'


class SkipTest(Exception):
    """Raise to skip the test running: its message is the reason."""


# ---- decorators ---------------------------------------------------------

def skip(reason):
    """Skip the decorated test or TestCase class, for REASON."""
    def decorator(item):
        if isinstance(item, type) and issubclass(item, TestCase):
            item.__unittest_skip__ = True
            item.__unittest_skip_why__ = reason
            return item
        def skip_wrapper(*args, **kwargs):
            raise SkipTest(reason)
        skip_wrapper.__name__ = getattr(item, '__name__', 'skip_wrapper')
        skip_wrapper.__unittest_skip__ = True
        skip_wrapper.__unittest_skip_why__ = reason
        return skip_wrapper
    if isinstance(reason, type) or callable(reason) and not isinstance(reason, str):
        # @skip used without a reason
        item, reason = reason, ''
        return decorator(item)
    return decorator


def _id(obj):
    return obj


def skipIf(condition, reason):
    """Skip the decorated test when CONDITION is true."""
    if condition:
        return skip(reason)
    return _id


def skipUnless(condition, reason):
    """Skip the decorated test unless CONDITION is true."""
    if not condition:
        return skip(reason)
    return _id


def expectedFailure(test_item):
    """Mark the decorated test as one expected to fail."""
    test_item.__unittest_expecting_failure__ = True
    return test_item


# ---- assertRaises and its kin -------------------------------------------

class _AssertRaisesContext:
    def __init__(self, expected, test_case, regex=None):
        self.expected = expected
        self.test_case = test_case
        self.expected_regex = regex
        self.exception = None

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, tb):
        name = getattr(self.expected, '__name__', str(self.expected))
        if exc_type is None:
            raise self.test_case.failureException("%s not raised" % name)
        if not issubclass(exc_type, self.expected):
            return False
        self.exception = exc_value
        if self.expected_regex is not None:
            import re
            pattern = self.expected_regex
            if isinstance(pattern, str):
                pattern = re.compile(pattern)
            if not pattern.search(str(exc_value)):
                raise self.test_case.failureException(
                    '"%s" does not match "%s"' % (pattern.pattern, str(exc_value)))
        return True

    def handle(self, args, kwargs):
        if not args:
            return self
        callable_obj, args = args[0], args[1:]
        with self:
            callable_obj(*args, **kwargs)


class _AssertWarnsContext:
    # x-python has no warnings machinery for a test to watch: the block is
    # run and passes when it raises nothing
    def __init__(self, expected, test_case):
        self.expected = expected
        self.test_case = test_case

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, tb):
        return False

    def handle(self, args, kwargs):
        if not args:
            return self
        with self:
            args[0](*args[1:], **kwargs)


class _SubTest:
    def __init__(self, test_case, msg, params):
        self.test_case = test_case
        self._message = msg
        self.params = params
        self.failureException = test_case.failureException

    def _subDescription(self):
        parts = []
        if self._message is not None:
            parts.append("[%s]" % (self._message,))
        if self.params:
            parts.append("(%s)" % ", ".join(
                "%s=%r" % (k, v) for k, v in self.params.items()))
        return " ".join(parts) or "(<subtest>)"

    def id(self):
        return "%s %s" % (self.test_case.id(), self._subDescription())

    def shortDescription(self):
        return self.test_case.shortDescription()

    def __str__(self):
        return "%s %s" % (self.test_case, self._subDescription())


class _SubTestContext:
    def __init__(self, test_case, msg, params):
        self.test_case = test_case
        self.msg = msg
        self.params = params

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc_value, tb):
        if exc_type is None:
            return False
        if issubclass(exc_type, SkipTest):
            return False
        result = self.test_case._result
        if result is None:
            return False
        sub = _SubTest(self.test_case, self.msg, self.params)
        if issubclass(exc_type, self.test_case.failureException):
            result.addFailure(sub, (exc_type, exc_value, tb))
        elif issubclass(exc_type, Exception):
            result.addError(sub, (exc_type, exc_value, tb))
        else:
            return False
        self.test_case._subtest_failed = True
        return True


# ---- TestCase -----------------------------------------------------------

class TestCase:
    """A test: each test_* method of a subclass is one."""

    failureException = AssertionError
    longMessage = True
    maxDiff = 80 * 8

    def __init__(self, methodName='runTest'):
        self._testMethodName = methodName
        self._cleanups = []
        self._result = None
        self._subtest_failed = False
        if methodName != 'runTest' and not hasattr(self, methodName):
            raise ValueError("no such test method in %s: %s"
                             % (self.__class__, methodName))
        meth = getattr(self, methodName, None)
        self._testMethodDoc = getattr(meth, '__doc__', None)

    # fixtures
    def setUp(self):
        pass

    def tearDown(self):
        pass

    @classmethod
    def setUpClass(cls):
        pass

    @classmethod
    def tearDownClass(cls):
        pass

    def addCleanup(self, function, *args, **kwargs):
        self._cleanups.append((function, args, kwargs))

    def doCleanups(self):
        ok = True
        while self._cleanups:
            function, args, kwargs = self._cleanups.pop()
            try:
                function(*args, **kwargs)
            except Exception:
                ok = False
                if self._result is not None:
                    self._result.addError(self, sys.exc_info())
        return ok

    # names
    def id(self):
        return "%s.%s.%s" % (_modname(self.__class__),
                             self.__class__.__name__, self._testMethodName)

    def shortDescription(self):
        doc = self._testMethodDoc
        if not doc:
            return None
        return doc.strip().split("\n")[0].strip()

    def __str__(self):
        return "%s (%s.%s.%s)" % (self._testMethodName,
                                  _modname(self.__class__),
                                  self.__class__.__name__,
                                  self._testMethodName)

    def __repr__(self):
        return "<%s.%s testMethod=%s>" % (_modname(self.__class__),
                                          self.__class__.__name__,
                                          self._testMethodName)

    def __eq__(self, other):
        if type(self) is not type(other):
            return NotImplemented
        return self._testMethodName == other._testMethodName

    def __hash__(self):
        return hash((type(self), self._testMethodName))

    def countTestCases(self):
        return 1

    def defaultTestResult(self):
        return TestResult()

    # running
    def skipTest(self, reason):
        raise SkipTest(reason)

    def subTest(self, msg=None, **params):
        return _SubTestContext(self, msg, params)

    def __call__(self, *args, **kwds):
        return self.run(*args, **kwds)

    def run(self, result=None):
        if result is None:
            result = self.defaultTestResult()
        self._result = result
        self._subtest_failed = False
        result.startTest(self)
        try:
            method = getattr(self, self._testMethodName)
            cls = self.__class__
            if getattr(cls, '__unittest_skip__', False) or \
                    getattr(method, '__unittest_skip__', False):
                why = getattr(cls, '__unittest_skip_why__', '') or \
                    getattr(method, '__unittest_skip_why__', '')
                result.addSkip(self, why)
                return result
            expecting = getattr(method, '__unittest_expecting_failure__', False) \
                or getattr(self, '__unittest_expecting_failure__', False)
            outcome = self._run_phases(result, method, expecting)
            if outcome == 'ok':
                if expecting:
                    if self._subtest_failed:
                        pass
                    else:
                        result.addUnexpectedSuccess(self)
                elif not self._subtest_failed:
                    result.addSuccess(self)
            return result
        finally:
            result.stopTest(self)
            self._result = None

    def _run_phases(self, result, method, expecting):
        # 'ok' when the test and its tearDown ran clean, else what was told
        try:
            self.setUp()
        except SkipTest as e:
            result.addSkip(self, str(e))
            self.doCleanups()
            return 'skip'
        except Exception:
            result.addError(self, sys.exc_info())
            self.doCleanups()
            return 'error'
        outcome = 'ok'
        try:
            method()
        except SkipTest as e:
            result.addSkip(self, str(e))
            outcome = 'skip'
        except self.failureException:
            if expecting:
                result.addExpectedFailure(self, sys.exc_info())
            else:
                result.addFailure(self, sys.exc_info())
            outcome = 'fail'
        except Exception:
            if expecting:
                result.addExpectedFailure(self, sys.exc_info())
            else:
                result.addError(self, sys.exc_info())
            outcome = 'error'
        else:
            if expecting and self._subtest_failed:
                # a subtest's failure is the failure the test expected
                outcome = 'expected'
        try:
            self.tearDown()
        except Exception:
            result.addError(self, sys.exc_info())
            outcome = 'error'
        if not self.doCleanups():
            outcome = 'error'
        return outcome

    def debug(self):
        self.setUp()
        getattr(self, self._testMethodName)()
        self.tearDown()
        while self._cleanups:
            function, args, kwargs = self._cleanups.pop()
            function(*args, **kwargs)

    # assertions
    def _formatMessage(self, msg, standardMsg):
        if msg is None:
            return standardMsg
        if not self.longMessage:
            return msg
        return '%s : %s' % (standardMsg, msg)

    def fail(self, msg=None):
        raise self.failureException(msg)

    def assertTrue(self, expr, msg=None):
        if not expr:
            self.fail(self._formatMessage(msg, "%r is not true" % (expr,)))

    def assertFalse(self, expr, msg=None):
        if expr:
            self.fail(self._formatMessage(msg, "%r is not false" % (expr,)))

    def assertEqual(self, first, second, msg=None):
        if not first == second:
            self.fail(self._formatMessage(msg, "%r != %r" % (first, second)))

    def assertNotEqual(self, first, second, msg=None):
        if not first != second:
            self.fail(self._formatMessage(msg, "%r == %r" % (first, second)))

    def assertAlmostEqual(self, first, second, places=None, msg=None, delta=None):
        if first == second:
            return
        if delta is not None and places is not None:
            raise TypeError("specify delta or places not both")
        diff = abs(first - second)
        if delta is not None:
            if diff <= delta:
                return
            standard = "%r != %r within %r delta (%r difference)" % (
                first, second, delta, diff)
        else:
            if places is None:
                places = 7
            if round(diff, places) == 0:
                return
            standard = "%r != %r within %r places (%r difference)" % (
                first, second, places, diff)
        self.fail(self._formatMessage(msg, standard))

    def assertNotAlmostEqual(self, first, second, places=None, msg=None, delta=None):
        if delta is not None and places is not None:
            raise TypeError("specify delta or places not both")
        diff = abs(first - second)
        if delta is not None:
            if not first == second and diff > delta:
                return
            standard = "%r == %r within %r delta (%r difference)" % (
                first, second, delta, diff)
        else:
            if places is None:
                places = 7
            if not first == second and round(diff, places) != 0:
                return
            standard = "%r == %r within %r places" % (first, second, places)
        self.fail(self._formatMessage(msg, standard))

    def assertIs(self, expr1, expr2, msg=None):
        if expr1 is not expr2:
            self.fail(self._formatMessage(msg, "%r is not %r" % (expr1, expr2)))

    def assertIsNot(self, expr1, expr2, msg=None):
        if expr1 is expr2:
            self.fail(self._formatMessage(msg, "unexpectedly identical: %r" % (expr1,)))

    def assertIsNone(self, obj, msg=None):
        if obj is not None:
            self.fail(self._formatMessage(msg, "%r is not None" % (obj,)))

    def assertIsNotNone(self, obj, msg=None):
        if obj is None:
            self.fail(self._formatMessage(msg, "unexpectedly None"))

    def assertIn(self, member, container, msg=None):
        if member not in container:
            self.fail(self._formatMessage(msg, "%r not found in %r" % (member, container)))

    def assertNotIn(self, member, container, msg=None):
        if member in container:
            self.fail(self._formatMessage(
                msg, "%r unexpectedly found in %r" % (member, container)))

    def assertIsInstance(self, obj, cls, msg=None):
        if not isinstance(obj, cls):
            self.fail(self._formatMessage(
                msg, "%r is not an instance of %r" % (obj, cls)))

    def assertNotIsInstance(self, obj, cls, msg=None):
        if isinstance(obj, cls):
            self.fail(self._formatMessage(msg, "%r is an instance of %r" % (obj, cls)))

    def assertGreater(self, a, b, msg=None):
        if not a > b:
            self.fail(self._formatMessage(msg, "%r not greater than %r" % (a, b)))

    def assertGreaterEqual(self, a, b, msg=None):
        if not a >= b:
            self.fail(self._formatMessage(
                msg, "%r not greater than or equal to %r" % (a, b)))

    def assertLess(self, a, b, msg=None):
        if not a < b:
            self.fail(self._formatMessage(msg, "%r not less than %r" % (a, b)))

    def assertLessEqual(self, a, b, msg=None):
        if not a <= b:
            self.fail(self._formatMessage(msg, "%r not less than or equal to %r" % (a, b)))

    def assertCountEqual(self, first, second, msg=None):
        a, b = list(first), list(second)
        for x in list(a):
            if x in b:
                a.remove(x)
                b.remove(x)
        if a or b:
            self.fail(self._formatMessage(
                msg, "Element counts were not equal: %r, %r" % (a, b)))

    def assertSequenceEqual(self, seq1, seq2, msg=None, seq_type=None):
        if seq_type is not None and not isinstance(seq1, seq_type):
            self.fail(self._formatMessage(
                msg, "First sequence is not a %s: %r" % (seq_type.__name__, seq1)))
        if seq_type is not None and not isinstance(seq2, seq_type):
            self.fail(self._formatMessage(
                msg, "Second sequence is not a %s: %r" % (seq_type.__name__, seq2)))
        if list(seq1) != list(seq2):
            self.fail(self._formatMessage(msg, "%r != %r" % (seq1, seq2)))

    def assertListEqual(self, list1, list2, msg=None):
        self.assertSequenceEqual(list1, list2, msg, seq_type=list)

    def assertTupleEqual(self, tuple1, tuple2, msg=None):
        self.assertSequenceEqual(tuple1, tuple2, msg, seq_type=tuple)

    def assertSetEqual(self, set1, set2, msg=None):
        if set1 != set2:
            self.fail(self._formatMessage(msg, "%r != %r" % (set1, set2)))

    def assertDictEqual(self, d1, d2, msg=None):
        if d1 != d2:
            self.fail(self._formatMessage(msg, "%r != %r" % (d1, d2)))

    def assertMultiLineEqual(self, first, second, msg=None):
        self.assertEqual(first, second, msg)

    def assertRegex(self, text, expected_regex, msg=None):
        import re
        if isinstance(expected_regex, str):
            expected_regex = re.compile(expected_regex)
        if not expected_regex.search(text):
            self.fail(self._formatMessage(msg, "Regex didn't match: %r not found in %r"
                                          % (expected_regex.pattern, text)))

    def assertNotRegex(self, text, unexpected_regex, msg=None):
        import re
        if isinstance(unexpected_regex, str):
            unexpected_regex = re.compile(unexpected_regex)
        m = unexpected_regex.search(text)
        if m:
            self.fail(self._formatMessage(msg, "Regex matched: %r matches %r in %r"
                                          % (m.group(0), unexpected_regex.pattern, text)))

    def assertRaises(self, expected_exception, *args, **kwargs):
        return _AssertRaisesContext(expected_exception, self).handle(args, kwargs)

    def assertRaisesRegex(self, expected_exception, expected_regex, *args, **kwargs):
        return _AssertRaisesContext(expected_exception, self,
                                    expected_regex).handle(args, kwargs)

    def assertWarns(self, expected_warning, *args, **kwargs):
        return _AssertWarnsContext(expected_warning, self).handle(args, kwargs)

    def assertWarnsRegex(self, expected_warning, expected_regex, *args, **kwargs):
        return _AssertWarnsContext(expected_warning, self).handle(args, kwargs)


class FunctionTestCase(TestCase):
    """A test made of a plain function, with optional setUp and tearDown."""

    def __init__(self, testFunc, setUp=None, tearDown=None, description=None):
        self._setUpFunc = setUp
        self._tearDownFunc = tearDown
        self._testFunc = testFunc
        self._description = description
        TestCase.__init__(self, 'runTest')

    def setUp(self):
        if self._setUpFunc is not None:
            self._setUpFunc()

    def tearDown(self):
        if self._tearDownFunc is not None:
            self._tearDownFunc()

    def runTest(self):
        self._testFunc()

    def id(self):
        return self._testFunc.__name__

    def __str__(self):
        return "%s (%s)" % (self.__class__.__name__, self._testFunc.__name__)

    def shortDescription(self):
        if self._description is not None:
            return self._description
        doc = self._testFunc.__doc__
        return doc and doc.split("\n")[0].strip() or None


# ---- suites and loading -------------------------------------------------

class TestSuite:
    """Tests run in the order they were added; a class's setUpClass and
    tearDownClass run around its tests."""

    def __init__(self, tests=()):
        self._tests = []
        self.addTests(tests)

    def __iter__(self):
        return iter(self._tests)

    def __repr__(self):
        return "<%s tests=%r>" % (self.__class__.__name__, list(self))

    def countTestCases(self):
        return sum(t.countTestCases() for t in self._tests)

    def addTest(self, test):
        self._tests.append(test)

    def addTests(self, tests):
        if isinstance(tests, str):
            raise TypeError("tests must be an iterable of tests, not a string")
        for test in tests:
            self.addTest(test)

    def __call__(self, *args, **kwds):
        return self.run(*args, **kwds)

    def _flat(self, out):
        for t in self._tests:
            if isinstance(t, TestSuite):
                t._flat(out)
            else:
                out.append(t)
        return out

    def run(self, result):
        current = None
        failed_classes = []
        for test in self._flat([]):
            if result.shouldStop:
                break
            cls = test.__class__
            if cls is not current:
                if current is not None and current not in failed_classes:
                    _class_teardown(current, result)
                current = cls
                if not _class_setup(cls, result):
                    failed_classes.append(cls)
            if cls in failed_classes:
                continue
            test(result)
        if current is not None and current not in failed_classes:
            _class_teardown(current, result)
        return result

    def debug(self):
        for test in self._flat([]):
            test.debug()


class _ErrorHolder:
    # stands in for a test in a result when a class fixture fails
    def __init__(self, description):
        self.description = description

    def id(self):
        return self.description

    def shortDescription(self):
        return None

    def __str__(self):
        return self.description

    def countTestCases(self):
        return 0


def _class_setup(cls, result):
    if getattr(cls, '__unittest_skip__', False):
        return True
    try:
        cls.setUpClass()
        return True
    except SkipTest as e:
        cls.__unittest_skip__ = True
        cls.__unittest_skip_why__ = str(e)
        return True
    except Exception:
        result.addError(_ErrorHolder("setUpClass (%s.%s)" % (_modname(cls), cls.__name__)),
                        sys.exc_info())
        return False


def _class_teardown(cls, result):
    if getattr(cls, '__unittest_skip__', False):
        return
    try:
        cls.tearDownClass()
    except Exception:
        result.addError(_ErrorHolder("tearDownClass (%s.%s)" % (_modname(cls), cls.__name__)),
                        sys.exc_info())


class TestLoader:
    """Makes suites of tests: from a TestCase class, a module or names."""

    testMethodPrefix = 'test'
    sortTestMethodsUsing = None
    suiteClass = TestSuite

    def __init__(self):
        self.errors = []

    def getTestCaseNames(self, testCaseClass):
        names = []
        for name in dir(testCaseClass):
            if not name.startswith(self.testMethodPrefix):
                continue
            if callable(getattr(testCaseClass, name)):
                names.append(name)
        cmp = getattr(self, 'sortTestMethodsUsing', None)
        if cmp is None:
            names.sort()
        else:
            from functools import cmp_to_key
            names.sort(key=cmp_to_key(cmp))
        return names

    def loadTestsFromTestCase(self, testCaseClass):
        if issubclass(testCaseClass, TestSuite):
            raise TypeError("Test cases should not be derived from TestSuite.")
        names = self.getTestCaseNames(testCaseClass)
        if not names and hasattr(testCaseClass, 'runTest'):
            names = ['runTest']
        return self.suiteClass([testCaseClass(n) for n in names])

    def loadTestsFromModule(self, module, pattern=None):
        tests = []
        for name in dir(module):
            obj = getattr(module, name)
            if isinstance(obj, type) and issubclass(obj, TestCase) \
                    and obj is not TestCase and obj is not FunctionTestCase:
                tests.append(self.loadTestsFromTestCase(obj))
        load_tests = getattr(module, 'load_tests', None)
        suite = self.suiteClass(tests)
        if load_tests is not None:
            return load_tests(self, suite, pattern)
        return suite

    def loadTestsFromName(self, name, module=None):
        parts = name.split('.')
        if module is None:
            obj = __import__(parts[0])
            parts = parts[1:]
        else:
            obj = module
        parent = None
        for part in parts:
            parent, obj = obj, getattr(obj, part)
        if isinstance(obj, type(sys)):
            return self.loadTestsFromModule(obj)
        if isinstance(obj, type) and issubclass(obj, TestCase):
            return self.loadTestsFromTestCase(obj)
        if isinstance(parent, type) and issubclass(parent, TestCase):
            return self.suiteClass([parent(parts[-1])])
        if isinstance(obj, (TestSuite, TestCase)):
            return obj
        if callable(obj):
            test = obj()
            if isinstance(test, (TestSuite, TestCase)):
                return test
        raise TypeError("don't know how to make test from: %s" % (obj,))

    def loadTestsFromNames(self, names, module=None):
        return self.suiteClass([self.loadTestsFromName(n, module) for n in names])


defaultTestLoader = TestLoader()


# ---- results and the runner ---------------------------------------------

def _in_unittest(tb):
    try:
        return '__unittest' in tb.tb_frame.f_globals
    except AttributeError:
        return False


def _test_frames(tb):
    # the traceback from the test's own frames on: this module's frames, the
    # runner's above the test and an assert's below it, are left out, as
    # CPython leaves out every frame of a module that sets __unittest
    while tb is not None and _in_unittest(tb):
        tb = tb.tb_next
    if tb is None:
        return None
    last = tb
    n = tb.tb_next
    while n is not None and not _in_unittest(n):
        last = n
        n = n.tb_next
    if n is not None:
        try:
            last.tb_next = None
        except (AttributeError, TypeError):
            pass
    return tb


class TestResult:
    """What a run found: lists of (test, traceback text) for failures and
    errors, (test, reason) for skips."""

    def __init__(self, stream=None, descriptions=None, verbosity=None):
        self.failures = []
        self.errors = []
        self.testsRun = 0
        self.skipped = []
        self.expectedFailures = []
        self.unexpectedSuccesses = []
        self.collectedDurations = []
        self.shouldStop = False
        self.buffer = False
        self.failfast = False

    def startTest(self, test):
        self.testsRun += 1

    def stopTest(self, test):
        pass

    def startTestRun(self):
        pass

    def stopTestRun(self):
        pass

    def _exc_info_to_string(self, err, test):
        exctype, value, tb = err
        return "".join(traceback.format_exception(exctype, value, _test_frames(tb)))

    def addError(self, test, err):
        self.errors.append((test, self._exc_info_to_string(err, test)))

    def addFailure(self, test, err):
        self.failures.append((test, self._exc_info_to_string(err, test)))

    def addSuccess(self, test):
        pass

    def addSkip(self, test, reason):
        self.skipped.append((test, reason))

    def addExpectedFailure(self, test, err):
        self.expectedFailures.append((test, self._exc_info_to_string(err, test)))

    def addUnexpectedSuccess(self, test):
        self.unexpectedSuccesses.append(test)

    def addSubTest(self, test, subtest, err):
        if err is not None:
            if issubclass(err[0], test.failureException):
                self.addFailure(subtest, err)
            else:
                self.addError(subtest, err)

    def addDuration(self, test, elapsed):
        self.collectedDurations.append((str(test), elapsed))

    def wasSuccessful(self):
        return len(self.failures) == len(self.errors) == 0 and \
            not self.unexpectedSuccesses

    def stop(self):
        self.shouldStop = True

    def __repr__(self):
        return "<%s.%s run=%i errors=%i failures=%i>" % (
            _modname(self.__class__), self.__class__.__name__,
            self.testsRun, len(self.errors), len(self.failures))


class _WritelnDecorator:
    def __init__(self, stream):
        self.stream = stream

    def __getattr__(self, attr):
        return getattr(self.stream, attr)

    def writeln(self, arg=None):
        if arg:
            self.stream.write(arg)
        self.stream.write('\n')


class TextTestResult(TestResult):
    """A TestResult that writes a mark a test (verbosity 1) or a line a test
    (verbosity 2) to its stream, then the failures."""

    separator1 = '=' * 70
    separator2 = '-' * 70

    def __init__(self, stream, descriptions, verbosity):
        TestResult.__init__(self, stream, descriptions, verbosity)
        self.stream = stream
        self.showAll = verbosity > 1
        self.dots = verbosity == 1
        self.descriptions = descriptions

    def getDescription(self, test):
        doc = test.shortDescription()
        if self.descriptions and doc:
            return '\n'.join((str(test), doc))
        return str(test)

    def startTest(self, test):
        TestResult.startTest(self, test)
        if self.showAll:
            self.stream.write(self.getDescription(test))
            self.stream.write(" ... ")
            self.stream.flush()

    def _report(self, long, short):
        if self.showAll:
            self.stream.writeln(long)
        elif self.dots:
            self.stream.write(short)
        self.stream.flush()

    def addSuccess(self, test):
        TestResult.addSuccess(self, test)
        self._report("ok", '.')

    def addError(self, test, err):
        TestResult.addError(self, test, err)
        self._report("ERROR", 'E')

    def addFailure(self, test, err):
        TestResult.addFailure(self, test, err)
        self._report("FAIL", 'F')

    def addSkip(self, test, reason):
        TestResult.addSkip(self, test, reason)
        self._report("skipped %r" % (reason,), 's')

    def addExpectedFailure(self, test, err):
        TestResult.addExpectedFailure(self, test, err)
        self._report("expected failure", 'x')

    def addUnexpectedSuccess(self, test):
        TestResult.addUnexpectedSuccess(self, test)
        self._report("unexpected success", 'u')

    def printErrors(self):
        if self.dots or self.showAll:
            self.stream.writeln()
            self.stream.flush()
        self.printErrorList('ERROR', self.errors)
        self.printErrorList('FAIL', self.failures)
        for test in self.unexpectedSuccesses:
            self.stream.writeln(self.separator1)
            self.stream.writeln("UNEXPECTED SUCCESS: %s" % self.getDescription(test))
        self.stream.flush()

    def printErrorList(self, flavour, errors):
        for test, err in errors:
            self.stream.writeln(self.separator1)
            self.stream.writeln("%s: %s" % (flavour, self.getDescription(test)))
            self.stream.writeln(self.separator2)
            self.stream.writeln("%s" % err)
            self.stream.flush()


class TextTestRunner:
    """Runs a test or suite into a TextTestResult and writes the summary."""

    resultclass = TextTestResult

    def __init__(self, stream=None, descriptions=True, verbosity=1,
                 failfast=False, buffer=False, resultclass=None, warnings=None,
                 tb_locals=False, durations=None):
        if stream is None:
            stream = sys.stderr
        self.stream = _WritelnDecorator(stream)
        self.descriptions = descriptions
        self.verbosity = verbosity
        self.failfast = failfast
        self.buffer = buffer
        if resultclass is not None:
            self.resultclass = resultclass

    def _makeResult(self):
        return self.resultclass(self.stream, self.descriptions, self.verbosity)

    def run(self, test):
        result = self._makeResult()
        result.failfast = self.failfast
        result.buffer = self.buffer
        start = _clock()
        result.startTestRun()
        try:
            test(result)
        finally:
            result.stopTestRun()
        taken = _clock() - start
        result.printErrors()
        self.stream.writeln(result.separator2)
        run = result.testsRun
        self.stream.writeln("Ran %d test%s in %.3fs" % (run, run != 1 and "s" or "", taken))
        self.stream.writeln()
        infos = []
        if not result.wasSuccessful():
            self.stream.write("FAILED")
            if result.failures:
                infos.append("failures=%d" % len(result.failures))
            if result.errors:
                infos.append("errors=%d" % len(result.errors))
        elif run == 0 and not result.skipped:
            self.stream.write("NO TESTS RAN")
        else:
            self.stream.write("OK")
        if result.skipped:
            infos.append("skipped=%d" % len(result.skipped))
        if result.expectedFailures:
            infos.append("expected failures=%d" % len(result.expectedFailures))
        if result.unexpectedSuccesses:
            infos.append("unexpected successes=%d" % len(result.unexpectedSuccesses))
        if infos:
            self.stream.writeln(" (%s)" % (", ".join(infos),))
        else:
            self.stream.write("\n")
        self.stream.flush()
        return result


# ---- main ---------------------------------------------------------------

class TestProgram:
    """Run the tests of a module and exit with whether they passed."""

    def __init__(self, module='__main__', defaultTest=None, argv=None,
                 testRunner=None, testLoader=defaultTestLoader, exit=True,
                 verbosity=1, failfast=None, catchbreak=None, buffer=None,
                 warnings=None, tb_locals=False, durations=None):
        if isinstance(module, str):
            self.module = sys.modules[module]
        else:
            self.module = module
        self.exit = exit
        self.verbosity = verbosity
        self.failfast = failfast or False
        self.buffer = buffer or False
        self.testRunner = testRunner
        self.testLoader = testLoader
        if defaultTest is None:
            self.test = testLoader.loadTestsFromModule(self.module)
        elif isinstance(defaultTest, str):
            self.test = testLoader.loadTestsFromNames([defaultTest], self.module)
        else:
            self.test = testLoader.loadTestsFromNames(list(defaultTest), self.module)
        self.runTests()

    def runTests(self):
        runner = self.testRunner
        if runner is None:
            runner = TextTestRunner
        if isinstance(runner, type):
            runner = runner(verbosity=self.verbosity, failfast=self.failfast,
                            buffer=self.buffer)
        self.result = runner.run(self.test)
        if self.exit:
            r = self.result
            if r.testsRun == 0 and not r.skipped:
                sys.exit(5)
            sys.exit(0 if r.wasSuccessful() else 1)


main = TestProgram
