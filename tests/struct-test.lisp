(in-package #:value-protocol/tests)

;;; DEFINE-CHECKED-STRUCT: DEFSTRUCT whose constructors refuse a value that is
;;; not of its slot's :TYPE, on every Lisp (#18, music-theory#43,
;;; engrave-protocol#4).

(define-checked-struct tempo-mark
  "No options: MAKE-TEMPO-MARK."
  (bpm 120 :type (real (0)) :read-only t)
  (unit 1/4 :type rational :read-only t)
  note)

(define-checked-struct (page (:constructor make-page (&key number systems))
                             (:constructor page (number &optional (systems '(:all))))
                             (:conc-name pg-)
                             (:copier nil))
  (number 1 :type (integer 1) :read-only t)
  (systems '() :type list :read-only t))

(define-checked-struct (titled-page (:include page (number 2)))
  (title nil :type (or null string)))

(define-checked-struct (bare (:constructor nil))
  (x 0 :type fixnum))

(define-checked-struct numeral
  (degree 1 :type (integer 1 7) :read-only t)
  (applied-to nil :type (or null numeral) :read-only t))

(define-value-record chain
  (label 0 :type fixnum)
  (next nil :type (or null chain)))

(defun call (name &rest arguments)
  "NAME applied at run time: the compiler sees no wrong constant."
  (apply (symbol-function name) arguments))

(deftest checked-struct-is-a-defstruct
  (let ((mark (make-tempo-mark :bpm 90)))
    (ok (tempo-mark-p mark))
    (ok (eql 90 (tempo-mark-bpm mark)))
    (ok (eql 1/4 (tempo-mark-unit mark)) "default")
    (ok (equalp mark (copy-tempo-mark mark))))
  (ok (equal "No options: MAKE-TEMPO-MARK." (documentation 'tempo-mark 'structure)))
  (ok (equal '(1 (:all)) (let ((p (page 1))) (list (pg-number p) (pg-systems p)))))
  (ok (eql 3 (pg-number (make-page :number 3))))
  (ok (equalp '(2 "t")
              (let ((p (make-titled-page :title "t"))) (list (pg-number p) (titled-page-title p))))
      "an included slot takes its new default")
  (ng (fboundp 'copy-page))
  (ng (fboundp 'make-bare)))

(deftest checked-struct-reads-back
  (let ((mark (make-tempo-mark :bpm 90)))
    (ok (equalp mark (with-standard-io-syntax
                       (let ((*package* (find-package '#:value-protocol/tests)))
                         (read-from-string (prin1-to-string mark))))))))

(deftest checked-struct-refuses-wrong-types
  (ok (signals (call 'make-tempo-mark :bpm 0) 'type-error) "out of range")
  (ok (signals (call 'make-tempo-mark :unit "1/4") 'type-error))
  (ok (signals (call 'make-page :number 0) 'type-error))
  (ok (signals (call 'page 1 :all) 'type-error) "a BOA constructor")
  (ok (signals (call 'make-titled-page :title 1) 'type-error))
  (ok (signals (call 'make-titled-page :number 0) 'type-error) "an included slot")
  (ok (make-tempo-mark :note (call 'list 1)) "no :TYPE, no check"))

(deftest value-record-constructors-refuse-wrong-types
  (ok (signals (call 'point 1 2) 'type-error))
  (ok (signals (call 'make-point :y 2) 'type-error))
  (ok (signals (call 'point-with (point 1d0 2d0) :x 1) 'type-error))
  (ok (signals (call 'segment 1 (point 1d0 2d0)) 'type-error) "a nested record")
  (ok (signals (call 'token "word" 1) 'type-error) "interned")
  (ok (signals (call 'make-token :id -1) 'type-error))
  (ok (signals (call 'note 7 0 4 64 0) 'type-error) "out of range")
  (ok (signals (call 'named 1 (point 1d0 2d0)) 'type-error) "a boxed field"))

(deftest a-slot-of-the-type-being-defined-is-checked
  ;; CCL leaves such a slot unchecked: the type is unknown while it compiles
  (ok (make-numeral :degree 5 :applied-to (make-numeral :degree 2)))
  (ok (signals (call 'make-numeral :applied-to "V") 'type-error))
  (ok (chain 1 (chain 2 nil)))
  (ok (signals (call 'chain 1 2) 'type-error))
  (ok (signals (call 'make-chain :next 2) 'type-error)))
