# value-protocol

Immutable value records for Common Lisp, with structural equality and flat vector storage.

A value record is a small immutable struct that has no identity, like a number. Two records with the same fields are the same value. Because of that rule the library can store records flat in specialised arrays and copy them freely.

**Status:** alpha, 0.1.0. Design and measurements: [value-record brief](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/value-record.md) · tracking issue [cl-stack#732](https://github.com/egao1980/cl-stack/issues/732).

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
- No inheritance.

`setf` on a field replaces the record held in the place with an updated copy:

```lisp
(let* ((p (point 1d0 2d0)) (q p))
  (setf (point-x p) 9d0)
  (list p q))                   ; → (#S(POINT :X 9d0 :Y 2d0) #S(POINT :X 1d0 :Y 2d0))
```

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
  (with-value (point x y) (point-vref v 0) (+ x y)))
```

- A record is flat when every field is a number or character type with a specialised array, or another flat record. Nested records are flattened too.
- Fields that share an element type share one array. A `point-vector` is one `double-float` array.
- A record that is not flat on this implementation gets a vector of records with the same API. `(flat-p 'point)` and `(flat-p vector)` tell which.
- Field access is fused only through the typed accessor (`point-vref`), and only when the form is written out, as above. The generic `vref` and `make-value-vector` always work but build records.
- An element wider than one word can be seen half-written by another thread. Lock around shared writes.

Measured for the brief on SBCL with plain arrays, 2M records of three doubles: a full GC with the data live takes 6 ms flat against 33 ms as a vector of records, and updating every element takes 4 ms against 38 ms (with the minor GC that follows).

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
| ABCL | pass locally | no: ABCL has no specialised float arrays, so those records fall back |

Type checks on construction are as strict as the implementation's `defstruct`.

## Not yet

- Faster paths per implementation (foldable readers on SBCL, Java arrays on ABCL).
- `eql` by value and `make-array :element-type 'point`: these need compiler changes.
- Multi-dimensional vectors, displaced views, bulk copy.

## Tests

```sh
cl-repo test
```
