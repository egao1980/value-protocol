# value-protocol

Immutable value records for Common Lisp, with structural equality and flat vector storage.

A value record is a small immutable struct that has no identity, like a number. Two records with the same fields are the same value. Because of that rule the library can store records flat in specialised arrays and copy them freely.

**Status:** alpha, 0.3.1. Design and measurements: [value-record brief](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/value-record.md) · tracking issue [cl-stack#732](https://github.com/egao1980/cl-stack/issues/732).

## Records

```lisp
(use-package :value-protocol)

(define-value-record point
  (x 0d0 :type double-float)
  (y 0d0 :type double-float))

(point 1d0 2d0)                 ; positional constructor
(make-point :y 2d0)             ; keyword constructor, with the defaults
(point-x p)                     ; reader. There is no writer function
(point= p q)   (value= p q)     ; equal when every field is equal
(point-hash p) (value-hash p)
(point-with p :x 3d0)           ; updated copy (generic: WITH)
(with-value (point x y) p (+ x y))
```

- Do not use `eq` or `eql` on records: their identity is unspecified.
- Leaf fields compare with `eql`, so `0d0` and `-0d0` differ.
- A field of any other type (a string, a list) compares with `eql` too.
- Records print as `#S(POINT …)` and can be used as literals in compiled files.
- A field read from a literal record or from a `defconstant` holding one is done at compile time.
- No inheritance.

`setf` on a field replaces the record held in the place with an updated copy:

```lisp
(let* ((p (point 1d0 2d0)) (q p))
  (setf (point-x p) 9d0)
  (list p q))                   ; → (#S(POINT :X 9d0 :Y 2d0) #S(POINT :X 1d0 :Y 2d0))
```

## Checked structures

`define-checked-struct` is `defstruct` with that same guarantee, for a structure that is no value record (identity, lists, inheritance, its own constructors):

```lisp
(define-checked-struct (tempo (:constructor make-tempo))
  (bpm 120 :type (real (0)) :read-only t)
  (beat-unit 1/4 :type rational :read-only t))

(make-tempo :bpm 0)             ; TYPE-ERROR, also where DEFSTRUCT would store it
```

- Takes what `defstruct` takes, except a `(:type …)` representation. On SBCL it expands to a plain `defstruct`; on CCL and ECL too, unless a slot's type names the structure itself.
- Every constructor checks. Slots of an included structure are checked when that one is a checked structure too.
- `(setf accessor)` and `#S(…)` check only as far as the Lisp does: use `:read-only t` for slots that must stay valid.

## Interning

```lisp
(define-value-record (token :intern t)
  (kind :word :type symbol)
  (id 0 :type (unsigned-byte 32)))

(eq (token :word 1) (token :word 1))   ; → T
```

- Equal interned records are `eq`, so they work in `eql` hash tables and `case`.
- Each construction costs a locked table lookup.
- The table holds records weakly. `(clear-interned 'token)` empties it.

## Flat vectors

Every record type gets a vector type.

```lisp
(let ((v (make-point-vector 1000000)))
  (setf (point-vref v 0) (point 1d0 2d0))
  (point-x (point-vref v 0))            ; one array read, no record is built
  (incf (point-y (point-vref v 0)) 1d0) ; one array read and one write
  (with-value (point x y) (point-vref v 0) (+ x y))
  (point-vset v 1 3d0 4d0)              ; store by fields, no record is built
  ;; a nested constructor call is opened too: (segment-vset sv i (point 1d0 2d0) (point 3d0 4d0))
  (do-value-vector ((point x y) v :index i)
    (setf x (float i 1d0))              ; X and Y are places in the vector
    (incf y x)))
```

- A record is flat when every field is a number or character type with a specialised array, or another flat record. Nested records are flattened too.
- Fields that share an element type share one array. A `point-vector` is one `double-float` array.
- A record that is not flat on this implementation gets a vector of records with the same API. `(flat-p 'point)` and `(flat-p vector)` tell which.
- Field access is fused only through the typed accessor (`point-vref`), and only when the compiler macro can see it: written out as above, or behind a macro or symbol macro. A record passed through a variable or a function call is built first. `do-value-vector` is the easy way to stay fused.
- `(setf (point-vref v i) (point a b))` builds the record and then stores it. `point-vset` does not.
- `do-value-vector` also takes `:start`, `:end` and `:result`.
- Fused writes check the declared field type before anything is stored (as strictly as the implementation checks `the`).
- A local function named like an accessor is respected on SBCL and CCL. Other implementations cannot tell the library about it, so do not shadow accessor names there.
- The generic `vref` and `make-value-vector` always work but build records.
- An element wider than one word can be seen half-written by another thread. Lock around shared writes.

Benchmark report for SBCL, CCL, ECL and ABCL: [bench/RESULTS.md](bench/RESULTS.md); run it with `bench/run.sh [sbcl ccl ecl abcl]`. On SBCL, 2M records of three doubles: fill 2 ms against 24 ms, update one field of each 1 ms against 23 ms, full GC with the data live 7 ms against 42 ms, reads 13 ms against 16 ms (176 ms when the records are in random order).

## Value tables

```lisp
(let ((table (make-value-table)))
  (setf (value-table-get (point 1d0 2d0) table) :here)
  (value-table-get (point 1d0 2d0) table))   ; → :HERE, T
```

Also `value-table-remove`, `value-table-count`, `value-table-clear`, `map-value-table`. Not synchronised. On SBCL, CCL and ECL `(make-hash-table :test 'value= :hash-function 'value-hash)` works as well.

## Redefinition

Redefining a record with other slots signals `record-redefinition`, with a `continue` restart. Vectors made before the change keep the old layout.

## Implementations

| | Tests | Flat floats |
|---|---|---|
| SBCL | CI | yes |
| ECL | CI | yes |
| CCL | CI | yes |
| ABCL | CI | no: ABCL has no specialised float arrays, so those records fall back. Java `double[]` through the `java` package was 30 times slower than the fallback, so it is not used |

Constructors signal a `type-error` for a value that is not of its field's type, on every Lisp (0.3.0). SBCL, CCL and ECL do that in `defstruct` itself (CCL not for a field whose type names the record being defined; there the constructor checks, 0.3.1). On ABCL and Miser the constructor checks, which costs about 70 ns for a record of three doubles on ABCL.

## Not yet

- Removing a record that never leaves a function. That needs compiler work: on SBCL 2.6.11 such a record is still allocated.
- `eql` by value and `make-array :element-type 'point`: these need compiler changes.
- Multi-dimensional vectors, displaced views, bulk copy.

## Tests

```sh
cl-repo test
```
