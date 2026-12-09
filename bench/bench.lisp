(defpackage #:value-protocol/bench
  (:use #:cl #:value-protocol)
  (:export #:run))
(in-package #:value-protocol/bench)

;;; Vector of records against a flat value vector. (value-protocol/bench:run)

(define-value-record p3
  (x 0d0 :type double-float)
  (y 0d0 :type double-float)
  (z 0d0 :type double-float))

(defun full-gc () (trivial-garbage:gc :full t))

(defun ms (function)
  (let ((start (get-internal-real-time)))
    (funcall function)
    (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(defun fill-boxed (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v) v)
    (setf (svref v i) (p3 (float i 1d0) 1d0 2d0))))

(defun fill-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (dotimes (i (value-vector-length v) v)
    (setf (p3-vref v i) (p3 (float i 1d0) 1d0 2d0))))

(defun sum-boxed (v)
  (declare (type simple-vector v) (optimize speed))
  (let ((sum 0d0))
    (declare (type double-float sum))
    (dotimes (i (length v) sum)
      (let ((p (svref v i)))
        (declare (type p3 p))
        (incf sum (+ (p3-x p) (p3-y p) (p3-z p)))))))

(defun sum-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (let ((sum 0d0))
    (declare (type double-float sum))
    (dotimes (i (value-vector-length v) sum)
      (with-value (p3 x y z) (p3-vref v i)
        (incf sum (+ x y z))))))

(defun update-boxed (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v))
    (incf (p3-y (svref v i)) 1d0)))

(defun update-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (dotimes (i (value-vector-length v))
    (incf (p3-y (p3-vref v i)) 1d0)))

(defun run (&optional (n 2000000))
  (format t "~&~A ~A, ~:D records of three doubles, flat: ~A~%"
          (lisp-implementation-type) (lisp-implementation-version) n (flat-p 'p3))
  (format t "~28A ~8@A ~8@A~%" "" "records" "flat")
  (let ((boxed (make-array n :initial-element (make-p3)))
        (flat (make-p3-vector n)))
    (flet ((row (name a b) (format t "~28A ~5D ms ~5D ms~%" name a b)))
      (row "fill" (ms (lambda () (fill-boxed boxed))) (ms (lambda () (fill-flat flat))))
      (row "sum all fields, 20 passes"
           (ms (lambda () (dotimes (k 20) (sum-boxed boxed))))
           (ms (lambda () (dotimes (k 20) (sum-flat flat)))))
      (full-gc)
      (row "update one field of each"
           (ms (lambda () (update-boxed boxed))) (ms (lambda () (update-flat flat))))
      (assert (= (sum-boxed boxed) (sum-flat flat)))
      (setf flat nil)
      (full-gc)
      (let ((boxed-gc (ms #'full-gc)))
        (setf flat (make-p3-vector n) boxed nil)
        (fill-flat flat)
        (full-gc)
        (row "full GC with the data live" boxed-gc (ms #'full-gc))))
    (value-vector-length flat)))
