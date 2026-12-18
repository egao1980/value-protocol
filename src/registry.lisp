(in-package #:value-protocol)

;;; What the macros know about each record type, at compile time and at load time.

(defstruct (field (:copier nil))
  (name nil :type symbol :read-only t)
  (type t :read-only t)
  (default nil :read-only t)
  ;; :leaf (number or character with a specialised array), :record, :boxed
  (kind :boxed :type keyword :read-only t))

(defstruct (leaf (:copier nil))
  (path nil :type list :read-only t)       ; field names from the top record
  (type t :read-only t)
  (element-type t :read-only t)
  (column 0 :type fixnum)
  (offset 0 :type fixnum))

(defstruct (record-info (:copier nil))
  (name nil :type symbol :read-only t)
  (spec nil :type list :read-only t)       ; ((name default type) ...), for redefinition checks
  (intern nil :read-only t)
  (fields nil :type list :read-only t)
  (leaves nil :type list :read-only t)     ; NIL when the record is not flat
  (columns nil :type list :read-only t)    ; ((element-type . stride) ...)
  (flat nil :read-only t))

(defvar *records* (make-hash-table :test 'eq))
(defvar *readers* (make-hash-table :test 'eq)
  "Reader function name -> (record . field).")
(defvar *vref-accessors* (make-hash-table :test 'eq)
  "Typed vref function name -> record.")

(defvar *pending-record* nil
  "The record a DEFINE-VALUE-RECORD form is expanding, before it is registered.")

(defun find-record (name &optional (errorp t))
  (or (and *pending-record* (eq name (record-info-name *pending-record*)) *pending-record*)
      (and (symbolp name) (values (gethash name *records*)))
      (and errorp (error 'unknown-record :name name))))

(defun find-field (record-name field-name)
  (find field-name (record-info-fields (find-record record-name)) :key #'field-name))

(defun binding-pairs (info bindings)
  "((variable field) ...) for the BINDINGS of WITH-VALUE and DO-VALUE-VECTOR.
A field is named by its own symbol, or by a symbol with the same name from
another package."
  (loop for binding in bindings
        for (variable given) = (if (consp binding) binding (list binding binding))
        for fields = (record-info-fields info)
        for field = (or (find given fields :key #'field-name)
                        (find (string given) fields :key #'field-name :test #'string=))
        do (unless field
             (error "~S is not a field of ~S." given (record-info-name info)))
        collect (list variable (field-name field))))

(defun sym (like control &rest args)
  "A symbol in the package of LIKE."
  (intern (apply #'format nil control args) (symbol-package like)))

(defun reader-name (record field) (sym record "~A-~A" record field))
(defun slot-reader-name (record field) (sym record "%~A-~A" record field))
(defun vector-name (record) (sym record "~A-VECTOR" record))
(defun vref-name (record) (sym record "~A-VREF" record))
(defun vset-name (record) (sym record "~A-VSET" record))
(defun column-name (record k) (sym record "%~A-VECTOR-C~D" record k))
(defun with-name (record) (sym record "~A-WITH" record))
(defun equal-name (record) (sym record "~A=" record))
(defun hash-name (record) (sym record "~A-HASH" record))

(defun leaf-type-p (type)
  (and (not (member type '(t nil)))
       (subtypep type '(or number character))
       (not (eq t (upgraded-array-element-type type)))))

(defun storage-type (type)
  "The array element type a leaf of TYPE is stored in.
An integer type takes whole bytes, and the signed type of its width when it
fits, so small signed and unsigned fields of one record share a column."
  (let ((upgraded (upgraded-array-element-type type)))
    (or (and (subtypep type 'integer)
             (loop for width in '(8 16 32 64)
                   do (dolist (candidate `((signed-byte ,width) (unsigned-byte ,width)))
                        (let ((stored (upgraded-array-element-type candidate)))
                          ;; only where the implementation has that exact array
                          (when (and (subtypep type candidate)
                                     (subtypep stored candidate))
                            (return-from storage-type stored))))))
        upgraded)))

(defun classify-type (type)
  (cond ((and (symbolp type) (find-record type nil)) :record)
        ((leaf-type-p type) :leaf)
        (t :boxed)))

(defun compute-leaves (fields)
  "Flattened leaves of FIELDS, or :BOXED when some field cannot be stored flat."
  (let ((leaves '()))
    (dolist (f fields (nreverse leaves))
      (ecase (field-kind f)
        (:boxed (return :boxed))
        (:leaf (push (make-leaf :path (list (field-name f))
                                :type (field-type f)
                                :element-type (storage-type (field-type f)))
                     leaves))
        (:record
         (let ((inner (find-record (field-type f))))
           (unless (record-info-flat inner) (return :boxed))
           (dolist (l (record-info-leaves inner))
             (push (make-leaf :path (cons (field-name f) (leaf-path l))
                              :type (leaf-type l)
                              :element-type (leaf-element-type l))
                   leaves))))))))

(defun assign-columns (leaves)
  "Give each leaf a column and an offset. Returns ((element-type . stride) ...)."
  (let ((columns '()))
    (dolist (l leaves)
      (let ((col (assoc (leaf-element-type l) columns :test #'equal)))
        (unless col
          (setf col (cons (leaf-element-type l) 0)
                columns (append columns (list col))))
        (setf (leaf-column l) (position col columns)
              (leaf-offset l) (cdr col))
        (incf (cdr col))))
    columns))

(defun compute-record-info (name spec intern)
  (let* ((fields (loop for (fname default type) in spec
                       collect (make-field :name fname :type type :default default
                                           :kind (classify-type type))))
         (leaves (compute-leaves fields))
         (flat (and (listp leaves) (not (null leaves)))))
    (make-record-info :name name :spec spec :intern intern :fields fields
                      :leaves (and flat leaves)
                      :columns (and flat (assign-columns leaves))
                      :flat flat)))

(defun register-record (name spec intern)
  "Record NAME in the registry. A change of slots signals RECORD-REDEFINITION."
  (let ((old (find-record name nil)))
    (when (and old (not (equal (record-info-spec old) spec)))
      (restart-case (error 'record-redefinition :name name
                                                :old-slots (record-info-spec old)
                                                :new-slots spec)
        (continue ()
          :report "Redefine the record."
          nil)))
    (let ((info (compute-record-info name spec intern)))
      (setf (gethash name *records*) info)
      (dolist (f (record-info-fields info))
        (setf (gethash (reader-name name (field-name f)) *readers*)
              (cons name (field-name f))))
      (setf (gethash (vref-name name) *vref-accessors*) name)
      info)))

(defun record-fields (name)
  "Field names of the value record type NAME."
  (mapcar #'field-name (record-info-fields (find-record name))))

;;; Flat places: a typed vref form, or a reader applied to a flat place.

(defun local-function-p (name env)
  "True when NAME is known to be a local function or macro in ENV. Only SBCL
and CCL can tell; elsewhere the answer is always false."
  (declare (ignorable name env))
  #+sbcl (nth-value 1 (sb-cltl2:function-information name env))
  #+ccl (nth-value 1 (ccl:function-information name env))
  #-(or sbcl ccl) nil)

(defun resolve-flat-place (form &optional env)
  "When FORM reads an element (or a nested record field of one) from a typed
value vector, return the record type, the vector form, the index form and the
field path. Macros and symbol macros in FORM are expanded to find out."
  (loop
    (loop while (and (consp form) (eq (car form) 'the) (= (length form) 3))
          do (setf form (third form)))
    (cond ((and (consp form) (symbolp (car form))
                (not (local-function-p (car form) env))
                (or (gethash (car form) *vref-accessors*)
                    (gethash (car form) *readers*)))
           (return))
          ((or (symbolp form)
               (and (consp form) (symbolp (car form)) (macro-function (car form) env)))
           (multiple-value-bind (expansion expanded) (macroexpand-1 form env)
             (if expanded
                 (setf form expansion)
                 (return-from resolve-flat-place nil))))
          (t (return-from resolve-flat-place nil))))
  (let ((vector-type (gethash (car form) *vref-accessors*))
        (reader (gethash (car form) *readers*)))
    (cond ((and vector-type (= (length form) 3))
           (values vector-type (second form) (third form) '()))
          ((and reader (= (length form) 2))
           (destructuring-bind (record . field) reader
             (when (eq :record (field-kind (find-field record field)))
               (multiple-value-bind (top v i path) (resolve-flat-place (second form) env)
                 (when top
                   (values top v i (append path (list field)))))))))))

(defun path-field (info path)
  "The field descriptor at PATH below the record INFO."
  (let ((field nil))
    (dolist (step path field)
      (setf field (find step (record-info-fields info) :key #'field-name)
            info (and (eq :record (field-kind field))
                      (find-record (field-type field)))))))

(defmacro index-fixnum (form)
  "FORM, an index computed from a fixnum index and a stride, declared a fixnum.
ABCL checks a safe (THE FIXNUM ...) with a slow generic type test, about 30 ns
a cell, and its arithmetic on fixnums needs no declaration, so there FORM is
left as it is. The AREF that takes the index checks it in every case."
  #+abcl form
  #-abcl `(the fixnum ,form))

(defun cell-index (info leaf i)
  "Form for the index of LEAF of element I within its column."
  (let ((stride (cdr (nth (leaf-column leaf) (record-info-columns info)))))
    (cond ((= stride 1) i)
          ((zerop (leaf-offset leaf)) `(index-fixnum (* ,i ,stride)))
          (t `(index-fixnum (+ (index-fixnum (* ,i ,stride)) ,(leaf-offset leaf)))))))

(defun integer-bounds (type)
  "Lower and upper bound of the integer TYPE when it is written as a range
(UNSIGNED-BYTE n, SIGNED-BYTE n, INTEGER lo hi, MOD n, BIT) within fixnums,
else NIL."
  (multiple-value-bind (low high)
      (cond ((eq type 'bit) (values 0 1))
            ((atom type) nil)
            ((and (eq (first type) 'unsigned-byte) (integerp (second type)))
             (values 0 (1- (expt 2 (second type)))))
            ((and (eq (first type) 'signed-byte) (integerp (second type)))
             (values (- (expt 2 (1- (second type)))) (1- (expt 2 (1- (second type))))))
            ((and (eq (first type) 'mod) (integerp (second type)))
             (values 0 (1- (second type))))
            ((and (eq (first type) 'integer) (integerp (second type)) (integerp (third type)))
             (values (second type) (third type))))
    (and low
         (typep low 'fixnum) (typep high 'fixnum)
         (values low high))))

(defun type-test-form (type value)
  "Form true when VALUE (a variable) is of TYPE. A fixnum range is tested with
comparisons: ABCL runs TYPEP of a compound type through its generic type test,
about 80 ns a call."
  (multiple-value-bind (low high) (integer-bounds type)
    (if low
        ;; no THE FIXNUM: on ABCL that is the slow test again
        `(and (typep ,value 'fixnum) (<= ,low ,value ,high))
        `(typep ,value ',type))))

(defmacro loop-cell (type column index)
  "A cell of TYPE in COLUMN, for a loop that checked its range once: a read
skips the bounds check, a write checks the bounds and the type. A macro: some
compilers do not inline a function across files."
  ;; CCL can keep a double unboxed when THE wraps the local declaration.
  #+ccl
  `(the ,type (locally (declare (optimize (safety 0)))
                (aref ,column ,index)))
  ;; Other compilers can use the type guaranteed by checked writes.
  #-ccl
  `(locally (declare (optimize (safety 0)))
     (the ,type (aref ,column ,index))))

(define-setf-expander loop-cell (type column index)
  ;; TYPE is not a form, so DEFSETF would not do
  (let ((c (gensym "COLUMN")) (i (gensym "INDEX")) (v (gensym "VALUE")))
    (values (list c i) (list column index) (list v)
            `(progn
               (unless ,(type-test-form type v)
                 (error 'type-error :datum ,v :expected-type ',type))
               (setf (aref ,c ,i) ,v))
            `(loop-cell ,type ,c ,i))))

(defvar *column-variables* nil
  "(vector-variable . ((column . variable) ...)) while WITH-COLUMN-VARIABLES
builds a form: cells of that vector are read from the variables.")

(defun cell-form (info leaf v i)
  (let* ((k (leaf-column leaf))
         (variable (and (eq v (car *column-variables*))
                        (cdr (assoc k (cdr *column-variables*))))))
    `(aref ,(or variable `(,(column-name (record-info-name info) k) ,v))
           ,(cell-index info leaf i))))

(defun call-with-column-variables (info v function)
  "A form that binds each column of the flat vector V (a variable) once, then
runs the form FUNCTION returns, whose cells of V read those variables. ABCL
calls the structure accessor of a column each time: a record store of four
bytes ran three to four times slower. The variables are not declared: the
slot type already says it, and ECL checks a declared array type at the binding
(a store of four bytes ran 1.5 times slower)."
  (let* ((columns (record-info-columns info))
         (variables (loop for nil in columns collect (gensym "COLUMN"))))
    `(let ,(loop for k from 0
                 for variable in variables
                 collect `(,variable (,(column-name (record-info-name info) k) ,v)))
       (declare (ignorable ,@variables))
       ,(let ((*column-variables*
                (cons v (loop for k from 0 for variable in variables
                              collect (cons k variable)))))
          (funcall function)))))

(defmacro with-column-variables ((info v) &body body)
  "See CALL-WITH-COLUMN-VARIABLES. BODY returns a form."
  `(call-with-column-variables ,info ,v (lambda () ,@body)))

(defun find-leaf (info path)
  (find path (record-info-leaves info) :key #'leaf-path :test #'equal))

(defun read-form (info path v i)
  "Form that reads the value at PATH of element I of the flat vector V.
V and I must be variables."
  (flet ((build (record-name prefix)
           `(,record-name
             ,@(loop for f in (record-info-fields (find-record record-name))
                     collect (read-form info (append prefix (list (field-name f))) v i)))))
    (if (null path)
        (build (record-info-name info) '())
        (let ((field (path-field info path)))
          (ecase (field-kind field)
            (:leaf (let ((leaf (find-leaf info path)))
                     `(the ,(leaf-type leaf) ,(cell-form info leaf v i))))
            (:record (build (field-type field) path)))))))

(defun write-form (info path v i value)
  "Form that stores VALUE (a form, evaluated once) at PATH of element I of V."
  (flet ((spread (record-name prefix)
           (let ((g (gensym "VALUE")))
             `(let ((,g ,value))
                ,@(loop for f in (record-info-fields (find-record record-name))
                        collect (write-form info (append prefix (list (field-name f))) v i
                                            `(,(reader-name record-name (field-name f)) ,g)))
                nil))))
    (if (null path)
        (spread (record-info-name info) '())
        (let ((field (path-field info path)))
          (ecase (field-kind field)
            (:leaf (let ((leaf (find-leaf info path)))
                     ;; the array only checks its own element type
                     `(setf ,(cell-form info leaf v i) (the ,(leaf-type leaf) ,value))))
            (:record (spread (field-type field) path)))))))

(defun constructor-call-p (form record-name env)
  "True when FORM is written as a call of the positional constructor of RECORD-NAME."
  (and (consp form)
       (eq (car form) record-name)
       (not (local-function-p record-name env))
       (= (length (cdr form))
          (length (record-info-fields (find-record record-name))))))

(defun flatten-store (info path value v i env)
  "Bindings and store forms that put VALUE (a form) at PATH of element I of V.
A constructor call in VALUE is opened: its arguments go to the storage and no
record is built. Every value form is evaluated once, in order, before any store."
  (let ((field (path-field info path)))
    (cond ((eq :leaf (field-kind field))
           (let ((g (gensym (symbol-name (field-name field)))))
             ;; checked here, so a bad value stops the store before it starts
             (values (list (list g `(the ,(field-type field) ,value)))
                     (list (write-form info path v i g)))))
          ((constructor-call-p value (field-type field) env)
           (let ((bindings '()) (stores '()))
             (loop for f in (record-info-fields (find-record (field-type field)))
                   for argument in (cdr value)
                   do (multiple-value-bind (b s)
                          (flatten-store info (append path (list (field-name f))) argument v i env)
                        (setf bindings (append bindings b)
                              stores (append stores s))))
             (values bindings stores)))
          (t
           (let ((g (gensym (symbol-name (field-name field)))))
             (values (list (list g `(the ,(field-type field) ,value)))
                     (list (write-form info path v i g))))))))
