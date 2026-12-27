(in-package #:value-protocol)

;;; Type checks in constructors. CLHS leaves open what a DEFSTRUCT constructor
;;; does with a value that is not of its slot's :TYPE. SBCL, CCL and ECL signal
;;; a TYPE-ERROR; ABCL and Miser store the value. DEFINE-VALUE-RECORD and
;;; DEFINE-CHECKED-STRUCT signal on every Lisp: where the host checks, they
;;; expand to a plain DEFSTRUCT, elsewhere the constructors check.

(defun host-checks-slot-types-p (name slots)
  "True where the DEFSTRUCT constructors of NAME refuse a value of the wrong
type themselves. CCL does, except for a slot whose type names the structure
being defined: any NAME inside the SLOTS counts as that (at worst, one check too
many). ECL gets the same rule, untested."
  (declare (ignorable name slots))
  #+sbcl t
  #+(or ccl ecl) (labels ((inside-p (tree)
                            (if (consp tree)
                                (or (inside-p (car tree)) (inside-p (cdr tree)))
                                (eq tree name))))
                   (not (inside-p slots)))
  #-(or sbcl ccl ecl) nil)

(defun type-check-forms (types values)
  "Forms that signal a TYPE-ERROR unless each of VALUES (forms without side
effects) is of its type."
  (loop for type in types
        for value in values
        unless (eq type t)
          collect `(let ((value ,value))
                     (unless ,(type-test-form type 'value)
                       (error 'type-error :datum value :expected-type ',type)))))

(defun unchecked-name (constructor)
  "The DEFSTRUCT constructor behind the checking function CONSTRUCTOR."
  (sym constructor "%UNCHECKED-~A" constructor))

(defgeneric check-slot-types (structure)
  (:documentation "STRUCTURE, or a TYPE-ERROR when a slot holds a value that is
not of its :TYPE. One method per checked structure type.")
  (:method (structure) structure))

(defun option-name (option)
  (if (consp option) (first option) option))

(defun constructor-options (name options)
  "((constructor [lambda-list]) ...) that the DEFSTRUCT OPTIONS of NAME ask for."
  (let ((given (remove :constructor options :key #'option-name :test-not #'eq))
        (default (sym name "MAKE-~A" name)))
    (if (null given)
        (list (list default))
        (loop for option in given
              for arguments = (and (consp option) (rest option))
              if (null arguments) collect (list default)
                else if (first arguments) collect arguments))))

(defun accessor-prefix (name options)
  (let ((option (find :conc-name options :key #'option-name)))
    (cond ((null option) (format nil "~A-" name))
          ((and (consp option) (second option)) (string (second option)))
          (t ""))))

(defun checked-struct-form (name options slots)
  "The expansion of DEFINE-CHECKED-STRUCT where DEFSTRUCT does not check."
  (let* ((constructors (constructor-options name options))
         (prefix (accessor-prefix name options))
         (include (find :include options :key #'option-name))
         (typed (loop for slot in (append (and (consp include) (cddr include))
                                          (if (stringp (first slots)) (rest slots) slots))
                      for type = (if (consp slot) (getf (cddr slot) :type t) t)
                      unless (eq type t)
                        collect (cons (first slot) type))))
    `(progn
       (defstruct (,name ,@(remove :constructor options :key #'option-name)
                         ,@(if constructors
                               (loop for (constructor . lambda-list) in constructors
                                     collect `(:constructor ,(unchecked-name constructor)
                                                            ,@lambda-list))
                               '((:constructor nil))))
         ,@slots)
       (defmethod check-slot-types ((structure ,name))
         ,@(type-check-forms
            (mapcar #'cdr typed)
            (loop for (slot) in typed
                  collect `(,(intern (concatenate 'string prefix (symbol-name slot)))
                            structure)))
         (call-next-method))
       ,@(loop for (constructor) in constructors
               collect `(defun ,constructor (&rest arguments)
                          (check-slot-types
                           (apply #',(unchecked-name constructor) arguments))))
       ',name)))

(defmacro define-checked-struct (name-and-options &body slots)
  "DEFSTRUCT whose constructors check the slot types on every Lisp.

  (define-checked-struct (tempo (:constructor make-tempo))
    (bpm 120 :type (real (0)) :read-only t))

  (make-tempo :bpm 0)  signals a TYPE-ERROR

Takes what DEFSTRUCT takes, but no (:TYPE ...) representation. Every
constructor checks, included slots too when the included structure is a
checked one. (SETF accessor) and #S(...) check only as far as the Lisp does."
  (destructuring-bind (name &rest options)
      (if (consp name-and-options) name-and-options (list name-and-options))
    (check-type name symbol)
    (when (find :type options :key #'option-name)
      (error "DEFINE-CHECKED-STRUCT ~S: a (:TYPE ...) representation has no type to check." name))
    (if (host-checks-slot-types-p name slots)
        `(defstruct ,name-and-options ,@slots)
        (checked-struct-form name options slots))))
