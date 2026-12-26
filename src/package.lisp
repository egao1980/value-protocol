(defpackage #:value-protocol
  (:use #:cl)
  (:export
   ;; records
   #:define-value-record
   #:value-record-p
   #:record-fields
   #:with
   #:with-value
   #:do-value-vector
   #:clear-interned
   ;; equality
   #:value=
   #:value-hash
   ;; value tables
   #:value-table
   #:make-value-table
   #:value-table-get
   #:value-table-remove
   #:value-table-count
   #:value-table-clear
   #:map-value-table
   ;; vectors
   #:value-vector
   #:value-vector-p
   #:value-vector-length
   #:make-value-vector
   #:vref
   #:flat-p
   ;; conditions
   #:value-record-error
   #:unknown-record
   #:unknown-record-name
   #:record-redefinition
   #:record-redefinition-name
   #:record-redefinition-old-slots
   #:record-redefinition-new-slots
   #:define-checked-struct))
