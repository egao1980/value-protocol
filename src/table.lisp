(in-package #:value-protocol)

;;; Value tables: a hash table keyed by VALUE=, on every implementation.
;;; Not synchronised.

(defstruct (value-table (:constructor %make-value-table) (:copier nil))
  (buckets (make-hash-table :test 'eql) :type hash-table :read-only t)
  (count 0 :type fixnum))

(defun make-value-table ()
  "A table whose keys compare with VALUE=."
  (%make-value-table))

(defun value-table-get (key table &optional default)
  (let ((entry (assoc key (gethash (value-hash key) (value-table-buckets table))
                      :test #'value=)))
    (if entry
        (values (cdr entry) t)
        (values default nil))))

(defun (setf value-table-get) (value key table &optional default)
  (declare (ignore default))
  (let* ((hash (value-hash key))
         (buckets (value-table-buckets table))
         (entry (assoc key (gethash hash buckets) :test #'value=)))
    (cond (entry (setf (cdr entry) value))
          (t (push (cons key value) (gethash hash buckets))
             (incf (value-table-count table))))
    value))

(defun value-table-remove (key table)
  "Remove KEY. True when it was present."
  (let* ((hash (value-hash key))
         (buckets (value-table-buckets table))
         (bucket (gethash hash buckets))
         (entry (assoc key bucket :test #'value=)))
    (when entry
      (let ((rest (delete entry bucket :test #'eq)))
        (if rest
            (setf (gethash hash buckets) rest)
            (remhash hash buckets)))
      (decf (value-table-count table))
      t)))

(defun value-table-clear (table)
  (clrhash (value-table-buckets table))
  (setf (value-table-count table) 0)
  table)

(defun map-value-table (function table)
  "Call FUNCTION with each key and value."
  (maphash (lambda (hash bucket)
             (declare (ignore hash))
             (loop for (key . value) in bucket do (funcall function key value)))
           (value-table-buckets table))
  nil)

;;; Intern tables: at most one live record per value. Records are held weakly.

(defstruct (intern-table (:copier nil))
  (lock (bt:make-lock "value-protocol intern") :read-only t)
  (buckets (make-hash-table :test 'eql) :type hash-table :read-only t)
  (inserts 0 :type fixnum)
  (sweep-at 1024 :type fixnum))

(defun intern-table-sweep (table)
  "Drop pointers to collected records."
  (let ((buckets (intern-table-buckets table))
        (live 0)
        (dead '()))
    (maphash (lambda (hash bucket)
               (let ((kept (delete-if-not #'tg:weak-pointer-value bucket)))
                 (incf live (length kept))
                 (if kept
                     (setf (gethash hash buckets) kept)
                     (push hash dead))))
             buckets)
    (dolist (hash dead) (remhash hash buckets))
    (setf (intern-table-inserts table) 0
          (intern-table-sweep-at table) (max 1024 (* 2 live)))))

(defun intern-table-insert (table hash record)
  (push (tg:make-weak-pointer record) (gethash hash (intern-table-buckets table)))
  (when (>= (incf (intern-table-inserts table)) (intern-table-sweep-at table))
    (intern-table-sweep table))
  record)

(defmacro interning ((table hash var) match make)
  "The live record in TABLE under HASH for which MATCH (with VAR bound to a
candidate) is true, or the result of MAKE, which is then stored."
  (let ((tb (gensym "TABLE")) (h (gensym "HASH")) (wp (gensym "WP")))
    `(let ((,tb ,table) (,h ,hash))
       (bt:with-lock-held ((intern-table-lock ,tb))
         (or (dolist (,wp (gethash ,h (intern-table-buckets ,tb)))
               (let ((,var (tg:weak-pointer-value ,wp)))
                 (when (and ,var ,match) (return ,var))))
             (intern-table-insert ,tb ,h ,make))))))

(defun clear-interned (record-name)
  "Forget every interned record of type RECORD-NAME. Records made before the
call are no longer EQ to equal records made after it."
  (find-record record-name)
  (let ((table (get record-name 'intern-table)))
    (when table
      (bt:with-lock-held ((intern-table-lock table))
        (clrhash (intern-table-buckets table))
        (setf (intern-table-inserts table) 0)))
    record-name))
