# Gerbil LevelDB Driver

This package provides a Gerbil LevelDB driver using `libleveldb`.

## Dependencies

You need to have `libleveldb` installed in your system.

### Ubuntu:

```
$ sudo apt install libleveldb-dev
```

### macOS:

Install [homebrew](https://brew.sh) (if not already done):

```
$ /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

then install leveldb:

```
$ brew install leveldb
```

#### macOS on ARM:
On ARM64 architectures (M1...) Homebrew installs its bits in `/opt/homebrew`. For some reason `leveldb` does not provide support for `pkg-config`. macOS users on ARM need to export `CPPFLAGS` and `LDFLAGS` for the compiler to find leveldb headers and library.

```
$ arch          ## arm64
$ export CPPFLAGS=-I/opt/homebrew/include
$ export LDFLAGS=-L/opt/homebrew/lib
```

## Installation

To install the package in your `$GERBIL_PATH` (`~/.gerbil` by default):

```shell
$ gerbil pkg install git.cons.io/mighty-gerbils/gerbil-leveldb@gerbil-v0.19
```

## Building and Testing

Build the library:
```shell
$ ./build.ss
# or
$ make build
```

Run tests:
```shell
$ make test
```

The functional test (`test/functional-test.ss`) exercises all features including:
- Version query
- Options with all parameters (including `max-file-size:` and `env:`)
- Environment creation
- Basic put/get/delete operations
- Write batches and batch append
- Snapshots with point-in-time reads
- Iterators and `in-leveldb` iteration
- Database properties
- Approximate size queries
- Compaction, repair, and destroy

The [LevelDB module reference](db/leveldb.md) describes the API, byte ordering, and handle lifetimes.

## Quick Start

```scheme
(import :clan/db/leveldb)

;; Open a database (creates if it doesn't exist)
(def db (leveldb-open "/path/to/mydb"))

;; Put a key-value pair
(leveldb-put db "mykey" "myvalue")

;; Get a value (returns u8vector or #f if not found)
(def val (leveldb-get db "mykey"))
(when val (displayln (bytes->string val)))

;; Delete a key
(leveldb-delete db "mykey")

;; Close the database
(leveldb-close db)
```

# License and Copyright

© 2017-2023 The Gerbil Core Team and contributors; License: LGPLv2.1 and Apache 2.0

Originally written by vyzo.
