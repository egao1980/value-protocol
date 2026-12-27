(in-package #:value-protocol)

(defgeneric value-record-p (object)
  (:documentation "True when OBJECT is an instance of a value record type.")
  (:method (object) (declare (ignore object)) nil))

(defgeneric with (record &rest updates)
  (:documentation "A record like RECORD with the given fields replaced:
(with p :x 1d0). The typed function (POINT-WITH) is faster."))

(defun parse-slot (slot)
  "(name default type) from NAME or (NAME [DEFAULT] &key TYPE)."
  (if (symbolp slot)
      (list slot nil t)
      (destructuring-bind (name &optional default &rest options) slot
        (check-type name symbol)
        (destructuring-bind (&key (type t)) options
          (list name default type)))))

(defun field-equal-form (field a b)
  (ecase (field-kind field)
    (:leaf `(eql ,a ,b))
    (:record `(,(equal-name (field-type field)) ,a ,b))
    (:boxed `(value= ,a ,b))))

(defun field-hash-form (field value)
  (ecase (field-kind field)
    (:leaf `(sxhash ,value))
    (:record `(,(hash-name (field-type field)) ,value))
    (:boxed `(value-hash ,value))))

(defun hash-form (info value-forms)
  "Hash of a record of type INFO whose field values are VALUE-FORMS."
  (let ((form (logand (sxhash (symbol-name (record-info-name info))) +hash-low-mask+)))
    (loop for field in (record-info-fields info)
          for value in value-forms
          do (setf form `(hash-mix ,form ,(field-hash-form field value))))
    form))

(defun fused-read (field form env)
  "Expansion of a read of FIELD from FORM when FORM is a flat place, else NIL."
  (multiple-value-bind (top v i path) (resolve-flat-place form env)
    (when top
      (let ((info (find-record top)))
        (when (record-info-flat info)
          (let ((vv (gensym "V")) (ii (gensym "I")))
            `(let ((,vv ,v) (,ii ,i))
               (declare (type fixnum ,ii))
               ,(read-form info (append path (list field)) vv ii))))))))

(defun folded-read (record field form env)
  "Expansion of a read of FIELD from FORM when FORM is a literal record or a
constant variable holding one, else NIL."
  (let ((object (cond ((not (find-class record nil)) nil) ; type not known yet at compile time
                      ((typep form record) form)
                      ((and (consp form) (eq (car form) 'quote) (typep (second form) record))
                       (second form))
                      ((and (symbolp form) (constantp form env) (boundp form)
                            (typep (symbol-value form) record))
                       (symbol-value form)))))
    (when object
      `(quote ,(funcall (slot-reader-name record field) object)))))

(defun fused-vset (record form env)
  "Expansion of a -VSET call whose arguments contain constructor calls, else NIL."
  (let ((info (find-record record)))
    (destructuring-bind (vector index &rest values) (cdr form)
      (when (and (record-info-flat info)
                 (= (length values) (length (record-info-fields info)))
                 (loop for f in (record-info-fields info)
                       for value in values
                       thereis (and (eq :record (field-kind f))
                                    (constructor-call-p value (field-type f) env))))
        (let* ((vv (gensym "V")) (ii (gensym "I"))
               (bindings '())
               (stores
                 (with-column-variables (info vv)
                   (let ((stores '()))
                     (loop for f in (record-info-fields info)
                           for value in values
                           do (multiple-value-bind (b s)
                                  (flatten-store info (list (field-name f)) value vv ii env)
                                (setf bindings (append bindings b)
                                      stores (append stores s))))
                     `(progn ,@stores)))))
          `(let* ((,vv ,vector) (,ii ,index) ,@bindings)
             (declare (type ,(vector-name record) ,vv) (type fixnum ,ii))
             ,stores
             (values)))))))

(defun reader-setf-expansion (record field place env)
  "SETF of a field replaces the record held in PLACE with an updated copy.
On a flat place it writes the storage directly."
  (let ((store (gensym "NEW")))
    (multiple-value-bind (top v i path) (resolve-flat-place place env)
      (if (and top (record-info-flat (find-record top)))
          (let ((info (find-record top))
                (vv (gensym "V")) (ii (gensym "I"))
                (full (append path (list field))))
            (values (list vv ii) (list v i) (list store)
                    `(progn ,(write-form info full vv ii store) ,store)
                    (read-form info full vv ii)))
          (multiple-value-bind (temps vals stores setter getter)
              (get-setf-expansion place env)
            (values temps vals (list store)
                    `(let ((,(first stores)
                             (,(with-name record) ,getter
                              ,(intern (symbol-name field) :keyword) ,store)))
                       ,setter
                       ,store)
                    `(,(reader-name record field) ,getter)))))))

