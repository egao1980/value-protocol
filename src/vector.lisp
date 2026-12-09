(in-package #:value-protocol)

(defstruct (value-vector (:constructor nil) (:copier nil))
  "Parent of every typed value vector."
  (length 0 :type fixnum :read-only t))

(defgeneric vref (vector index)
  (:documentation "Element INDEX of a value vector, as a record. The typed
accessor (POINT-VREF for a record POINT) is faster and lets field reads and
writes go straight to the storage."))

(defgeneric (setf vref) (record vector index))

(defgeneric make-value-vector (record-name length &key initial-element)
  (:documentation "A value vector of LENGTH records of type RECORD-NAME.")
  (:method ((record-name symbol) length &key initial-element)
    (declare (ignore length initial-element))
    (error 'unknown-record :name record-name)))

(defgeneric flat-p (thing)
  (:documentation "True when THING (a record type name or a value vector) is
stored without one object per record on this implementation.")
  (:method ((name symbol)) (and (record-info-flat (find-record name)) t)))

(defmethod print-object ((v value-vector) stream)
  (print-unreadable-object (v stream :type t)
    (format stream "~D~:[ boxed~; flat~]" (value-vector-length v) (flat-p v))))
