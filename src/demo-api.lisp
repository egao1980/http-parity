(in-package #:http-parity)

;;; Tiny in-memory catalog API for the realistic demo app.
;;; Mounted under /api/* on the parity fixture.

(defvar *demo-users*
  '(("demo" . "s3cret")
    ("alice" . "wonderland"))
  "username → password for /api/login.")

(defvar *demo-tokens* (make-hash-table :test #'equal)
  "bearer token → username")

(defvar *demo-items* nil
  "Alist id → plist (:id :title :bytes).")

(defvar *demo-next-id* 1)

(defun reset-demo-api ()
  (clrhash *demo-tokens*)
  (setf *demo-items* nil
        *demo-next-id* 1)
  ;; seed catalog
  (demo-api-put-item "readme" (encoding-protocol:encode "http-parity demo catalog v1"))
  (demo-api-put-item "sample.bin" (make-array 64 :element-type '(unsigned-byte 8)
                                              :initial-contents
                                              (loop for i below 64 collect (mod (* i 3) 256))))
  (values))

(defun demo-api-put-item (title octets)
  (let* ((id *demo-next-id*)
         (entry (list :id id :title title :bytes octets)))
    (incf *demo-next-id*)
    (push (cons id entry) *demo-items*)
    entry))

(defun demo-api-find (id)
  (cdr (assoc id *demo-items* :test #'eql)))

;;; JSON in and out through json-protocol. Objects with a fixed member order
;;; are alists; an empty object is an empty hash-table.

(defun %json-octets (value)
  (json-protocol:encode-to-octets value))

(defun %json-response (status value)
  (values status '(("content-type" . "application/json")) (%json-octets value)))

(defun %json-body (octets)
  "Request body OCTETS as a JSON object (hash-table), or NIL."
  (let ((v (and octets (plusp (length octets))
                (handler-case (json-protocol:decode-octets octets)
                  ((or json-protocol:json-error encoding-protocol:encoding-error) () nil)))))
    (and (hash-table-p v) v)))

(defun %json-get (object key)
  "String member KEY of OBJECT (from %JSON-BODY), or NIL."
  (let ((v (and object (gethash key object))))
    (and (stringp v) v)))

(defun %item-json (entry)
  (list (cons "id" (getf entry :id))
        (cons "title" (getf entry :title))
        (cons "size" (length (getf entry :bytes)))))

(defun %bearer-user (headers)
  (let ((auth (%header headers "authorization")))
    (when (and auth (>= (length auth) 7)
               (string-equal "bearer " auth :end2 7))
      (gethash (string-trim '(#\Space) (subseq auth 7)) *demo-tokens*))))

(defun %require-auth (headers)
  (or (%bearer-user headers)
      (return-from %require-auth
        (values 401
                '(("content-type" . "application/json")
                  ("www-authenticate" . "Bearer"))
                (%json-octets (list (cons "error" "unauthorized")))))))

(defun %demo-api-handler (method path headers body)
  "Handle /api/* — returns NIL if not an API path."
  (multiple-value-bind (path* query) (%query path)
    (declare (ignore query))
    (unless (and (>= (length path*) 4)
                 (string= (subseq path* 0 4) "/api"))
      (return-from %demo-api-handler (values nil nil nil)))
    (cond
      ;; POST /api/login  {"username","password"} → {"token","user"}
      ((and (eq method :post) (string= path* "/api/login"))
       (let* ((json (%json-body body))
              (user (%json-get json "username"))
              (pass (%json-get json "password"))
              (ok (and user pass (equal pass (cdr (assoc user *demo-users* :test #'string=))))))
         (if ok
             (let ((token (format nil "tok-~A-~A" user (secrets-protocol:token-hex 16))))
               (setf (gethash token *demo-tokens*) user)
               (%json-response 200 (list (cons "token" token) (cons "user" user))))
             (%json-response 401 (list (cons "error" "invalid credentials"))))))

      ;; GET /api/catalog
      ((and (eq method :get) (string= path* "/api/catalog"))
       (multiple-value-bind (user status hdrs body*)
           (let ((u (%bearer-user headers)))
             (if u
                 (values u nil nil nil)
                 (values nil 401
                         '(("content-type" . "application/json"))
                         (%json-octets (list (cons "error" "unauthorized"))))))
         (declare (ignore user))
         (when status (return-from %demo-api-handler (values status hdrs body*)))
         (%json-response 200
                         (list (cons "items"
                                     (map 'vector (lambda (pair) (%item-json (cdr pair)))
                                          (reverse *demo-items*)))))))

      ;; POST /api/catalog  {"title":"...","data":"..."}  data = utf8 text for demo
      ((and (eq method :post) (string= path* "/api/catalog"))
       (unless (%bearer-user headers)
         (return-from %demo-api-handler
           (values 401 '(("content-type" . "application/json"))
                   (%json-octets (list (cons "error" "unauthorized"))))))
       (let* ((json (%json-body body))
              (title (or (%json-get json "title") "untitled"))
              (data (or (%json-get json "data") ""))
              (entry (demo-api-put-item title (encoding-protocol:encode data))))
         (%json-response 201 (%item-json entry))))

      ;; GET /api/catalog/:id
      ((and (eq method :get)
            (>= (length path*) 13)
            (string= (subseq path* 0 13) "/api/catalog/")
            (not (search "/blob" path*)))
       (unless (%bearer-user headers)
         (return-from %demo-api-handler
           (values 401 '(("content-type" . "application/json"))
                   (%json-octets (list (cons "error" "unauthorized"))))))
       (let* ((id (parse-integer (subseq path* 13) :junk-allowed t))
              (entry (and id (demo-api-find id))))
         (if entry
             (%json-response 200 (%item-json entry))
             (%json-response 404 (list (cons "error" "not found"))))))

      ;; GET /api/catalog/:id/blob
      ((and (eq method :get)
            (>= (length path*) 18)
            (string= (subseq path* 0 13) "/api/catalog/")
            (let ((rest (subseq path* 13)))
              (and (find #\/ rest) (string= (subseq rest (1+ (position #\/ rest))) "blob"))))
       (unless (%bearer-user headers)
         (return-from %demo-api-handler
           (values 401 '(("content-type" . "application/json"))
                   (%json-octets (list (cons "error" "unauthorized"))))))
       (let* ((slash (position #\/ path* :start 13))
              (id (parse-integer (subseq path* 13 slash) :junk-allowed t))
              (entry (and id (demo-api-find id))))
         (if entry
             (values 200
                     (list (cons "content-type" "application/octet-stream")
                           (cons "content-disposition"
                                 (format nil "attachment; filename=\"~A\""
                                         (getf entry :title))))
                     (getf entry :bytes))
             (%json-response 404 (list (cons "error" "not found"))))))

      (t
       (%json-response 404 (list (cons "error" "unknown api route")))))))
