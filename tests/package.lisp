(defpackage #:value-protocol/tests
  (:use #:cl #:rove #:value-protocol))
(in-package #:value-protocol/tests)

(define-value-record point
  "A point in the plane."
  (x 0d0 :type double-float)
  (y 0d0 :type double-float))

(define-value-record segment
  (a (point 0d0 0d0) :type point)
  (b (point 0d0 0d0) :type point))

(define-value-record pixel
  (r 0 :type (unsigned-byte 8))
  (g 0 :type (unsigned-byte 8))
  (b 0 :type (unsigned-byte 8))
  (depth 0f0 :type single-float)
  (tag #\a :type character))

(define-value-record named
  (label "" :type string)
  (at (point 0d0 0d0) :type point))

(define-value-record (token :intern t)
  (kind :word :type symbol)
  (id 0 :type (unsigned-byte 32)))

;; Field names that are also common variable names.
(define-value-record slice
  (vector 0 :type (unsigned-byte 16))
  (index 0 :type (unsigned-byte 16))
  (length 0 :type (unsigned-byte 16))
  (record 0 :type (unsigned-byte 16)))

;; Small integers of both signs, and a wider unsigned field.
(define-value-record note
  (letter 0 :type (integer 0 6))
  (alter 0 :type (integer -2 2))
  (octave 4 :type (signed-byte 8))
  (velocity 64 :type (integer 0 200))
  (on 0 :type bit))

;; Unsigned fields only: flat on every Lisp, ABCL included.
(define-value-record swatch
  (level 0 :type (integer 0 6))
  (red 0 :type (unsigned-byte 8))
  (mark 0 :type bit))
