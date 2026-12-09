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
