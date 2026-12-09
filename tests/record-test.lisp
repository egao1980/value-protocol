(in-package #:value-protocol/tests)

(defconstant +origin+ (if (boundp '+origin+) (symbol-value '+origin+) (point 0d0 5d0)))

(deftest construct-and-read
  (let ((p (point 1d0 2d0)))
    (ok (point-p p))
    (ok (value-record-p p))
    (ng (value-record-p 1))
    (ok (= 1d0 (point-x p)))
    (ok (= 2d0 (point-y p)))
    (ok (value= p (make-point :x 1d0 :y 2d0)))
    (ok (value= (make-point) (point 0d0 0d0)))
    (ok (equal '(x y) (record-fields 'point)))
    (ok (signals (make-value-vector 'point 1 :initial-element 42) 'type-error))
    ;; ABCL does not check slot types in struct constructors.
    #-abcl
    (ok (signals (apply (symbol-function (read-from-string "point")) (list 1 2)) 'type-error))))

(deftest no-writers
  (ng (fboundp '(setf point-x)))
  (ng (fboundp 'copy-point)))

(deftest equality
  (ok (value= (point 1d0 2d0) (point 1d0 2d0)))
  (ok (point= (point 1d0 2d0) (point 1d0 2d0)))
  (ng (value= (point 1d0 2d0) (point 1d0 3d0)))
  (ng (value= (point 0d0 0d0) (point -0d0 0d0)) "EQL on leaves: 0.0 and -0.0 differ")
  (ng (value= (point 1d0 2d0) 1))
  (ok (value= 1 1))
  (ok (value= (segment (point 1d0 2d0) (point 3d0 4d0))
              (segment (point 1d0 2d0) (point 3d0 4d0))))
  (ng (value= (segment (point 1d0 2d0) (point 3d0 4d0))
              (segment (point 1d0 2d0) (point 3d0 5d0))))
  (testing "a boxed field compares with EQL"
    (let ((s "a"))
      (ok (value= (named s (point 1d0 1d0)) (named s (point 1d0 1d0))))
      (ng (value= (named (copy-seq s) (point 1d0 1d0)) (named s (point 1d0 1d0)))))))

(deftest hashing
  (ok (= (value-hash (point 1d0 2d0)) (value-hash (point 1d0 2d0))))
  (ok (= (point-hash (point 1d0 2d0)) (value-hash (point 1d0 2d0))))
  (ok (typep (value-hash (segment (point 1d0 2d0) (point 3d0 4d0))) '(and fixnum (integer 0))))
  (ok (= (value-hash (segment (point 1d0 2d0) (point 3d0 4d0)))
         (value-hash (segment (point 1d0 2d0) (point 3d0 4d0)))))
  (ok (/= (value-hash (point 1d0 2d0)) (value-hash (point 2d0 1d0))))
  (ok (= 0 (value-hash "mutable")))
  (ok (= (value-hash (named "a" (point 1d0 1d0))) (value-hash (named "b" (point 1d0 1d0))))))

(deftest update
  (let ((p (point 1d0 2d0)))
    (ok (value= (point 5d0 2d0) (with p :x 5d0)))
    (ok (value= (point 5d0 6d0) (point-with p :x 5d0 :y 6d0)))
    (ok (value= (point 1d0 2d0) p) "the original is untouched")
    (ok (signals (with p :z 1d0) 'error))))

(deftest setf-replaces-the-place
  (let* ((p (point 1d0 2d0))
         (q p))
    (setf (point-x p) 9d0)
    (ok (value= (point 9d0 2d0) p))
    (ok (value= (point 1d0 2d0) q) "other holders keep the old value")
    (incf (point-y p) 1d0)
    (ok (value= (point 9d0 3d0) p)))
  (testing "nested"
    (let ((s (segment (point 1d0 2d0) (point 3d0 4d0))))
      (setf (point-y (segment-b s)) 0d0)
      (ok (value= (segment (point 1d0 2d0) (point 3d0 0d0)) s))))
  (testing "in a list"
    (let ((l (list (point 1d0 2d0))))
      (setf (point-x (car l)) 7d0)
      (ok (value= (point 7d0 2d0) (car l))))))

(deftest destructure
  (ok (= 3d0 (with-value (point x y) (point 1d0 2d0) (+ x y))))
  (ok (= 2d0 (with-value (point (py y)) (point 1d0 2d0) py))))

(deftest interning
  (ok (eq (token :word 1) (token :word 1)))
  (ok (eq (token :word 1) (make-token :id 1)))
  (ng (eq (token :word 1) (token :word 2)))
  (ok (eq (token :word 1) (with (token :word 2) :id 1)))
  (ok (eq (token :word 3) (eval (make-load-form (token :word 3)))))
  (let ((old (token :num 7)))
    (clear-interned 'token)
    (ng (eq old (token :num 7)))
    (ok (value= old (token :num 7))))
  (ok (signals (clear-interned 'no-such-record) 'unknown-record))
  (testing "printing"
    (ok (search "TOKEN" (prin1-to-string (token :word 1)) :test #'char-equal))
    (ok (eq (token :word 4)
            (let ((*print-readably* t) (*read-eval* t) (*package* (find-package :value-protocol/tests)))
              (read-from-string (prin1-to-string (token :word 4))))))))

(deftest interning-under-gc
  (dotimes (i 5000) (token :word i))
  (trivial-garbage:gc :full t)
  (ok (eq (token :word 4999) (token :word 4999))))

(deftest literals
  (let ((p (point 1d0 2d0)))
    (ok (value= p (eval (make-load-form p))))
    (ok (value= (segment p p) (eval (make-load-form (segment p p)))))
    (ok (value= p (read-from-string (prin1-to-string p))))))

(deftest tables
  (let ((table (make-value-table)))
    (setf (value-table-get (point 1d0 2d0) table) :a
          (value-table-get (point 3d0 4d0) table) :b
          (value-table-get (point 1d0 2d0) table) :c)
    (ok (= 2 (value-table-count table)))
    (ok (eq :c (value-table-get (point 1d0 2d0) table)))
    (ok (equal '(nil nil) (multiple-value-list (value-table-get (point 0d0 0d0) table))))
    (ok (eq :none (value-table-get (point 0d0 0d0) table :none)))
    (let ((seen 0))
      (map-value-table (lambda (k v) (declare (ignore k v)) (incf seen)) table)
      (ok (= 2 seen)))
    (ok (value-table-remove (point 1d0 2d0) table))
    (ng (value-table-remove (point 1d0 2d0) table))
    (ok (= 1 (value-table-count table)))
    (value-table-clear table)
    (ok (= 0 (value-table-count table)))))

(deftest redefinition
  (ok (eval '(define-value-record scratch (a 0 :type fixnum))))
  (ok (eval '(define-value-record scratch (a 0 :type fixnum))) "same slots: no complaint")
  (ok (signals (macroexpand-1 '(define-value-record empty)) 'error))
  ;; The registry check alone: redefining the struct itself is up to the implementation.
  (let ((new '((a 0 fixnum) (b 0 fixnum))))
    (ok (signals (value-protocol::register-record 'scratch new nil) 'record-redefinition))
    (ok (equal '(a) (record-fields 'scratch)) "an unhandled error changes nothing")
    (let ((seen nil))
      (handler-bind ((record-redefinition
                       (lambda (c)
                         (setf seen (list (record-redefinition-name c)
                                          (record-redefinition-new-slots c)))
                         (continue c))))
        (value-protocol::register-record 'scratch new nil))
      (ok (equal (list 'scratch new) seen))
      (ok (equal '(a b) (record-fields 'scratch))))
    (value-protocol::register-record 'scratch new nil)))

(deftest literal-fields-fold
  ;; A read from a literal record or a constant is done at compile time.
  (let ((expand (compiler-macro-function 'point-y)))
    (ok (equal ''5d0 (funcall expand '(point-y +origin+) nil)))
    (ok (equal ''2d0 (funcall expand (list 'point-y (point 1d0 2d0)) nil)))
    (ok (equal ''2d0 (funcall expand (list 'point-y (list 'quote (point 1d0 2d0))) nil)))
    (ok (equal '(point-y p) (funcall expand '(point-y p) nil)) "a variable is left alone"))
  (ok (= 5d0 (point-y +origin+)))
  (ok (= 2d0 (point-y #.(point 1d0 2d0)))))
