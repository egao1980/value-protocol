(defsystem "value-protocol"
  :version "0.3.1"
  :description "Immutable value records with structural equality and flat vector storage for cl-stack"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("bordeaux-threads" "trivial-garbage" (:feature :sbcl (:require "sb-cltl2")))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "registry")
               (:file "equality")
               (:file "table")
               (:file "vector")
               (:file "struct")
               (:file "record"))
  :in-order-to ((test-op (test-op "value-protocol/tests"))))

(defsystem "value-protocol/tests"
  :depends-on ("value-protocol" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "record-test")
               (:file "struct-test")
               (:file "vector-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))

(defsystem "value-protocol/bench"
  :depends-on ("value-protocol")
  :pathname "bench"
  :components ((:file "bench")))
