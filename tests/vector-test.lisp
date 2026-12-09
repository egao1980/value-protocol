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

  (deftest fused-access-does-not-allocate
    (let ((v (make-point-vector 10000)))
      (sum-xs v) (bump-ys v)
      (let ((before (sb-ext:get-bytes-consed)))
        (dotimes (k 20) (sum-xs v) (bump-ys v))
        (ok (< (- (sb-ext:get-bytes-consed) before) 4096)
            "400,000 field reads and 200,000 writes allocate nothing")))))
