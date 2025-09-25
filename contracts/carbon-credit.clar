;; Carbon Credit Marketplace Contract
;; Issue, transfer, and retire carbon credits with verified environmental impact

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-project-not-found (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-credits (err u104))
(define-constant err-project-not-verified (err u105))
(define-constant err-credits-not-found (err u106))
(define-constant err-already-retired (err u107))
(define-constant err-invalid-project (err u108))
(define-constant err-transfer-failed (err u109))
(define-constant err-marketplace-inactive (err u110))

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var credit-batch-counter uint u0)
(define-data-var total-credits-issued uint u0)
(define-data-var total-credits-retired uint u0)
(define-data-var marketplace-active bool true)

;; Data Maps
(define-map environmental-projects
  { project-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    project-type: (string-ascii 50),
    location: (string-ascii 100),
    developer: principal,
    verifier: (optional principal),
    is-verified: bool,
    registration-date: uint,
    total-credits-issued: uint,
    environmental-impact: uint,
    verification-standard: (string-ascii 50)
  }
)

(define-map credit-batches
  { batch-id: uint }
  {
    project-id: uint,
    total-credits: uint,
    available-credits: uint,
    retired-credits: uint,
    price-per-credit: uint,
    issue-date: uint,
    vintage-year: uint,
    verification-data: (string-ascii 200),
    issuer: principal
  }
)

(define-map credit-ownership
  { batch-id: uint, owner: principal }
  {
    credits-owned: uint,
    purchase-date: uint,
    purchase-price: uint
  }
)

(define-map credit-retirements
  { retirement-id: uint }
  {
    batch-id: uint,
    retiree: principal,
    credits-retired: uint,
    retirement-date: uint,
    retirement-reason: (string-ascii 200),
    offset-claim: (string-ascii 200)
  }
)

(define-map project-verifiers
  { verifier: principal }
  {
    name: (string-ascii 100),
    certification-body: (string-ascii 100),
    is-authorized: bool,
    registration-date: uint
  }
)

(define-map marketplace-listings
  { listing-id: uint }
  {
    batch-id: uint,
    seller: principal,
    credits-for-sale: uint,
    price-per-credit: uint,
    listing-date: uint,
    is-active: bool
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-verifier (verifier principal))
  (default-to false (get is-authorized (map-get? project-verifiers { verifier: verifier })))
)

(define-private (get-credit-ownership (batch-id uint) (owner principal))
  (default-to 
    { credits-owned: u0, purchase-date: u0, purchase-price: u0 }
    (map-get? credit-ownership { batch-id: batch-id, owner: owner })
  )
)

(define-private (update-credit-ownership (batch-id uint) (owner principal) (credits uint) (price uint))
  (let
    (
      (current-ownership (get-credit-ownership batch-id owner))
      (new-credits (+ (get credits-owned current-ownership) credits))
      (total-price (+ (get purchase-price current-ownership) price))
    )
    (map-set credit-ownership
      { batch-id: batch-id, owner: owner }
      {
        credits-owned: new-credits,
        purchase-date: stacks-block-height,
        purchase-price: total-price
      }
    )
  )
)

;; Public Functions

;; Register an authorized verifier
(define-public (register-verifier 
  (verifier principal) 
  (name (string-ascii 100)) 
  (certification-body (string-ascii 100))
)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set project-verifiers
      { verifier: verifier }
      {
        name: name,
        certification-body: certification-body,
        is-authorized: true,
        registration-date: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Register an environmental project
(define-public (register-project
  (name (string-ascii 100))
  (description (string-ascii 500))
  (project-type (string-ascii 50))
  (location (string-ascii 100))
  (environmental-impact uint)
  (verification-standard (string-ascii 50))
)
  (let
    (
      (project-id (+ (var-get project-counter) u1))
    )
    (var-set project-counter project-id)
    (map-set environmental-projects
      { project-id: project-id }
      {
        name: name,
        description: description,
        project-type: project-type,
        location: location,
        developer: tx-sender,
        verifier: none,
        is-verified: false,
        registration-date: stacks-block-height,
        total-credits-issued: u0,
        environmental-impact: environmental-impact,
        verification-standard: verification-standard
      }
    )
    (ok project-id)
  )
)

;; Verify a project (only authorized verifiers)
(define-public (verify-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? environmental-projects { project-id: project-id }) err-project-not-found))
    )
    (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
    (map-set environmental-projects
      { project-id: project-id }
      (merge project {
        verifier: (some tx-sender),
        is-verified: true
      })
    )
    (ok true)
  )
)

