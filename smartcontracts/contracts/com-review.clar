;; Community Reviews & Reputation Contract
;; Compatible with Clarity 3.7.0
;; Transparent review system for crowdsourced audit validation

(define-constant ERR-UNAUTHORIZED (err u1))
(define-constant ERR-AUDITOR-NOT-FOUND (err u2))
(define-constant ERR-PROJECT-NOT-FOUND (err u3))
(define-constant ERR-INVALID-RATING (err u4))
(define-constant ERR-REVIEW-EXISTS (err u5))

;; Data structures for community reviews and reputation
(define-map auditor-reviews
  {auditor: principal, project: principal}
  {rating: uint, comment: (string-utf8 256), timestamp: uint}
)
(define-map auditor-reputation principal uint)
(define-map project-rating-sum principal uint)
(define-map project-review-count principal uint)
(define-map registered-auditors principal bool)
(define-map registered-projects principal bool)

;; Register an auditor in the community
(define-public (register-auditor)
  (begin
    (asserts! (is-none (map-get? registered-auditors tx-sender)) ERR-UNAUTHORIZED)
    (map-set registered-auditors tx-sender true)
    (map-set auditor-reputation tx-sender u0)
    (ok true)
  )
)

;; Register a project to receive reviews
(define-public (register-project (project principal))
  (begin
    (asserts! (is-eq tx-sender contract-caller) ERR-UNAUTHORIZED)
    (map-set registered-projects project true)
    (map-set project-rating-sum project u0)
    (map-set project-review-count project u0)
    (ok true)
  )
)

;; Submit a review for a project (rating 1-5)
(define-public (submit-review (project principal) (rating uint) (comment (string-utf8 256)))
  (begin
    (asserts! (default-to false (map-get? registered-auditors tx-sender)) ERR-AUDITOR-NOT-FOUND)
    (asserts! (default-to false (map-get? registered-projects project)) ERR-PROJECT-NOT-FOUND)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
    (asserts! (is-none (map-get? auditor-reviews {auditor: tx-sender, project: project})) ERR-REVIEW-EXISTS)
    (map-set auditor-reviews
      {auditor: tx-sender, project: project}
      {rating: rating, comment: comment, timestamp: stacks-block-height}
    )
    (map-set project-rating-sum project
      (+ (default-to u0 (map-get? project-rating-sum project)) rating)
    )
    (map-set project-review-count project
      (+ (default-to u0 (map-get? project-review-count project)) u1)
    )
    (ok true)
  )
)

;; Update auditor reputation based on review quality feedback
(define-public (update-auditor-reputation (auditor principal) (reputation-change uint))
  (begin
    (asserts! (is-eq tx-sender contract-caller) ERR-UNAUTHORIZED)
    (asserts! (default-to false (map-get? registered-auditors auditor)) ERR-AUDITOR-NOT-FOUND)
    (map-set auditor-reputation auditor
      (+ (default-to u0 (map-get? auditor-reputation auditor)) reputation-change)
    )
    (ok true)
  )
)

;; Get a specific review
(define-read-only (get-review (auditor principal) (project principal))
  (map-get? auditor-reviews {auditor: auditor, project: project})
)

;; Get auditor reputation score
(define-read-only (get-auditor-reputation (auditor principal))
  (default-to u0 (map-get? auditor-reputation auditor))
)

;; Get project average rating
(define-read-only (get-project-average-rating (project principal))
  (let (
    (total-rating (default-to u0 (map-get? project-rating-sum project)))
    (review-count (default-to u0 (map-get? project-review-count project)))
  )
    (if (> review-count u0)
      (/ total-rating review-count)
      u0
    )
  )
)

;; Get project review count
(define-read-only (get-project-review-count (project principal))
  (default-to u0 (map-get? project-review-count project))
)

;; Check if an auditor is registered
(define-read-only (is-registered-auditor (auditor principal))
  (default-to false (map-get? registered-auditors auditor))
)

;; Check if a project is registered
(define-read-only (is-registered-project (project principal))
  (default-to false (map-get? registered-projects project))
)
