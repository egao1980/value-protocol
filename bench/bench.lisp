(defpackage #:value-protocol/bench
  (:use #:cl #:value-protocol)
  (:export #:run))
(in-package #:value-protocol/bench)

;;; A simple-vector of records against a flat value vector.
;;; (value-protocol/bench:run) prints one table; each time is the best of three.

(define-value-record p3
  (x 0d0 :type double-float)
  (y 0d0 :type double-float)
  (z 0d0 :type double-float))

(define-value-record rgba
  (r 0 :type (unsigned-byte 8))
  (g 0 :type (unsigned-byte 8))
  (b 0 :type (unsigned-byte 8))
  (a 255 :type (unsigned-byte 8)))

(defun full-gc () (trivial-garbage:gc :full t))

(defun bytes-consed ()
  #+sbcl (sb-ext:get-bytes-consed)
  #+ccl (ccl::total-bytes-allocated)
  #-(or sbcl ccl) nil)

(defun ms (function &optional (repeat 3))
  "Best wall time of REPEAT calls, in milliseconds with one decimal."
  (let ((best nil))
    (dotimes (k repeat)
      (let ((start (get-internal-real-time)))
        (funcall function)
        (let ((elapsed (/ (* 1000d0 (- (get-internal-real-time) start))
                          internal-time-units-per-second)))
          (when (or (null best) (< elapsed best)) (setf best elapsed)))))
    best))

(defun shuffle (vector)
  (let ((state (make-random-state nil)))
    (loop for i from (1- (length vector)) downto 1
          do (rotatef (svref vector i) (svref vector (random (1+ i) state))))
    vector))

(defun megabytes (function)
  "MB allocated by one call, or NIL where the implementation cannot say."
  (let ((before (bytes-consed)))
    (funcall function)
    (and before (/ (- (bytes-consed) before) 1048576d0))))

;;; three doubles -------------------------------------------------------------

(defun p3-fill-records (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v) v)
    (setf (svref v i) (p3 (float i 1d0) 1d0 2d0))))

(defun p3-fill-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (dotimes (i (value-vector-length v) v)
    (p3-vset v i (float i 1d0) 1d0 2d0)))

(defun p3-sum-records (v)
  (declare (type simple-vector v) (optimize speed))
  (let ((sum 0d0))
    (declare (type double-float sum))
    (dotimes (i (length v) sum)
      (let ((p (svref v i)))
        (declare (type p3 p))
        (incf sum (+ (p3-x p) (p3-y p) (p3-z p)))))))

(defun p3-sum-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (let ((sum 0d0))
    (declare (type double-float sum))
    (do-value-vector ((p3 x y z) v :result sum)
      (incf sum (+ x y z)))))

(defun p3-update-records (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v))
    (incf (p3-y (svref v i)) 1d0)))

(defun p3-update-flat (v)
  (declare (type p3-vector v) (optimize speed))
  (do-value-vector ((p3 y) v)
    (incf y 1d0)))

;;; four bytes ----------------------------------------------------------------

(defun rgba-fill-records (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v) v)
    (setf (svref v i) (rgba (logand i 255) 1 2 255))))

(defun rgba-fill-flat (v)
  (declare (type rgba-vector v) (optimize speed))
  (dotimes (i (value-vector-length v) v)
    (rgba-vset v i (logand i 255) 1 2 255)))

(defun rgba-sum-records (v)
  (declare (type simple-vector v) (optimize speed))
  (let ((sum 0))
    (declare (type fixnum sum))
    (dotimes (i (length v) sum)
      (let ((c (svref v i)))
        (declare (type rgba c))
        (incf sum (+ (rgba-r c) (rgba-g c) (rgba-b c)))))))

(defun rgba-sum-flat (v)
  (declare (type rgba-vector v) (optimize speed))
  (let ((sum 0))
    (declare (type fixnum sum))
    (do-value-vector ((rgba r g b) v :result sum)
      (incf sum (+ r g b)))))

(defun rgba-update-records (v)
  (declare (type simple-vector v) (optimize speed))
  (dotimes (i (length v))
    (setf (rgba-a (svref v i)) 128)))

(defun rgba-update-flat (v)
  (declare (type rgba-vector v) (optimize speed))
  (do-value-vector ((rgba a) v)
    (setf a 128)))

;;; the table -----------------------------------------------------------------

(defun row (name records flat &optional (unit "ms"))
  (flet ((cell (number) (if number (format nil "~,1f" number) "-")))
    (format t "~34a ~10@a ~10@a ~a~%" name (cell records) (cell flat) unit)))

(defun scenario (title n make-flat fill-records fill-flat sum-records sum-flat
                 update-records update-flat)
  (format t "~%~a, ~:d records~%~34a ~10@a ~10@a~%" title n "" "records" "flat")
  (let ((records (make-array n :initial-element nil))
        (flat (funcall make-flat n)))
    (row "fill" (ms (lambda () (funcall fill-records records)))
         (ms (lambda () (funcall fill-flat flat))))
    (row "fill, allocated"
         (megabytes (lambda () (funcall fill-records records)))
         (megabytes (lambda () (funcall fill-flat flat)))
         "MB")
    (full-gc)
    (row "read every field, 10 passes"
         (ms (lambda () (dotimes (k 10) (funcall sum-records records))))
         (ms (lambda () (dotimes (k 10) (funcall sum-flat flat)))))
    (assert (= (funcall sum-records records) (funcall sum-flat flat)))
    ;; records in allocation order are the best case: the same records in a
    ;; random order are what a long-lived collection looks like
    (let ((shuffled (shuffle (copy-seq records))))
      (row "the same, records in random order"
           (ms (lambda () (dotimes (k 10) (funcall sum-records shuffled))))
           nil))
    (row "update one field of each"
         (ms (lambda () (funcall update-records records)))
         (ms (lambda () (funcall update-flat flat))))
    (row "update, allocated"
         (megabytes (lambda () (funcall update-records records)))
         (megabytes (lambda () (funcall update-flat flat)))
         "MB")
    (row "update then minor GC"
         (ms (lambda () (funcall update-records records) (trivial-garbage:gc)))
         (ms (lambda () (funcall update-flat flat) (trivial-garbage:gc))))
    (assert (= (funcall sum-records records) (funcall sum-flat flat)))
    ;; GC cost with each representation live on its own
    (setf flat nil)
    (full-gc)
    (let ((records-gc (ms #'full-gc)))
      (setf records nil flat (funcall make-flat n))
      (funcall fill-flat flat)
      (full-gc)
      (row "full GC with the data live" records-gc (ms #'full-gc)))
    (value-vector-length flat)))

(defun run (&optional (n 2000000))
  (format t "~&~a ~a, ~a ~a~%flat p3: ~a, flat rgba: ~a~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (software-type) (machine-type)
          (flat-p 'p3) (flat-p 'rgba))
  (scenario "three doubles (p3)" n #'make-p3-vector
            #'p3-fill-records #'p3-fill-flat #'p3-sum-records #'p3-sum-flat
            #'p3-update-records #'p3-update-flat)
  (scenario "four bytes (rgba)" n #'make-rgba-vector
            #'rgba-fill-records #'rgba-fill-flat #'rgba-sum-records #'rgba-sum-flat
            #'rgba-update-records #'rgba-update-flat)
  (values))
