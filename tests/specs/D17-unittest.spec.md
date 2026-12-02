# unittest: test cases, suites and the text runner

`stdlib/unittest.py`. Each expected output is a python3.15 run of the same
program, its stdout: the runner writes its report to stderr, so a case that
checks the report runs it into a StringIO and prints the lines that hold no
timing and no traceback frames.

### a TestCase's fixtures, assertions, skips, expected failure and subtests, run by main()

```python
(python-run "import unittest, sys\n\nlog = []\n\nclass A(unittest.TestCase):\n    @classmethod\n    def setUpClass(cls):\n        print(\"setUpClass A\")\n    @classmethod\n    def tearDownClass(cls):\n        print(\"tearDownClass A\")\n    def setUp(self):\n        log.append(\"setUp \" + self._testMethodName)\n    def tearDown(self):\n        log.append(\"tearDown\")\n    def test_b_eq(self):\n        print(\"b runs\")\n        self.assertEqual(1 + 1, 2)\n        self.assertIn(3, [1, 2, 3])\n        self.assertIsNone(None)\n        self.assertAlmostEqual(0.1 + 0.2, 0.3)\n    def test_a_fail(self):\n        print(\"a runs\")\n        self.assertEqual([1, 2], [1, 3])\n    def test_c_error(self):\n        raise KeyError(\"k\")\n    @unittest.skip(\"not today\")\n    def test_d_skip(self):\n        print(\"never\")\n    @unittest.skipIf(True, \"cond\")\n    def test_e_skipif(self):\n        print(\"never\")\n    @unittest.expectedFailure\n    def test_f_xfail(self):\n        self.assertTrue(False)\n    def test_g_raises(self):\n        with self.assertRaises(ZeroDivisionError) as cm:\n            1 / 0\n        print(\"caught\", type(cm.exception).__name__)\n        self.assertRaises(ValueError, int, \"x\")\n        with self.assertRaisesRegex(ValueError, \"invalid\"):\n            int(\"y\")\n        try:\n            with self.assertRaises(KeyError):\n                pass\n        except AssertionError as e:\n            print(\"msg:\", e)\n    def test_h_subtest(self):\n        for i in range(3):\n            with self.subTest(i=i):\n                self.assertNotEqual(i, 1)\n    def test_i_skiptest(self):\n        self.skipTest(\"inside\")\n    def helper(self):\n        print(\"not a test\")\n\n@unittest.skip(\"whole class\")\nclass B(unittest.TestCase):\n    def test_x(self):\n        print(\"never\")\n\nclass C(unittest.TestCase):\n    def test_only(self):\n        self.assertIsInstance(b\"\", bytes)\n        self.assertCountEqual([1, 2, 2], [2, 1, 2])\n        self.assertGreater(2, 1)\n        self.assertTrue(True)\n\nprint(unittest.TestLoader().getTestCaseNames(A))\nr = unittest.TestResult()\nunittest.TestLoader().loadTestsFromTestCase(C).run(r)\nprint(r.testsRun, r.wasSuccessful(), len(r.failures))\nprint(log)\nlog.clear()\nif __name__ == \"__main__\":\n    try:\n        unittest.main()\n    except SystemExit as e:\n        print(\"exit\", e.code)\n    print(log)\n")
```
---
```output
['test_a_fail', 'test_b_eq', 'test_c_error', 'test_d_skip', 'test_e_skipif', 'test_f_xfail', 'test_g_raises', 'test_h_subtest', 'test_i_skiptest']
1 True 0
[]
setUpClass A
a runs
b runs
caught ZeroDivisionError
msg: KeyError not raised
tearDownClass A
exit 1
['setUp test_a_fail', 'tearDown', 'setUp test_b_eq', 'tearDown', 'setUp test_c_error', 'tearDown', 'setUp test_f_xfail', 'tearDown', 'setUp test_g_raises', 'tearDown', 'setUp test_h_subtest', 'tearDown', 'setUp test_i_skiptest', 'tearDown']
```

### the text runner's report: a mark a test, the failures, the count and the verdict

```python
(python-run "import unittest, io\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        self.assertEqual(\"ab\".upper(), \"AB\")\n    def test_fail(self):\n        self.assertTrue(0, \"zero is false\")\n    def test_err(self):\n        {}[\"k\"]\n    @unittest.skipUnless(False, \"never\")\n    def test_skip(self):\n        pass\n\nclass Empty(unittest.TestCase):\n    pass\n\ndef report(suite):\n    out = io.StringIO()\n    r = unittest.TextTestRunner(stream=out).run(suite)\n    lines = out.getvalue().split(\"\\n\")\n    print(lines[0])\n    for line in lines:\n        if line.startswith((\"ERROR:\", \"FAIL:\", \"AssertionError\", \"KeyError\", \"FAILED\", \"OK\")):\n            print(line)\n        elif line.startswith(\"Ran \"):\n            print(line.split(\" in \")[0])\n    return r\n\nr = report(unittest.TestLoader().loadTestsFromTestCase(T))\nprint(r.testsRun, len(r.failures), len(r.errors), r.skipped[0][1], r.wasSuccessful())\nr = report(unittest.TestSuite([T(\"test_ok\"), T(\"test_skip\")]))\nprint(r.wasSuccessful(), unittest.TestLoader().loadTestsFromTestCase(Empty).countTestCases())\nprint(T(\"test_ok\").id(), repr(T(\"test_ok\")))\ntry:\n    T(\"nope\")\nexcept ValueError:\n    print(\"ValueError\")\n")
```
---
```output
EF.s
ERROR: test_err (__main__.T.test_err)
KeyError: 'k'
FAIL: test_fail (__main__.T.test_fail)
AssertionError: 0 is not true : zero is false
Ran 4 tests
FAILED (failures=1, errors=1, skipped=1)
4 1 1 never False
.s
Ran 2 tests
OK (skipped=1)
True 0
__main__.T.test_ok <__main__.T testMethod=test_ok>
ValueError
```

### SystemExit carries its code, and main() exits 0 when the tests pass and 5 when there are none

```python
(python-run "import sys, unittest\nfor args in [(), (2,), (\"bye\",), (None,)]:\n    try:\n        sys.exit(*args)\n    except SystemExit as e:\n        print(repr(e.code))\nprint(SystemExit(3).code, SystemExit().code, SystemExit(1, 2).code)\n\nclass P(unittest.TestCase):\n    def test_a(self):\n        print(\"in test_a\")\n\nclass N(unittest.TestCase):\n    pass\n\nfor module_tests in (P, N):\n    class M:\n        pass\n    m = M()\n    setattr(m, module_tests.__name__, module_tests)\n    try:\n        unittest.main(module=m, exit=True)\n    except SystemExit as e:\n        print(\"main exit\", e.code)\nprog = unittest.main(module=m, exit=False)\nprint(prog.result.testsRun)\n")
```
---
```output
None
2
'bye'
None
3 None (1, 2)
in test_a
main exit 0
main exit 5
0
```