(defun vector-definitions (info)
  (let* ((name (record-info-name info))
         (flat (record-info-flat info))
         (vector (vector-name name))
         (vref (vref-name name))
         (vset (vset-name name))
         (field-names (mapcar #'field-name (record-info-fields info)))
         (maker (sym name "MAKE-~A-VECTOR" name))
         (raw-maker (sym name "%MAKE-~A-VECTOR" name))
         (columns (if flat (record-info-columns info) '((t . 1))))
         (column-names (loop for k from 0 below (length columns)
                             collect (column-name name k)))
         (slot-names (loop for k from 0 below (length columns)
                           collect (sym name "C~D" k))))
    `((defstruct (,vector (:include value-vector)
                          (:conc-name ,(sym name "%~A-VECTOR-" name))
                          (:constructor ,raw-maker (length ,@slot-names))
                          (:copier nil))
        ,@(loop for (element-type) in columns
                for slot in slot-names
                collect `(,slot (error "no storage")
                                :type (simple-array ,element-type (*)) :read-only t)))
      (declaim (inline ,vref (setf ,vref) ,vset))
      (defun ,vref (vector index)
        (declare (type ,vector vector) (type fixnum index))
        ,(if flat
             (with-column-variables (info 'vector) (read-form info '() 'vector 'index))
             `(svref (,(first column-names) vector) index)))
      (defun (setf ,vref) (record vector index)
        (declare (type ,name record) (type ,vector vector) (type fixnum index))
        ,(if flat
             (with-column-variables (info 'vector)
               (write-form info '() 'vector 'index 'record))
             `(setf (svref (,(first column-names) vector) index) record))
        record)
      (defun ,vset (%vector %index ,@field-names)
        ,(format nil "Store the ~A with these field values at an index. Builds no record." name)
        (declare (type ,vector %vector) (type fixnum %index)
                 ,@(loop for f in (record-info-fields info)
                         collect `(type ,(field-type f) ,(field-name f))))
        ,@(if flat
              (list (with-column-variables (info '%vector)
                      `(progn ,@(loop for f in field-names
                                      collect (write-form info (list f) '%vector '%index f)))))
              `((setf (svref (,(first column-names) %vector) %index) (,name ,@field-names))))
        (values))
      (define-compiler-macro ,vset (&whole form &rest arguments &environment env)
        (or (and (>= (length arguments) 2) (fused-vset ',name form env))
            form))
      (defun ,maker (length &key (initial-element (,(sym name "MAKE-~A" name))))
        ,(format nil "A vector of LENGTH ~A records, each INITIAL-ELEMENT." name)
        (check-type length (integer 0 ,(floor array-dimension-limit
                                              (max 1 (reduce #'max columns :key #'cdr)))))
        (check-type initial-element ,name)
        (let ((vector (,raw-maker
                       length
                       ,@(loop for (element-type . stride) in columns
                               collect `(make-array (* length ,stride)
                                                    :element-type ',element-type)))))
          (dotimes (i length vector)
            (setf (,vref vector i) initial-element))))
      (defmethod vref ((vector ,vector) index) (,vref vector index))
      (defmethod (setf vref) (record (vector ,vector) index)
        (setf (,vref vector index) record))
      (defmethod make-value-vector ((record-name (eql ',name)) length
                                    &key (initial-element nil initial-element-p))
        (if initial-element-p
            (,maker length :initial-element initial-element)
            (,maker length)))
      (defmethod flat-p ((vector ,vector)) ,flat))))

(defmacro define-value-record (name-and-options &body slots)
  "Define an immutable record type whose instances are values.

  (define-value-record point
    (x 0d0 :type double-float)
    (y 0d0 :type double-float))

  (define-value-record (token :intern t) (kind nil :type symbol) (text \"\"))

Defines, for a record POINT with a field X:
  POINT, MAKE-POINT   positional and keyword constructors
  POINT-P, POINT-X    predicate and reader
  POINT=, POINT-HASH  typed equality and hash (also VALUE=, VALUE-HASH)
  POINT-WITH          updated copy (also WITH)
  POINT-VECTOR, MAKE-POINT-VECTOR, POINT-VREF   flat vector type

The identity of a record is unspecified: do not use EQ on records, unless the
type is defined with :INTERN T. (SETF (POINT-X place) v) stores an updated copy
in PLACE."
  (destructuring-bind (name &key intern) (if (listp name-and-options)
                                             name-and-options
                                             (list name-and-options))
    (check-type name symbol)
    (let* ((documentation (when (stringp (first slots)) (pop slots)))
           (spec (mapcar #'parse-slot slots))
           (info (compute-record-info name spec intern))
           (fields (record-info-fields info))
           (field-names (mapcar #'field-name fields))
           (readers (loop for f in field-names collect (reader-name name f)))
           (slot-readers (loop for f in field-names collect (slot-reader-name name f)))
           (keyword-maker (sym name "MAKE-~A" name))
           (checked (host-checks-slot-types-p name (mapcar #'third spec)))
           (raw-maker (cond (intern (sym name "%~A" name))
                            (checked name)
                            (t (unchecked-name name))))
           (checks (unless checked
                     (type-check-forms (mapcar #'field-type fields) field-names)))
           (table (sym name "%~A-INTERNED" name))
           (predicate (sym name "~A-P" name))
           (equal (equal-name name))
           (hash (hash-name name))
           (with (with-name name)))
      (when (null fields)
        (error "Value record ~S needs at least one field." name))
      (let ((*pending-record* info))
       `(progn
         (eval-when (:compile-toplevel :load-toplevel :execute)
           (register-record ',name ',spec ',intern))
         (declaim (inline ,raw-maker ,@readers ,equal ,with))
         (defstruct (,name (:conc-name ,(sym name "%~A-" name))
                           (:constructor ,raw-maker ,field-names)
                           ,@(unless intern
                               ;; no lambda list: #S needs a default constructor
                               `((:constructor ,(if checked keyword-maker (unchecked-name keyword-maker)))))
                           (:predicate ,predicate)
                           (:copier nil))
           ,@(when documentation (list documentation))
           ,@(loop for f in fields
                   collect `(,(field-name f) ,(field-default f)
                             :type ,(field-type f) :read-only t)))
         #+sbcl (declaim (sb-ext:freeze-type ,name))
         ;; readers
         ,@(loop for f in field-names
                 for reader in readers
                 for slot-reader in slot-readers
                 append
                 `((defun ,reader (record) (,slot-reader record))
                   (define-compiler-macro ,reader (&whole form record &environment env)
                     (or (fused-read ',f record env)
                         (folded-read ',name ',f record env)
                         form))
                   (define-setf-expander ,reader (place &environment env)
                     (reader-setf-expansion ',name ',f place env))))
         ;; equality
         (defun ,equal (a b)
           (declare (type ,name a b))
           (and ,@(loop for f in fields
                        for slot-reader in slot-readers
                        collect (field-equal-form f `(,slot-reader a) `(,slot-reader b)))))
         (defun ,hash (record)
           (declare (type ,name record))
           ,(hash-form info (loop for slot-reader in slot-readers
                                  collect `(,slot-reader record))))
         (defmethod value= ((a ,name) (b ,name)) (,equal a b))
         (defmethod value-hash ((record ,name)) (,hash record))
         (defmethod value-record-p ((record ,name)) t)
         ;; interning
         ,@(cond
             (intern
              `((defvar ,table (make-intern-table))
                (setf (get ',name 'intern-table) ,table)
                (defun ,name ,field-names
                  ,@checks
                  (interning (,table ,(hash-form info field-names) candidate)
                             (and ,@(loop for f in fields
                                          for slot-reader in slot-readers
                                          collect (field-equal-form f `(,slot-reader candidate)
                                                                    (field-name f))))
                             (,raw-maker ,@field-names)))
                (defun ,keyword-maker (&key ,@(loop for f in fields
                                                    collect (list (field-name f) (field-default f))))
                  (,name ,@field-names))
                (defmethod print-object ((record ,name) stream)
                  (let ((values (list ,@(loop for r in slot-readers collect `(,r record)))))
                    (cond ((not *print-readably*)
                           (print-unreadable-object (record stream :type t)
                             (format stream "~{~S~^ ~}" values)))
                          (*read-eval*
                           (format stream "#.~S"
                                   (cons ',name (mapcar (lambda (v) (list 'quote v)) values))))
                          (t (error 'print-not-readable :object record)))))))
             ;; this Lisp's DEFSTRUCT constructors take any value: check in front
             ((not checked)
              `((defun ,name ,field-names
                  ,@checks
                  (,raw-maker ,@field-names))
                (defun ,keyword-maker (&key ,@(loop for f in fields
                                                    collect (list (field-name f) (field-default f))))
                  (,name ,@field-names)))))
         ;; update
         (defun ,with (record &key ,@(loop for f in field-names
                                           for slot-reader in slot-readers
                                           collect `(,f (,slot-reader record))))
           (declare (type ,name record))
           (,name ,@field-names))
         (defmethod with ((record ,name) &rest updates)
           (apply #',with record updates))
         (defmethod make-load-form ((record ,name) &optional environment)
           (declare (ignore environment))
           (list ',name ,@(loop for r in slot-readers
                                collect `(list 'quote (,r record)))))
         ;; flat vectors
         ,@(vector-definitions info)
         ',name)))))

(defmacro with-value ((record-name &rest bindings) form &body body &environment env)
  "Bind fields of the record FORM to variables.

  (with-value (point x (py y)) p (+ x py))

A binding is a field name, or (variable field). A field name may come from
another package. When FORM reads an element of a flat value vector, no record
is built."
  (let* ((info (find-record record-name))
         (pairs (binding-pairs info bindings)))
    (multiple-value-bind (top v i path) (resolve-flat-place form env)
      (if (and top (record-info-flat (find-record top)))
          (let ((vv (gensym "V")) (ii (gensym "I")))
            `(let ((,vv ,v) (,ii ,i))
               (declare (type fixnum ,ii))
               (let ,(loop for (var field) in pairs
                           collect `(,var ,(read-form (find-record top)
                                                      (append path (list field)) vv ii)))
                 ,@body)))
          (let ((g (gensym "RECORD")))
            `(let ((,g ,form))
               (let ,(loop for (var field) in pairs
                           collect `(,var (,(slot-reader-name record-name field) ,g)))
                 ,@body)))))))

(defmacro do-value-vector (((record-name &rest bindings) vector
                            &key index (start 0) end result)
                           &body body)
  "Run BODY for each element of the typed value vector VECTOR.

  (do-value-vector ((point x (py y)) v :index i)
    (incf x py))

A binding is a field name (from any package), or (variable field). Each variable is a place: a
read reads the vector, SETF writes it, and no record is built. INDEX names a
variable bound to the element index; assigning it does not change which
element comes next. START and END bound the range, checked once: reads in the
loop skip the bounds check."
  (let* ((info (find-record record-name))
         (pairs (binding-pairs info bindings))
         (vv (gensym "VECTOR"))
         (ss (gensym "START"))
         (ee (gensym "END"))
         (ii (gensym "INDEX"))
         (columns (if (record-info-flat info)
                      (record-info-columns info)
                      ;; boxed: one simple-vector of records
                      '((t . 1))))
         (column-variables (loop for nil in columns collect (gensym "COLUMN")))
         (used '())
         (places
           (loop for (var field-name) in pairs
                 for field = (find field-name (record-info-fields info) :key #'field-name)
                 collect
                 (cond ((not (record-info-flat info))
                        ;; the record read from the column held in a variable
                        (pushnew 0 used)
                        `(,var (,(reader-name record-name field-name)
                                (svref ,(first column-variables) ,ii))))
                       ((eq :leaf (field-kind field))
                        ;; one column read, the column held in a variable
                        (let* ((leaf (find-leaf info (list field-name)))
                               (k (leaf-column leaf)))
                          (pushnew k used)
                          `(,var (loop-cell ,(leaf-type leaf)
                                            ,(nth k column-variables)
                                            ,(cell-index info leaf ii)))))
                       (t
                        `(,var (,(reader-name record-name field-name)
                                (,(vref-name record-name) ,vv ,ii))))))))
    `(let* ((,vv ,vector)
            (,ss ,start)
            (,ee (or ,end (value-vector-length ,vv)))
            ,@(loop for k in (sort (copy-list used) #'<)
                    collect `(,(nth k column-variables)
                              (,(column-name record-name k) ,vv))))
       (declare (type ,(vector-name record-name) ,vv) (type fixnum ,ss ,ee)
                ,@(loop for k in used
                        collect `(type (simple-array ,(car (nth k columns)) (*))
                                       ,(nth k column-variables))))
       ;; the one range check: reads in the loop are not checked again
       (assert (<= 0 ,ss ,ee (value-vector-length ,vv)) ()
               "Range ~D..~D is outside a vector of ~D elements."
               ,ss ,ee (value-vector-length ,vv))
       (do ((,ii ,ss (1+ ,ii)))
           ((>= ,ii ,ee) ,result)
         (declare (type fixnum ,ii))
         ;; the body gets its own index variable: assigning it cannot move a read
         (let (,@(and index `((,index ,ii))))
           ,@(and index `((declare (type fixnum ,index) (ignorable ,index))))
           (symbol-macrolet ,places
             ,@body))))))
