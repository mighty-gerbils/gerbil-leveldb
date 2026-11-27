;;; -*- Gerbil -*-
;;; (C) vyzo at hackzen.org
;;; LevelDB wrapper interface

(import :std/interface
        :std/ffi
        :std/error
        :std/os/error
        :std/iter
        ./_leveldb)
(export leveldb-error?
        leveldb?
        leveldb-open leveldb-close
        leveldb-put leveldb-get leveldb-delete leveldb-write leveldb-key?
        leveldb-writebatch leveldb-writebatch-clear
        leveldb-writebatch-put leveldb-writebatch-delete leveldb-writebatch-append
        leveldb-iterator leveldb-iterator-close leveldb-iterator-valid?
        leveldb-iterator-seek-first leveldb-iterator-seek-last
        leveldb-iterator-seek
        leveldb-iterator-next leveldb-iterator-prev
        leveldb-iterator-key leveldb-iterator-value
        leveldb-iterator-error
        in-leveldb in-leveldb-keys
        leveldb-compact-range
        leveldb-destroy-db
        leveldb-repair-db
        leveldb-options leveldb-default-options
        leveldb-read-options leveldb-default-read-options
        leveldb-write-options leveldb-default-write-options
        leveldb-snapshot leveldb-snapshot-release
        leveldb-property
        leveldb-approximate-size
        leveldb-version
        leveldb-default-env leveldb-env-test-directory)

(deferror-class LevelDBError () leveldb-error?)

(def (raise-leveldb-error where what)
  (raise (LevelDBError what where: where)))

(def (raise-leveldb-error/errptr where errptr)
  (raise (LevelDBError (errptr_str errptr) where: where)))

