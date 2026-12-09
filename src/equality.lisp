(in-package #:value-protocol)

(defgeneric value= (a b)
  (:documentation "True when A and B are the same value. Value records compare
field by field. Everything else compares with EQL.")
  (:method (a b) (eql a b)))

(defgeneric value-hash (object)
  (:documentation "A non-negative fixnum, equal for objects that are VALUE=.")
  (:method (object)
    ;; Only objects whose SXHASH cannot change while they stay EQL.
    (typecase object
      ((or number character symbol) (sxhash object))
      (t 0))))

(defconstant +hash-low-mask+ (ash most-positive-fixnum -6))

(defmacro hash-mix (hash more)
  "Combine two non-negative fixnums into one without leaving fixnum range."
  `(logxor (the fixnum (* 31 (logand (the fixnum ,hash) +hash-low-mask+)))
           (the fixnum ,more)))
