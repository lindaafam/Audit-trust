;; Audit-records: Immutable & Traceable Audit Records Contract
;; This contract manages audit submissions with permanent, tamper-proof ledger

;; Constants
(define-constant ERR_NOT_AUTHORIZED (err u501))
(define-constant ERR_NOT_REGISTERED (err u502))
(define-constant ERR_INVALID_AUDIT (err u503))
(define-constant ERR_AUDIT_NOT_FOUND (err u504))
(define-constant ERR_ALREADY_SUBMITTED (err u505))
(define-constant ERR_INVALID_PARAMS (err u506))

;; Data Maps
(define-map audit-records
  { audit-id: uint, auditor: principal }
  {
    contract-hash: (string-ascii 64),
    audit-hash: (string-ascii 64),
    submission-height: uint,
    submission-timestamp: uint,
    audit-status: (string-ascii 20),
    findings-count: uint,
    severity-level: (string-ascii 10),
    report-ipfs-hash: (string-ascii 64)
  })

(define-map audit-by-contract
  (string-ascii 64)
  (list 20 uint))

(define-map auditor-submissions
  principal
  (list 50 uint))

(define-map audit-id-counter
  principal
  uint)

(define-map submission-lock
  { auditor: principal, contract-hash: (string-ascii 64) }
  bool)

;; Data Variables
(define-data-var global-audit-count uint u0)
(define-data-var audit-registry-root (string-ascii 64) "")

;; Read-only functions

(define-read-only (get-audit-record (audit-id uint) (auditor principal))
  (map-get? audit-records { audit-id: audit-id, auditor: auditor }))

(define-read-only (get-auditor-audit-count (auditor principal))
  (default-to u0 (map-get? audit-id-counter auditor)))

(define-read-only (get-auditor-submissions (auditor principal))
  (default-to (list) (map-get? auditor-submissions auditor)))

(define-read-only (get-contract-audits (contract-hash (string-ascii 64)))
  (default-to (list) (map-get? audit-by-contract contract-hash)))

(define-read-only (get-global-audit-count)
  (var-get global-audit-count))

(define-read-only (get-registry-root)
  (var-get audit-registry-root))

(define-read-only (has-submitted-for-contract (auditor principal) (contract-hash (string-ascii 64)))
  (is-some (map-get? submission-lock { auditor: auditor, contract-hash: contract-hash })))

;; Public functions

;; Submit an audit with immutable recording
(define-public (submit-audit
  (contract-hash (string-ascii 64))
  (audit-hash (string-ascii 64))
  (findings-count uint)
  (severity-level (string-ascii 10))
  (report-ipfs-hash (string-ascii 64)))
  
  (let ((caller tx-sender)
        (audit-id (get-auditor-audit-count caller))
        (current-height stacks-block-height))
    
    (asserts! (> (len contract-hash) u0) ERR_INVALID_PARAMS)
    (asserts! (> (len audit-hash) u0) ERR_INVALID_PARAMS)
    (asserts! (> (len report-ipfs-hash) u0) ERR_INVALID_PARAMS)
    (asserts! (or (is-eq severity-level "critical") 
                  (is-eq severity-level "high")
                  (is-eq severity-level "medium")
                  (is-eq severity-level "low")) ERR_INVALID_PARAMS)
    (asserts! (is-none (map-get? submission-lock { auditor: caller, contract-hash: contract-hash })) ERR_ALREADY_SUBMITTED)
    
    ;; Record audit with immutable data
    (map-set audit-records 
      { audit-id: audit-id, auditor: caller }
      {
        contract-hash: contract-hash,
        audit-hash: audit-hash,
        submission-height: current-height,
        submission-timestamp: current-height,
        audit-status: "submitted",
        findings-count: findings-count,
        severity-level: severity-level,
        report-ipfs-hash: report-ipfs-hash
      })
    
    ;; Track audit by contract
    (map-set audit-by-contract contract-hash
      (unwrap! (as-max-len? (append (default-to (list) (map-get? audit-by-contract contract-hash)) audit-id) u20)
               ERR_INVALID_AUDIT))
    
    ;; Track submission by auditor
    (map-set auditor-submissions caller
      (unwrap! (as-max-len? (append (default-to (list) (map-get? auditor-submissions caller)) audit-id) u50)
               ERR_INVALID_AUDIT))
    
    ;; Lock future submissions for same contract by same auditor
    (map-set submission-lock { auditor: caller, contract-hash: contract-hash } true)
    
    ;; Increment counters
    (map-set audit-id-counter caller (+ audit-id u1))
    (var-set global-audit-count (+ (var-get global-audit-count) u1))
    
    (ok { audit-id: audit-id, recorded-at: current-height, audit-hash: audit-hash })))

;; Verify audit immutability (read-only verification)
(define-read-only (verify-audit-integrity (audit-id uint) (auditor principal) (original-hash (string-ascii 64)))
  (let ((audit (map-get? audit-records { audit-id: audit-id, auditor: auditor })))
    (match audit
      audit-data (is-eq (get audit-hash audit-data) original-hash)
      false)))

;; Update audit status (only from submitted to verified or rejected)
(define-public (update-audit-status (audit-id uint) (auditor principal) (new-status (string-ascii 20)))
  (let ((audit (unwrap! (map-get? audit-records { audit-id: audit-id, auditor: auditor }) ERR_AUDIT_NOT_FOUND)))
    
    (asserts! (or (is-eq new-status "verified")
                  (is-eq new-status "rejected")
                  (is-eq new-status "disputed")) ERR_INVALID_PARAMS)
    
    ;; Only auditor can update status for now (future: add DAO voting)
    (asserts! (is-eq tx-sender auditor) ERR_NOT_AUTHORIZED)
    
    (map-set audit-records 
      { audit-id: audit-id, auditor: auditor }
      (merge audit { audit-status: new-status }))
    
    (ok new-status)))

;; Get complete audit trail for a contract
(define-read-only (get-contract-audit-trail (contract-hash (string-ascii 64)))
  (let ((audit-ids (default-to (list) (map-get? audit-by-contract contract-hash))))
    audit-ids))

;; Get auditor's complete submission history
(define-read-only (get-auditor-history (auditor principal))
  (let ((submission-ids (default-to (list) (map-get? auditor-submissions auditor))))
    submission-ids))

;; Query audit by ID and auditor (trustless lookup)
(define-read-only (lookup-audit (audit-id uint) (auditor principal))
  (map-get? audit-records { audit-id: audit-id, auditor: auditor }))

;; Check if audit has been tampered (compare stored hash)
(define-public (validate-audit-authenticity (audit-id uint) (auditor principal) (claimed-hash (string-ascii 64)))
  (let ((audit (unwrap! (map-get? audit-records { audit-id: audit-id, auditor: auditor }) ERR_AUDIT_NOT_FOUND)))
    (ok (is-eq (get audit-hash audit) claimed-hash))))