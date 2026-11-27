#!/usr/bin/env gxi

(import :std/build-script :std/make :std/misc/process :std/string/misc :std/source)

(def (homebrew-prefix pkg)
  (try
    (string-trim-eol (run-process ["brew" "--prefix" pkg] coprocess: read-line))
    (catch _ #f)))

(def brew-prefix (delay (homebrew-prefix "leveldb")))

(def leveldb-cc-options
  (try (pkg-config-cflags "leveldb")
    (catch _
      ((env-cppflags)
       (if (force brew-prefix) (string-append "-I" (force brew-prefix) "/include") "")))))

(def leveldb-ld-options
  (try (pkg-config-libs "leveldb")
    (catch _
      ((env-ldflags)
       (if (force brew-prefix)
         (string-append "-L" (force brew-prefix) "/lib -lleveldb")
         "-lleveldb")))))

(defbuild-script
  `((gsc: "db/_leveldb"
                "-cc-options" ,leveldb-cc-options
                ;; Keep LevelDB mapped while its background worker exits.
                "-ld-options" ,(cond-expand
                                 (linux (string-append leveldb-ld-options " -Wl,-z,nodelete"))
                                 (else leveldb-ld-options)))
    (ssi: "db/_leveldb")
    "db/leveldb"
    "db/leveldb-test"))
