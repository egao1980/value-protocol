(in-package #:value-protocol)

(define-condition value-record-error (error) ()
  (:documentation "Parent of every error this library signals."))

(define-condition unknown-record (value-record-error)
  ((name :initarg :name :reader unknown-record-name))
  (:report (lambda (c s)
             (format s "~S is not a value record type." (unknown-record-name c)))))

(define-condition record-redefinition (value-record-error)
  ((name :initarg :name :reader record-redefinition-name)
   (old-slots :initarg :old-slots :reader record-redefinition-old-slots)
   (new-slots :initarg :new-slots :reader record-redefinition-new-slots))
  (:report (lambda (c s)
             (format s "Value record ~S is redefined with other slots.~@
                        Old: ~S~%New: ~S~@
                        Live value vectors of the old type keep the old layout."
                     (record-redefinition-name c)
                     (record-redefinition-old-slots c)
                     (record-redefinition-new-slots c)))))