;; Issue carbon credits from verified project
(define-public (issue-credits
  (project-id uint)
  (credits-amount uint)
  (price-per-credit uint)
  (vintage-year uint)
  (verification-data (string-ascii 200))
)
  (let
    (
      (project (unwrap! (map-get? environmental-projects { project-id: project-id }) err-project-not-found))
      (batch-id (+ (var-get credit-batch-counter) u1))
    )
    (asserts! (get is-verified project) err-project-not-verified)
    (asserts! (is-eq tx-sender (get developer project)) err-unauthorized)
    (asserts! (> credits-amount u0) err-invalid-amount)
    (asserts! (> price-per-credit u0) err-invalid-amount)
    
    (var-set credit-batch-counter batch-id)
    (var-set total-credits-issued (+ (var-get total-credits-issued) credits-amount))
    
    ;; Create credit batch
    (map-set credit-batches
      { batch-id: batch-id }
      {
        project-id: project-id,
        total-credits: credits-amount,
        available-credits: credits-amount,
        retired-credits: u0,
        price-per-credit: price-per-credit,
        issue-date: stacks-block-height,
        vintage-year: vintage-year,
        verification-data: verification-data,
        issuer: tx-sender
      }
    )
    
    ;; Update project totals
    (map-set environmental-projects
      { project-id: project-id }
      (merge project {
        total-credits-issued: (+ (get total-credits-issued project) credits-amount)
      })
    )
    
    ;; Set initial ownership to issuer
    (update-credit-ownership batch-id tx-sender credits-amount u0)
    
    (ok batch-id)
  )
)

;; Purchase carbon credits
(define-public (purchase-credits (batch-id uint) (credits-amount uint))
  (let
    (
      (batch (unwrap! (map-get? credit-batches { batch-id: batch-id }) err-credits-not-found))
      (total-cost (* (get price-per-credit batch) credits-amount))
    )
    (asserts! (var-get marketplace-active) err-marketplace-inactive)
    (asserts! (> credits-amount u0) err-invalid-amount)
    (asserts! (>= (get available-credits batch) credits-amount) err-insufficient-credits)
    
    ;; Update batch availability
    (map-set credit-batches
      { batch-id: batch-id }
      (merge batch {
        available-credits: (- (get available-credits batch) credits-amount)
      })
    )
    
    ;; Update ownership
    (update-credit-ownership batch-id tx-sender credits-amount total-cost)
    
    (ok true)
  )
)

