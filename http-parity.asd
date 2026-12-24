(defsystem "http-parity"
  :version "0.1.2"
  :description "Demo/test: cl-stack-http feature parity vs requests/httpx (async preferred)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("cl-stack-http"
               "http-backend-async"
               "event-protocol"
               "http-protocol"
               (:version "encoding-protocol" "0.7.0")
               (:version "json-protocol" "0.3.0")
               "json-backend-jzon"
               (:version "crypto-protocol" "0.5.1")
               (:version "crypto-backend-ironclad" "0.4.0")
               (:version "secrets-protocol" "0.1.3")
               "alexandria"
               "blackbird"
               "bordeaux-threads"
               "usocket"
               "quri"
               (:version "rove" "0.15.1"))
  :properties
  (:cl-repo
   (:ci (:with ("cl-stack-ssl" "http-encoding-chipz" "http-encoding-brotli"
                "http-encoding-zstd" "cl-stack-brotli" "cl-stack-zstd")

         :load-before-test ("cl+ssl" "cl-stack-ssl" "http-backend-async" "cl-stack-http")
         :record-versions (("cl-stack-ssl" . "CL_STACK_SSL_VERSION")
                           ("http-protocol" . "HTTP_PROTOCOL_VERSION")
                           ("cl-stack-http" . "CL_STACK_HTTP_VERSION")
                           ("http-backend-async" . "HTTP_BACKEND_ASYNC_VERSION")))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo-api")
               (:file "fixture")
               (:file "harness")
               (:file "demo")
               (:file "finance-demo")
               (:file "report"))
  :in-order-to ((test-op (test-op "http-parity/tests"))))

(defsystem "http-parity/tests"
  :depends-on ("http-parity" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "verbs")
               (:file "params")
               (:file "json")
               (:file "session")
               (:file "auth")
               (:file "redirect")
               (:file "encoding")
               (:file "stream")
               (:file "files")
               (:file "status")
               (:file "socks")
               (:file "demo")
               (:file "finance-demo"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "http-parity tests failed"))))
