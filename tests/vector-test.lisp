(in-package #:value-protocol/tests)

(defparameter *float-arrays-p*
  (not (eq t (upgraded-array-element-type 'double-float)))
  "False on implementations without specialised float arrays (ABCL, CLISP).")

(deftest flatness
  (ok (eq *float-arrays-p* (flat-p 'point)))
  (ok (eq *float-arrays-p* (flat-p 'segment)))
  (ng (flat-p 'named) "a string field cannot be stored flat")
  (ok (eq *float-arrays-p* (flat-p (make-point-vector 1))))
  (ng (flat-p (make-named-vector 1)))
  (ok (signals (flat-p 'no-such-record) 'unknown-record))
  (ok (signals (make-value-vector 'no-such-record 1) 'unknown-record)))

(deftest element-round-trip
  (let ((v (make-point-vector 10)))
    (ok (typep v 'value-vector))
    (ok (typep v 'point-vector))
    (ok (= 10 (value-vector-length v)))
    (ok (value= (point 0d0 0d0) (point-vref v 3)) "default initial element")
    (setf (point-vref v 3) (point 1d0 2d0))
    (ok (value= (point 1d0 2d0) (point-vref v 3)))
    (ok (value= (point 0d0 0d0) (point-vref v 2)))
    (ok (value= (point 0d0 0d0) (point-vref v 4)))
    (setf (vref v 9) (point 5d0 6d0))
    (ok (value= (point 5d0 6d0) (vref v 9)))
    #-abcl
    (ok (signals (setf (vref v 0) 42) 'type-error)))
  (let ((v (make-value-vector 'point 2 :initial-element (point 7d0 8d0))))
    (ok (value= (point 7d0 8d0) (vref v 0)))
    (ok (value= (point 7d0 8d0) (vref v 1))))
  (ok (= 0 (value-vector-length (make-point-vector 0)))))

(deftest fused-field-access
  (let ((v (make-point-vector 4)))
    (setf (point-x (point-vref v 1)) 3d0)
    (ok (value= (point 3d0 0d0) (point-vref v 1)))
    (incf (point-y (point-vref v 1)) 2d0)
    (ok (= 2d0 (point-y (point-vref v 1))))
    (ok (= 5d0 (with-value (point x y) (point-vref v 1) (+ x y))))
    (ok (value= (point 0d0 0d0) (point-vref v 0)))
    (ok (value= (point 0d0 0d0) (point-vref v 2)))))

(deftest nested-records
  (let ((v (make-segment-vector 3)))
    (setf (segment-vref v 1) (segment (point 1d0 2d0) (point 3d0 4d0)))
    (ok (value= (point 3d0 4d0) (segment-b (segment-vref v 1))))
    (ok (= 4d0 (point-y (segment-b (segment-vref v 1)))))
    (setf (point-x (segment-a (segment-vref v 1))) 9d0)
    (ok (value= (segment (point 9d0 2d0) (point 3d0 4d0)) (segment-vref v 1)))
    (setf (segment-b (segment-vref v 2)) (point 7d0 7d0))
    (ok (value= (segment (point 0d0 0d0) (point 7d0 7d0)) (segment-vref v 2)))
    (ok (value= (segment (point 0d0 0d0) (point 0d0 0d0)) (segment-vref v 0)))))

(deftest mixed-field-types
  (ok (eq (flat-p 'pixel)
          (notany (lambda (type) (eq t (upgraded-array-element-type type)))
                  '((unsigned-byte 8) single-float character)))
      "flat exactly when every field type has a specialised array")
  (let ((v (make-pixel-vector 5))
        (px (pixel 1 2 3 0.5f0 #\z)))
    (setf (pixel-vref v 2) px)
    (ok (value= px (pixel-vref v 2)))
    (ok (value= (make-pixel) (pixel-vref v 1)))
    (ok (value= (make-pixel) (pixel-vref v 3)))
    (setf (pixel-g (pixel-vref v 2)) 200)
    (ok (= 200 (pixel-g (pixel-vref v 2))))
    (ok (char= #\z (pixel-tag (pixel-vref v 2))))
    (ok (= 3 (pixel-b (pixel-vref v 2))))))

(deftest boxed-fallback
  (let ((v (make-named-vector 3 :initial-element (named "n" (point 1d0 1d0)))))
    (ok (string= "n" (named-label (named-vref v 0))))
    (setf (named-label (named-vref v 1)) "m")
    (ok (string= "m" (named-label (named-vref v 1))))
    (ok (string= "n" (named-label (named-vref v 2))))
    (setf (point-x (named-at (named-vref v 1))) 4d0)
    (ok (value= (point 4d0 1d0) (named-at (named-vref v 1))))))

(deftest store-by-fields
  (let ((v (make-point-vector 3)))
    (point-vset v 1 4d0 5d0)
    (ok (value= (point 4d0 5d0) (point-vref v 1)))
    (ok (value= (point 0d0 0d0) (point-vref v 0)))
    (ok (value= (point 0d0 0d0) (point-vref v 2))))
  (let ((v (make-segment-vector 2)))
    (segment-vset v 1 (point 1d0 2d0) (point 3d0 4d0))
    (ok (value= (segment (point 1d0 2d0) (point 3d0 4d0)) (segment-vref v 1))))
  (let ((v (make-named-vector 2)))
    (named-vset v 0 "x" (point 1d0 1d0))
    (ok (string= "x" (named-label (named-vref v 0))))))

(deftest store-opens-constructor-calls
  (let ((v (make-segment-vector 2))
        (order '()))
    (flet ((note-order (tag value) (push tag order) value))
      (segment-vset v 1
                    (point (note-order :ax 1d0) (note-order :ay 2d0))
                    (point (note-order :bx 3d0) (note-order :by 4d0))))
    (ok (value= (segment (point 1d0 2d0) (point 3d0 4d0)) (segment-vref v 1)))
    (ok (equal '(:ax :ay :bx :by) (reverse order)) "arguments are evaluated once, in order")
    (testing "nothing is stored when a later argument fails"
      (ok (signals (segment-vset v 0 (point 9d0 9d0) (point 9d0 (error "no")))
                   'error))
      (ok (value= (make-segment) (segment-vref v 0))))))

#+sbcl
(deftest fused-writes-check-the-field-type
  (let ((v (make-pixel-vector 1))
        (too-big (eval 256))
        (not-a-float (eval 1)))
    (ok (signals (setf (pixel-r (pixel-vref v 0)) too-big) 'type-error))
    (ok (signals (pixel-vset v 0 1 2 3 not-a-float #\a) 'type-error))
    (ok (value= (make-pixel) (pixel-vref v 0)))))

(deftest awkward-field-names
  (let ((v (make-slice-vector 2)))
    (slice-vset v 1 1 2 3 4)
    (ok (value= (slice 1 2 3 4) (slice-vref v 1)))
    (ok (value= (slice 1 2 9 4) (slice-with (slice-vref v 1) :length 9)))
    (do-value-vector ((slice vector index length record) v :start 1)
      (setf vector (+ index length record)))
    (ok (= 9 (slice-vector (slice-vref v 1))))))

(defpackage #:value-protocol/tests/other
  (:use #:cl))

(deftest field-names-from-another-package
  ;; Callers outside the defining package name fields with their own symbols.
  (let ((v (make-point-vector 2 :initial-element (point 1d0 2d0))))
    (do-value-vector ((point value-protocol/tests/other::x (why :y)) v)
      (incf value-protocol/tests/other::x why))
    (ok (value= (point 3d0 2d0) (point-vref v 1)))
    (ok (= 5d0 (with-value (point value-protocol/tests/other::x value-protocol/tests/other::y)
                   (point-vref v 0)
                 (+ value-protocol/tests/other::x value-protocol/tests/other::y))))
    (ok (signals (macroexpand-1 '(with-value (point value-protocol/tests/other::z) p z)) 'error))))

;;; Layout and loop safety ---------------------------------------------------

(deftest small-integers-take-whole-bytes
  ;; no sub-byte packing; signed and unsigned fields that fit share a column
  (let ((columns (value-protocol::record-info-columns (value-protocol::find-record 'note))))
    (if (eq t (upgraded-array-element-type '(signed-byte 8)))
        ;; no signed byte arrays here (ABCL): the record is stored boxed
        (ok (and (null columns) (not (flat-p 'note))) "boxed fallback")
        (ok (equal (list (cons (upgraded-array-element-type '(signed-byte 8)) 4)
                         (cons (upgraded-array-element-type '(unsigned-byte 8)) 1))
                   columns)
            (format nil "~S" columns))))
  (let ((v (make-note-vector 3)))
    (ok (value= (note 0 0 4 64 0) (note-vref v 2)) "defaults")
    (note-vset v 1 6 -2 -128 200 1)
    (ok (value= (note 6 -2 -128 200 1) (note-vref v 1)) "every edge value round-trips")
    (ok (value= (note 0 0 4 64 0) (note-vref v 0)) "and the neighbours are untouched")
    (ok (value= (note 0 0 4 64 0) (note-vref v 2)))
    #-abcl
    (ok (signals (do-value-vector ((note letter) v) (setf letter (eval 7))) 'type-error)
        "a write through the loop is still checked")))

(deftest the-loop-index-cannot-move-a-read
  ;; reads in the loop are not bounds-checked, so the body's index is a copy
  (let ((v (make-point-vector 4)) (seen '()))
    (dotimes (i 4) (point-vset v i (float i 1d0) 0d0))
    (do-value-vector ((point x) v :index i)
      (push x seen)
      (setf i 1000000))
    (ok (equal '(3d0 2d0 1d0 0d0) seen))
    (ok (signals (do-value-vector ((point x) v :start -1) x) 'error))
    (ok (signals (do-value-vector ((point x) v :start 3 :end 2) x) 'error))
    (ok (signals (do-value-vector ((point x) v :end 5) x) 'error))))

(deftest iteration
  (let ((v (make-point-vector 5)))
    (do-value-vector ((point x y) v :index i)
      (setf x (float i 1d0)
            y (* 2 x)))
    (ok (value= (point 3d0 6d0) (point-vref v 3)))
    (ok (= 30d0 (let ((sum 0d0))
                  (do-value-vector ((point x (why y)) v :result sum)
                    (incf sum (+ x why))))))
    (do-value-vector ((point y) v :start 1 :end 3)
      (incf y 100d0))
    (ok (equal '(0d0 102d0 104d0 6d0 8d0)
               (loop for i below 5 collect (point-y (point-vref v i)))))
    (ok (signals (do-value-vector ((point x) v :end 6) x) 'error)))
  (testing "nested and boxed"
    (let ((v (make-segment-vector 2)))
      (do-value-vector ((segment a b) v)
        (setf (point-x a) 1d0
              b (point 2d0 2d0)))
      (ok (value= (segment (point 1d0 0d0) (point 2d0 2d0)) (segment-vref v 1))))
    (let ((v (make-named-vector 2)))
      (do-value-vector ((named label) v :index i)
        (setf label (format nil "n~D" i)))
      (ok (string= "n1" (named-label (named-vref v 1)))))))

(deftest loop-writes-check-the-field-type
  (let ((v (make-swatch-vector 2)))
    (ok (flat-p v))
    (do-value-vector ((swatch level red mark) v :index i)
      (setf level 6 red (+ 254 i) mark 1))
    (ok (value= (swatch 6 255 1) (swatch-vref v 1)) "edge values")
    (dolist (bad (list (list 'level 7) (list 'level -1) (list 'red 256)
                       (list 'red 1.0) (list 'mark 2)))
      (destructuring-bind (field value) bad
        (ok (signals (ecase field
                       (level (do-value-vector ((swatch level) v) (setf level (eval value))))
                       (red (do-value-vector ((swatch red) v) (setf red (eval value))))
                       (mark (do-value-vector ((swatch mark) v) (setf mark (eval value)))))
                     'type-error)
            (format nil "~(~A~) ~S" field value))))
    (ok (value= (swatch 6 254 1) (swatch-vref v 0)) "nothing stored")))

(deftest boxed-loop-reads-its-own-writes
  (let ((v (make-named-vector 3))
        (seen '()))
    (ok (not (flat-p v)))
    (do-value-vector ((named label) v :index i)
      (setf label (format nil "n~D" i))
      (push label seen))
    (ok (equal '("n2" "n1" "n0") seen))
    (ok (string= "n2" (named-label (named-vref v 2))))))

(defmacro element (v i) `(point-vref ,v ,i))

(deftest fusion-sees-through-macros
  (let ((v (make-point-vector 2)))
    (setf (point-x (element v 1)) 2d0)
    (ok (= 2d0 (point-x (element v 1))))
    (symbol-macrolet ((e (point-vref v 1)))
      (incf (point-y e) 3d0)
      (ok (= 3d0 (point-y e))))
    (ok (value= (point 2d0 3d0) (point-vref v 1)))))

(deftest shadowed-accessors-are-left-alone
  ;; A local function with the name of an accessor is not the accessor.
  (let ((v (make-point-vector 1 :initial-element (point 1d0 1d0))))
    (flet ((point-vref (vector index)
             (declare (ignore vector index))
             (point 7d0 7d0)))
      ;; Only SBCL and CCL let the library see the local function.
      #+(or sbcl ccl)
      (ok (= 7d0 (point-x (point-vref v 0))))
      #-(or sbcl ccl)
      (ok (member (point-x (point-vref v 0)) '(1d0 7d0))))))

(defun random-point (state)
  (point (float (random 100 state) 1d0) (float (random 100 state) 1d0)))

(deftest behaves-like-a-vector-of-records
  ;; Random reads, writes and field updates against a plain vector.
  (let* ((state (make-random-state nil))
         (n 50)
         (flat (make-segment-vector n))
         (plain (make-array n :initial-element (make-segment))))
    (dotimes (step 5000)
      (let ((i (random n state)))
        (ecase (random 4 state)
          (0 (let ((s (segment (random-point state) (random-point state))))
               (setf (segment-vref flat i) s
                     (svref plain i) s)))
          (1 (let ((p (random-point state)))
               (setf (segment-a (segment-vref flat i)) p
                     (segment-a (svref plain i)) p)))
          (2 (let ((x (float (random 100 state) 1d0)))
               (setf (point-x (segment-b (segment-vref flat i))) x
                     (point-x (segment-b (svref plain i))) x)))
          (3 (incf (point-y (segment-a (segment-vref flat i))) 1d0)
           (incf (point-y (segment-a (svref plain i))) 1d0)))))
    (ok (loop for i below n
              always (value= (segment-vref flat i) (svref plain i))))))

#+sbcl
(progn
  (declaim (notinline sum-xs bump-ys))
  (defun sum-xs (v)
    (declare (type point-vector v) (optimize speed))
    (let ((sum 0d0))
      (declare (type double-float sum))
      (dotimes (i (value-vector-length v) (> sum -1d0))
        (incf sum (+ (point-x (point-vref v i)) (point-y (point-vref v i)))))))
  (defun bump-ys (v)
    (declare (type point-vector v) (optimize speed))
    (dotimes (i (value-vector-length v))
      (incf (point-y (point-vref v i)) 1d0)))
  (declaim (notinline refill sum-iterating))
  (defun refill (v)
    (declare (type point-vector v) (optimize speed))
    (dotimes (i (value-vector-length v))
      (point-vset v i (float i 1d0) 1d0)))
  (declaim (notinline refill-segments))
  (defun refill-segments (v)
    (declare (type segment-vector v) (optimize speed))
    (dotimes (i (value-vector-length v))
      (segment-vset v i (point (float i 1d0) 1d0) (point 2d0 3d0))))
  (defun sum-iterating (v)
    (declare (type point-vector v) (optimize speed))
    (let ((sum 0d0))
      (declare (type double-float sum))
      (do-value-vector ((point x y) v :result (> sum -1d0))
        (incf y 1d0)
        (incf sum (+ x y)))))

  (deftest fused-access-does-not-allocate
    (let ((v (make-point-vector 10000)))
      (sum-xs v) (bump-ys v) (refill v) (sum-iterating v)
      (let ((before (sb-ext:get-bytes-consed)))
        (dotimes (k 20) (sum-xs v) (bump-ys v) (refill v) (sum-iterating v))
        (ok (< (- (sb-ext:get-bytes-consed) before) 4096)
            "field reads, field writes, stores by fields and iteration allocate nothing")))
    (let ((v (make-segment-vector 10000)))
      (refill-segments v)
      (let ((before (sb-ext:get-bytes-consed)))
        (dotimes (k 20) (refill-segments v))
        (ok (< (- (sb-ext:get-bytes-consed) before) 4096)
            "a store with nested constructor calls allocates nothing")))))
