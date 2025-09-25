;; Audit-trust: Auditor Identity & Staked Commitment Contract
;; This contract manages auditor registrations with STX staking requirements

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_ALREADY_REGISTERED (err u402))
(define-constant ERR_NOT_REGISTERED (err u403))
(define-constant ERR_INSUFFICIENT_STAKE (err u404))
(define-constant ERR_INVALID_PARAMS (err u405))
(define-constant ERR_STAKE_LOCKED (err u406))

;; Minimum stake required to become an auditor (in microSTX)
(define-constant MIN_STAKE u5000000) ;; 5 STX

;; Data Maps
(define-map auditor-profiles 
  principal 
  {
    stake-amount: uint,
    registration-height: uint,
    is-active: bool,
    profile-hash: (string-ascii 64),
    reputation-score: uint
  })

(define-map total-staked principal uint)

;; Data Variables
(define-data-var total-auditors uint u0)
(define-data-var contract-balance uint u0)

;; Read-only functions
(define-read-only (get-auditor-profile (auditor principal))
  (map-get? auditor-profiles auditor))

(define-read-only (get-auditor-stake (auditor principal))
  (default-to u0 (map-get? total-staked auditor)))

(define-read-only (is-registered-auditor (auditor principal))
  (is-some (map-get? auditor-profiles auditor)))

(define-read-only (get-total-auditors)
  (var-get total-auditors))

(define-read-only (get-contract-balance)
  (var-get contract-balance))

(define-read-only (get-min-stake)
  MIN_STAKE)

;; Public functions

;; Register as an auditor with stake
(define-public (register-auditor (profile-hash (string-ascii 64)))
  (let ((caller tx-sender)
        (stake-amount (stx-get-balance caller)))
    (asserts! (>= stake-amount MIN_STAKE) ERR_INSUFFICIENT_STAKE)
    (asserts! (is-none (map-get? auditor-profiles caller)) ERR_ALREADY_REGISTERED)
    (asserts! (> (len profile-hash) u0) ERR_INVALID_PARAMS)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? MIN_STAKE caller (as-contract tx-sender)))
    
    ;; Create auditor profile
    (map-set auditor-profiles caller {
      stake-amount: MIN_STAKE,
      registration-height: stacks-block-height,
      is-active: true,
      profile-hash: profile-hash,
      reputation-score: u100
    })
    
    ;; Update tracking variables
    (map-set total-staked caller MIN_STAKE)
    (var-set total-auditors (+ (var-get total-auditors) u1))
    (var-set contract-balance (+ (var-get contract-balance) MIN_STAKE))
    
    (ok true)))

;; Add additional stake to existing profile
(define-public (increase-stake (additional-amount uint))
  (let ((caller tx-sender)
        (current-profile (unwrap! (map-get? auditor-profiles caller) ERR_NOT_REGISTERED))
        (current-stake (get stake-amount current-profile)))
    
    (asserts! (> additional-amount u0) ERR_INVALID_PARAMS)
    (asserts! (get is-active current-profile) ERR_NOT_AUTHORIZED)
    
    ;; Transfer additional stake
    (try! (stx-transfer? additional-amount caller (as-contract tx-sender)))
    
    ;; Update profile and tracking
    (map-set auditor-profiles caller 
      (merge current-profile { stake-amount: (+ current-stake additional-amount) }))
    (map-set total-staked caller (+ current-stake additional-amount))
    (var-set contract-balance (+ (var-get contract-balance) additional-amount))
    
    (ok (+ current-stake additional-amount))))

;; Update auditor profile hash
(define-public (update-profile (new-profile-hash (string-ascii 64)))
  (let ((caller tx-sender)
        (current-profile (unwrap! (map-get? auditor-profiles caller) ERR_NOT_REGISTERED)))
    
    (asserts! (> (len new-profile-hash) u0) ERR_INVALID_PARAMS)
    (asserts! (get is-active current-profile) ERR_NOT_AUTHORIZED)
    
    (map-set auditor-profiles caller 
      (merge current-profile { profile-hash: new-profile-hash }))
    
    (ok true)))

;; Withdraw partial stake (keeping minimum required)
(define-public (withdraw-stake (amount uint))
  (let ((caller tx-sender)
        (current-profile (unwrap! (map-get? auditor-profiles caller) ERR_NOT_REGISTERED))
        (current-stake (get stake-amount current-profile))
        (remaining-stake (- current-stake amount)))
    
    (asserts! (> amount u0) ERR_INVALID_PARAMS)
    (asserts! (>= remaining-stake MIN_STAKE) ERR_INSUFFICIENT_STAKE)
    (asserts! (get is-active current-profile) ERR_NOT_AUTHORIZED)
    
    ;; Transfer stake back to auditor
    (try! (as-contract (stx-transfer? amount tx-sender caller)))
    
    ;; Update profile and tracking
    (map-set auditor-profiles caller 
      (merge current-profile { stake-amount: remaining-stake }))
    (map-set total-staked caller remaining-stake)
    (var-set contract-balance (- (var-get contract-balance) amount))
    
    (ok remaining-stake)))

;; Deactivate auditor profile (emergency function)
(define-public (deactivate-auditor)
  (let ((caller tx-sender)
        (current-profile (unwrap! (map-get? auditor-profiles caller) ERR_NOT_REGISTERED)))
    
    (asserts! (get is-active current-profile) ERR_NOT_AUTHORIZED)
    
    (map-set auditor-profiles caller 
      (merge current-profile { is-active: false }))
    
    (ok true)))

;; Reactivate auditor profile
(define-public (reactivate-auditor)
  (let ((caller tx-sender)
        (current-profile (unwrap! (map-get? auditor-profiles caller) ERR_NOT_REGISTERED)))
    
    (asserts! (not (get is-active current-profile)) ERR_NOT_AUTHORIZED)
    (asserts! (>= (get stake-amount current-profile) MIN_STAKE) ERR_INSUFFICIENT_STAKE)
    
    (map-set auditor-profiles caller 
      (merge current-profile { is-active: true }))
    
    (ok true)))

;; Admin function to update reputation (for future integration)
(define-public (update-reputation (auditor principal) (new-score uint))
  (let ((current-profile (unwrap! (map-get? auditor-profiles auditor) ERR_NOT_REGISTERED)))
    
    ;; Only contract owner can update reputation for now
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= new-score u1000) ERR_INVALID_PARAMS)
    
    (map-set auditor-profiles auditor 
      (merge current-profile { reputation-score: new-score }))
    
    (ok new-score)))