;; Transfer carbon credits between parties
(define-public (transfer-credits (batch-id uint) (credits-amount uint) (recipient principal))
  (let
    (
      (sender-ownership (get-credit-ownership batch-id tx-sender))
      (recipient-ownership (get-credit-ownership batch-id recipient))
    )
    (asserts! (>= (get credits-owned sender-ownership) credits-amount) err-insufficient-credits)
    (asserts! (> credits-amount u0) err-invalid-amount)
    (asserts! (not (is-eq tx-sender recipient)) err-invalid-amount)
    
    ;; Update sender ownership
    (map-set credit-ownership
      { batch-id: batch-id, owner: tx-sender }
      (merge sender-ownership {
        credits-owned: (- (get credits-owned sender-ownership) credits-amount)
      })
    )
    
    ;; Update recipient ownership
    (map-set credit-ownership
      { batch-id: batch-id, owner: recipient }
      (merge recipient-ownership {
        credits-owned: (+ (get credits-owned recipient-ownership) credits-amount),
        purchase-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Retire carbon credits (permanent offset)
(define-public (retire-credits 
  (batch-id uint) 
  (credits-amount uint) 
  (retirement-reason (string-ascii 200))
  (offset-claim (string-ascii 200))
)
  (let
    (
      (batch (unwrap! (map-get? credit-batches { batch-id: batch-id }) err-credits-not-found))
      (owner-credits (get-credit-ownership batch-id tx-sender))
      (retirement-id (+ (var-get total-credits-retired) u1))
    )
    (asserts! (>= (get credits-owned owner-credits) credits-amount) err-insufficient-credits)
    (asserts! (> credits-amount u0) err-invalid-amount)
    
    (var-set total-credits-retired (+ (var-get total-credits-retired) credits-amount))
    
    ;; Update batch retirement count
    (map-set credit-batches
      { batch-id: batch-id }
      (merge batch {
        retired-credits: (+ (get retired-credits batch) credits-amount)
      })
    )
    
    ;; Update owner credits
    (map-set credit-ownership
      { batch-id: batch-id, owner: tx-sender }
      (merge owner-credits {
        credits-owned: (- (get credits-owned owner-credits) credits-amount)
      })
    )
    
    ;; Record retirement
    (map-set credit-retirements
      { retirement-id: retirement-id }
      {
        batch-id: batch-id,
        retiree: tx-sender,
        credits-retired: credits-amount,
        retirement-date: stacks-block-height,
        retirement-reason: retirement-reason,
        offset-claim: offset-claim
      }
    )
    
    (ok retirement-id)
  )
)

;; Toggle marketplace status (owner only)
(define-public (toggle-marketplace)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set marketplace-active (not (var-get marketplace-active)))
    (ok (var-get marketplace-active))
  )
)

;; Read-only Functions

;; Get project information
(define-read-only (get-project-info (project-id uint))
  (map-get? environmental-projects { project-id: project-id })
)

;; Get credit batch information
(define-read-only (get-credit-batch-info (batch-id uint))
  (map-get? credit-batches { batch-id: batch-id })
)

;; Get credit ownership
(define-read-only (get-credit-balance (batch-id uint) (owner principal))
  (get credits-owned (get-credit-ownership batch-id owner))
)

;; Get retirement information
(define-read-only (get-retirement-info (retirement-id uint))
  (map-get? credit-retirements { retirement-id: retirement-id })
)

;; Get verifier information
(define-read-only (get-verifier-info (verifier principal))
  (map-get? project-verifiers { verifier: verifier })
)

;; Get marketplace statistics
(define-read-only (get-marketplace-stats)
  {
    total-projects: (var-get project-counter),
    total-credit-batches: (var-get credit-batch-counter),
    total-credits-issued: (var-get total-credits-issued),
    total-credits-retired: (var-get total-credits-retired),
    marketplace-active: (var-get marketplace-active)
  }
)

;; Calculate environmental impact
(define-read-only (calculate-impact (batch-id uint) (credits-amount uint))
  (match (map-get? credit-batches { batch-id: batch-id })
    batch
    (match (map-get? environmental-projects { project-id: (get project-id batch) })
      project
      (let
        (
          (impact-per-credit (/ (get environmental-impact project) (get total-credits-issued project)))
          (total-impact (* impact-per-credit credits-amount))
        )
        (ok {
          credits: credits-amount,
          co2-offset-tons: total-impact,
          project-type: (get project-type project),
          verification-standard: (get verification-standard project)
        })
      )
      err-project-not-found
    )
    err-credits-not-found
  )
)

;; Check if project is verified
(define-read-only (is-project-verified (project-id uint))
  (default-to false (get is-verified (map-get? environmental-projects { project-id: project-id })))
)

;; Check if marketplace is active
(define-read-only (is-marketplace-active)
  (var-get marketplace-active)
)

;; title: carbon-credit
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