(def (fixnum-positive? obj)
  (and (fixnum? obj)
       (##fxpositive? obj)))

(def (value-bytes key)
  (cond
   ((u8vector? key) key)
   ((string? key) (string->bytes key))
   (else
    (raise-bad-argument leveldb "u8vector or string" key))))

;;; Implementation
(defstruct leveldb (db opt users)
  final: #t)
(defstruct leveldb-opts (e cache filter env)
  final: #t)
(defstruct leveldb-itor (e owner)
  final: #t)
(defstruct leveldb-snap (ldb ptr)
  final: #t)

;; Lexicographic comparison for u8vectors (used by range iteration)
(def (bytes>=? a b)
  (let ((alen (u8vector-length a))
        (blen (u8vector-length b)))
    (let loop ((i 0))
      (cond
       ((and (= i alen) (= i blen)) #t)  ; equal
       ((= i alen) #f)                    ; a is prefix of b => a < b
       ((= i blen) #t)                    ; b is prefix of a => a > b
       ((> (u8vector-ref a i) (u8vector-ref b i)) #t)
       ((< (u8vector-ref a i) (u8vector-ref b i)) #f)
       (else (loop (+ i 1)))))))

(def (leveldb-open name (opts (leveldb-default-options)))
  (let* ((errptr (get-errptr))
         (ptr (leveldb_open (leveldb-opts-e opts) name errptr)))
    (if ptr
      (let (ldb (leveldb ptr opts 0))
        (make-will ldb leveldb-close)
        ldb)
      (raise-leveldb-error/errptr 'leveldb-open errptr))))

(def (leveldb-close ldb)
  (with ((leveldb db) ldb)
    (when db
      (unless (zero? (leveldb-users ldb))
        (raise-context-error leveldb-close "Release outstanding iterators and snapshots first"))
      (leveldb_close db)
      (set! (leveldb-db ldb) #f))))

(defmethod {destroy leveldb}
  leveldb-close)

;;; Basic Operations
(def (leveldb-put ldb key val (opts (leveldb-default-write-options)))
  (with ((leveldb db) ldb)
    (if db
      (let ((keyx (value-bytes key))
            (valx (value-bytes val))
            (errptr (get-errptr)))
        (leveldb_put db opts keyx valx errptr)
        (cond
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-put <>))))
      (raise-context-error leveldb-put "LevelDB database has been closed"))))

(def (leveldb-get ldb key (opts (leveldb-default-read-options)))
  (with ((leveldb db) ldb)
    (if db
      (let* ((keyx (value-bytes key))
             (errptr (get-errptr))
             (slice (leveldb_get db (read-options-ptr ldb opts) keyx errptr)))
        (cond
         (slice
          (slice->bytes slice))
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-get <>))
         (else #f)))
      (raise-context-error leveldb-get "LevelDB database has been closed"))))

(def (leveldb-delete ldb key (opts (leveldb-default-write-options)))
  (with ((leveldb db) ldb)
    (if db
      (let ((keyx (value-bytes key))
            (errptr (get-errptr)))
        (leveldb_delete db opts keyx errptr)
        (cond
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-delete <>))))
      (raise-context-error leveldb-delete  "LevelDB database has been closed"))))

(def (leveldb-write ldb batch (opts (leveldb-default-write-options)))
  (with ((leveldb db) ldb)
    (if db
      (let (errptr (get-errptr))
        (leveldb_write db opts batch errptr)
        (cond
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-write <>))))
      (raise-context-error leveldb-write "LevelDB database has been closed"))))

(def (leveldb-key? ldb key (opts (leveldb-default-read-options)))
  (with ((leveldb db) ldb)
    (if db
      (let* ((keyx (value-bytes key))
             (errptr (get-errptr))
             (slice (leveldb_get db (read-options-ptr ldb opts) keyx errptr)))
        (cond
         (slice #t)
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-key? <>))
         (else #f)))
      (raise-context-error leveldb-key? "LevelDB database has been closed"))))

(def (slice->bytes slice)
  (let* ((len (slice_len slice))
         (bytes (make-u8vector len)))
    (slice_bytes slice bytes)
    bytes))

(def errptr-key
  'clan/db/leveldb#errptr)

(def (get-errptr)
  (cond
   ((thread-local-get errptr-key)
    => (lambda (errptr)
         (errptr_clear errptr)
         errptr))
   (else
    (let (errptr (check-pointer leveldb (make_errptr)))
      (thread-local-set! errptr-key errptr)
      errptr))))

;; Write batches
(def (leveldb-writebatch)
  (check-pointer leveldb (leveldb_writebatch_create)))

(def (leveldb-writebatch-clear batch)
  (if batch
    (leveldb_writebatch_clear batch)
    (raise-context-error leveldb-writebatch-clear "invalid writebatch")))

(def (leveldb-writebatch-put batch key val)
  (if batch
    (let ((keyx (value-bytes key))
          (valx (value-bytes val)))
      (leveldb_writebatch_put batch keyx valx))
    (raise-context-error leveldb-writebatch-put "invalid writebatch")))

(def (leveldb-writebatch-delete batch key)
  (if batch
    (let (keyx (value-bytes key))
      (leveldb_writebatch_delete batch keyx))
    (raise-context-error leveldb-writebatch-delete "invalid writebatch")))

(def (leveldb-writebatch-append dest src)
  (if (and dest src)
    (leveldb_writebatch_append dest src)
    (raise-context-error leveldb-writebatch-append "invalid writebatch")))

;; Iterators
(def (leveldb-iterator ldb (opts (leveldb-default-read-options)))
  (with ((leveldb db) ldb)
    (if db
      (let* ((ptr (check-pointer leveldb-iterator
                    (leveldb_create_iterator db (read-options-ptr ldb opts))))
             (lit (leveldb-itor ptr ldb)))
        (set! (leveldb-users ldb) (+ 1 (leveldb-users ldb)))
        (make-will lit leveldb-iterator-close)
        lit)
      (raise-context-error leveldb-iterator "LevelDB database has been closed"))))

(def (leveldb-iterator-close iterator)
  (def lit (if (leveldb-range? iterator) (leveldb-range-cursor iterator) iterator))
  (with ((leveldb-itor itor) lit)
    (when itor
      (leveldb_iter_destroy itor)
      (let (ldb (leveldb-itor-owner lit))
        (set! (leveldb-users ldb) (- (leveldb-users ldb) 1)))
      (set! (leveldb-itor-e lit) #f))))

(defmethod {destroy leveldb-itor}
  leveldb-iterator-close)

(def (leveldb-iterator-valid? lit)
  (with ((leveldb-itor itor) lit)
    (if itor
      (not (zero? (leveldb_iter_valid itor)))
      (raise-context-error leveldb-iterator "Iterator has been finalized"))))

(def (leveldb-iterator-seek-first lit)
  (with ((leveldb-itor itor) lit)
    (if itor
      (leveldb_iter_seek_to_first itor)
      (raise-context-error leveldb-iterator "Iterator has been finalized"))))

(def (leveldb-iterator-seek-last lit)
  (with ((leveldb-itor itor) lit)
    (if itor
      (leveldb_iter_seek_to_last itor)
      (raise-context-error leveldb-iterator "Iterator has been finalized"))))

(def (leveldb-iterator-seek lit key)
  (with ((leveldb-itor itor) lit)
    (if itor
      (let (keyx (value-bytes key))
        (leveldb_iter_seek itor keyx))
      (raise-context-error leveldb-iterator "Iterator has been finalized"))))

(def (leveldb-iterator-next lit)
  (with ((leveldb-itor itor) lit)
    (if (leveldb-iterator-valid? lit)
      (leveldb_iter_next itor)
      (raise-context-error leveldb-iterator "Iterator is not positioned on a record"))))

(def (leveldb-iterator-prev lit)
  (with ((leveldb-itor itor) lit)
    (if (leveldb-iterator-valid? lit)
      (leveldb_iter_prev itor)
      (raise-context-error leveldb-iterator "Iterator is not positioned on a record"))))

(def (leveldb-iterator-key lit)
  (with ((leveldb-itor itor) lit)
    (if (leveldb-iterator-valid? lit)
      (alet (slice (leveldb_iter_key itor))
        (slice->bytes slice))
      (raise-context-error leveldb-iterator "Iterator is not positioned on a record"))))

(def (leveldb-iterator-value lit)
  (with ((leveldb-itor itor) lit)
    (if (leveldb-iterator-valid? lit)
      (alet (slice (leveldb_iter_value itor))
        (slice->bytes slice))
      (raise-context-error leveldb-iterator "Iterator is not positioned on a record"))))

(def (leveldb-iterator-error lit (raise? #t))
  (with ((leveldb-itor itor) lit)
    (if itor
      (let (errptr (get-errptr))
        (leveldb_iter_get_error itor errptr)
        (cond
         ((not raise?)
          (errptr_str errptr))
         ((errptr_str errptr)
          => (cut raise-leveldb-error 'leveldb-iterator-error <>))
         (else #f)))
      (raise-context-error leveldb-iterator "Iterator has been finalized"))))


(def (in-leveldb db (start #f) (limit #f) (opts (leveldb-default-read-options)))
  (range-iterator db start limit opts #t))

(def (in-leveldb-keys db (start #f) (limit #f) (opts (leveldb-default-read-options)))
  (range-iterator db start limit opts #f))

(def (range-iterator db start limit opts pairs?)
  (let* ((first (and start (value-bytes start)))
         (end (and limit (value-bytes limit)))
         (it (leveldb-iterator db opts)))
    (if first
      (leveldb-iterator-seek it first)
      (leveldb-iterator-seek-first it))
    (leveldb-range it end pairs?)))

(defstruct leveldb-range (cursor end pairs?) final: #t)

(implement Iterator leveldb-range
  (next!
   (lambda (self)
     (let (it self.cursor)
       (cond
        ((not (leveldb-itor-e it)) #!eof)
        ((not (leveldb-iterator-valid? it))
         (try (leveldb-iterator-error it)
              (finally (leveldb-iterator-close it)))
         #!eof)
        (else
         (let (key (leveldb-iterator-key it))
           (if (and self.end (bytes>=? key self.end))
             (begin (leveldb-iterator-close it) #!eof)
             (let (value (if self.pairs? (cons key (leveldb-iterator-value it)) key))
               (leveldb-iterator-next it)
               value)))))))))

;; Misc Operations
(def (leveldb-compact-range ldb start-key end-key)
  (with ((leveldb db) ldb)
    (if db
      (leveldb_compact_range db
        (and start-key (value-bytes start-key))
        (and end-key (value-bytes end-key)))
      (raise-context-error leveldb "LevelDB database has been closed"))))

(def (leveldb-destroy-db name (opts (leveldb-default-options)))
  (let (errptr (get-errptr))
    (leveldb_destroy_db (leveldb-opts-e opts) name errptr)
    (cond
     ((errptr_str errptr)
      => (cut raise-leveldb-error 'leveldb-destroy-db <>)))))

(def (leveldb-repair-db name (opts (leveldb-default-options)))
  (let (errptr (get-errptr))
    (leveldb_repair_db (leveldb-opts-e opts) name errptr)
    (cond
     ((errptr_str errptr)
      => (cut raise-leveldb-error 'leveldb-repair-db <>)))))

;; Snapshots
(def (leveldb-snapshot ldb)
  (with ((leveldb db) ldb)
    (if db
      (let* ((ptr (check-pointer leveldb (leveldb_create_snapshot db)))
             (snap (leveldb-snap ldb ptr)))
        (set! (leveldb-users ldb) (+ (leveldb-users ldb) 1))
        (make-will snap leveldb-snapshot-release!)
        snap)
      (raise-context-error leveldb-snapshot "LevelDB database has been closed"))))

(def (leveldb-snapshot-release! snap)
  (with ((leveldb-snap ldb ptr) snap)
    (when ptr
      (with ((leveldb db) ldb)
        (when db
          (leveldb_release_snapshot db ptr)
          (set! (leveldb-users ldb) (- (leveldb-users ldb) 1))))
      (set! (leveldb-snap-ptr snap) #f))))

(defmethod {destroy leveldb-snap}
  leveldb-snapshot-release!)

(def (leveldb-snapshot-release ldb snapshot)
  (unless (eq? ldb (leveldb-snap-ldb snapshot))
    (raise-context-error leveldb-snapshot-release "Snapshot belongs to another database"))
  (leveldb-snapshot-release! snapshot))

;; Database Properties
(def (leveldb-property ldb name)
  (with ((leveldb db) ldb)
    (if db
      (owned-string->string (leveldb_property_value db name))
      (raise-context-error leveldb-property "LevelDB database has been closed"))))

;; Approximate Sizes
(def (leveldb-approximate-size ldb start-key end-key)
  (with ((leveldb db) ldb)
    (if db
      (let ((startx (value-bytes start-key))
            (endx (value-bytes end-key)))
        (leveldb_approximate_sizes db startx endx))
      (raise-context-error leveldb-approximate-size "LevelDB database has been closed"))))

;; Version
(def (leveldb-version)
  (values (leveldb_major_version) (leveldb_minor_version)))

;; Environment
(def (leveldb-default-env)
  (force default-env))

(def default-env
  (delay (check-pointer leveldb (leveldb_create_default_env))))

(def (leveldb-env-test-directory env)
  (owned-string->string (leveldb_env_get_test_directory env)))

;; Note: Custom comparators and writebatch iterate require C-to-Scheme callbacks
;; which are complex to implement correctly in the FFI. These features are not
;; exposed in this wrapper. Use the default byte-ordering comparator.

;; options objects
(def (leveldb-options create-if-missing:      (create-if-missing #t)      ; boolean
                      error-if-exists:        (error-if-exists #f)        ; boolean
                      paranoid-checks:        (paranoid-checks #f)        ; boolean
                      compression:            (compression #t)            ; boolean
                      write-buffer-size:      (write-buffer-size #f)      ; size_t
                      max-open-files:         (max-open-files #f)         ; int
                      block-size:             (block-size #f)             ; size_t
                      block-restart-interval: (block-restart-interval #f) ; int
                      max-file-size:          (max-file-size #f)          ; size_t
                      lru-cache-capacity:     (lru-cache-capacity #f)     ; size_t
                      bloom-filter-bits:      (bloom-filter-bits #f)      ; int
                      env:                    (env #f)                    ; leveldb_env_t*
                      )
  (let (opts (check-pointer leveldb (leveldb_options_create)))
    (when create-if-missing
      (leveldb_options_set_create_if_missing opts 1))
    (when error-if-exists
      (leveldb_options_set_error_if_exists opts 1))
    (when paranoid-checks
      (leveldb_options_set_paranoid_checks opts 1))
    ;; The C API uses 0 for no compression and 1 for Snappy.
    (leveldb_options_set_compression opts (if compression 1 0))
    (when write-buffer-size
      (if (fixnum-positive? write-buffer-size)
        (leveldb_options_set_write_buffer_size opts write-buffer-size)
        (raise-bad-argument leveldb "positive fixnum: write buffer size" write-buffer-size)))
    (when max-open-files
      (if (fixnum-positive? max-open-files)
        (leveldb_options_set_max_open_files opts max-open-files)
        (raise-bad-argument leveldb "positive fixnum: max open files" max-open-files)))
    (when block-size
      (if (fixnum-positive? block-size)
        (leveldb_options_set_block_size opts block-size)
        (raise-bad-argument leveldb "positive fixnum: block size" block-size)))
    (when block-restart-interval
      (if (fixnum-positive? block-restart-interval)
        (leveldb_options_set_block_restart_interval opts block-restart-interval)
        (raise-bad-argument leveldb "positive fixnum: block restart interval" block-restart-interval)))
    (when max-file-size
      (if (fixnum-positive? max-file-size)
        (leveldb_options_set_max_file_size opts max-file-size)
        (raise-bad-argument leveldb "positive fixnum: max file size" max-file-size)))
    (when env
      (leveldb_options_set_env opts env))
    (def cache
      (when lru-cache-capacity
        (if (fixnum-positive? lru-cache-capacity)
          (let (ptr (check-pointer leveldb (leveldb_cache_create_lru lru-cache-capacity)))
            (leveldb_options_set_cache opts ptr)
            ptr)
          (raise-bad-argument leveldb "positive fixnum: lru cache size" lru-cache-capacity))))
    (def bloom-filter
      (when bloom-filter-bits
        (if (fixnum-positive? bloom-filter-bits)
          (let (ptr (check-pointer leveldb (leveldb_filterpolicy_create_bloom bloom-filter-bits)))
            (leveldb_options_set_filter_policy opts ptr)
            ptr)
          (raise-bad-argument leveldb "positive fixnum: bloom filter bits" bloom-filter-bits))))
    (leveldb-opts opts cache bloom-filter env)))

(def (leveldb-default-options)
  (force default-options))

(def default-options
  (delay (leveldb-options)))

(def (leveldb-read-options verify-checksums: (verify-checksums #f) ; boolean
                           fill-cache:       (fill-cache #f)       ; boolean
                           snapshot:         (snapshot #f)         ; snapshot pointer
                           )
  (let (opts (check-pointer leveldb (leveldb_readoptions_create)))
    (when verify-checksums
      (leveldb_readoptions_set_verify_checksums opts 1))
    (leveldb_readoptions_set_fill_cache opts (if fill-cache 1 0))
    (when snapshot
      (unless (leveldb-snap-ptr snapshot)
        (raise-context-error leveldb-read-options "Snapshot has been released"))
      (leveldb_readoptions_set_snapshot opts (leveldb-snap-ptr snapshot)))
    (read-opts opts snapshot)))

(defstruct read-opts (ptr snapshot) final: #t)

(def (read-options-ptr ldb opts)
  (let (snap (read-opts-snapshot opts))
    (when (and snap (not (and (eq? ldb (leveldb-snap-ldb snap)) (leveldb-snap-ptr snap))))
      (raise-context-error leveldb-read-options "Expected an active snapshot of this database"))
    (read-opts-ptr opts)))

(def (leveldb-default-read-options)
  (force default-read-options))

(def default-read-options
  (delay (leveldb-read-options)))

(def (leveldb-write-options sync: (sync #f)) ; boolean
  (let (opts (check-pointer leveldb (leveldb_writeoptions_create)))
    (when sync
      (leveldb_writeoptions_set_sync opts 1))
    opts))

(def (leveldb-default-write-options)
  (force default-write-options))

(def default-write-options
  (delay (leveldb-write-options)))
