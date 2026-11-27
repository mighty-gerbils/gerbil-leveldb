#!/usr/bin/env gxi
;;; -*- Gerbil -*-
;;; Runner for leveldb unit tests
;;; Usage: GERBIL_LOADPATH=.gerbil/lib gxi test/run-unit-test.ss

(import :std/test/base
        :clan/db/leveldb-test)

(def (main . args)
  (def suite (TestModule "leveldb" [leveldb-test] [] test-setup! test-cleanup!))
  (def harness (TestHarness "LevelDB" (TestConfig verbosity: 1 capture-output?: #f) [suite]))
  (exit (if (test-result-ok? (test-run! harness)) 0 1)))
