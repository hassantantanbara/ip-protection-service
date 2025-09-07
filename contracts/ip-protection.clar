;; title: IP Protection Service
;; version: 1.0.0
;; summary: Comprehensive anti-counterfeiting verification and enforcement system
;; description: A blockchain-based solution for intellectual property protection,
;;              brand authentication, and counterfeit detection with immutable records

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-BRAND (err u101))
(define-constant ERR-INVALID-PRODUCT (err u102))
(define-constant ERR-PRODUCT-EXISTS (err u103))
(define-constant ERR-BRAND-EXISTS (err u104))
(define-constant ERR-INVALID-HASH (err u105))
(define-constant ERR-VIOLATION-NOT-FOUND (err u106))
(define-constant ERR-INSUFFICIENT-PERMISSIONS (err u107))
(define-constant ERR-INVALID-STATUS (err u108))

;; Status constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-VERIFIED u1)
(define-constant STATUS-REJECTED u2)
(define-constant STATUS-SUSPENDED u3)

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Global counters
(define-data-var brand-id-counter uint u0)
(define-data-var product-id-counter uint u0)
(define-data-var violation-id-counter uint u0)
(define-data-var verification-id-counter uint u0)

;; Brand registry - stores brand information
(define-map brands
  { brand-id: uint }
  {
    owner: principal,
    name: (string-ascii 50),
    description: (string-ascii 200),
    contact-email: (string-ascii 100),
    status: uint,
    registration-date: uint,
    product-count: uint
  }
)

;; Product registry - stores authentic product information
(define-map products
  { product-id: uint }
  {
    brand-id: uint,
    name: (string-ascii 50),
    description: (string-ascii 200),
    authentic-hash: (string-ascii 64),
    registration-date: uint,
    verification-count: uint,
    last-verified: uint
  }
)

;; Verification records - tracks all product verification attempts
(define-map verifications
  { verification-id: uint }
  {
    product-id: uint,
    verifier: principal,
    provided-hash: (string-ascii 64),
    is-authentic: bool,
    verification-date: uint,
    location: (string-ascii 100)
  }
)

;; Violation reports - manages counterfeit product reports
(define-map violations
  { violation-id: uint }
  {
    product-id: uint,
    reporter: principal,
    evidence: (string-ascii 200),
    reporter-contact: (string-ascii 100),
    report-date: uint,
    status: uint,
    resolution: (string-ascii 200)
  }
)

;; Authorized verifiers - addresses that can perform verifications
(define-map authorized-verifiers
  { verifier: principal }
  { authorized-by: principal, authorization-date: uint }
)

;; Brand ownership mapping for quick lookups
(define-map brand-owners
  { owner: principal, brand-id: uint }
  { is-owner: bool }
)

;; Product brand mapping for efficient queries
(define-map product-brands
  { product-id: uint }
  { brand-id: uint }
)

;; === ADMINISTRATIVE FUNCTIONS ===

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; Grant verifier role to an address
(define-public (grant-verifier-role (verifier principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (map-set authorized-verifiers
      { verifier: verifier }
      { authorized-by: tx-sender, authorization-date: stacks-block-height }
    )
    (ok true)
  )
)

;; Revoke verifier role
(define-public (revoke-verifier-role (verifier principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (map-delete authorized-verifiers { verifier: verifier })
    (ok true)
  )
)

;; === BRAND MANAGEMENT FUNCTIONS ===

;; Register a new brand
(define-public (register-brand (name (string-ascii 50)) (description (string-ascii 200)) (contact-email (string-ascii 100)))
  (let
    (
      (brand-id (+ (var-get brand-id-counter) u1))
    )
    ;; Increment counter and store brand
    (var-set brand-id-counter brand-id)
    (map-set brands
      { brand-id: brand-id }
      {
        owner: tx-sender,
        name: name,
        description: description,
        contact-email: contact-email,
        status: STATUS-PENDING,
        registration-date: stacks-block-height,
        product-count: u0
      }
    )
    ;; Set brand ownership mapping
    (map-set brand-owners
      { owner: tx-sender, brand-id: brand-id }
      { is-owner: true }
    )
    (ok brand-id)
  )
)

;; Update brand status (admin only)
(define-public (update-brand-status (brand-id uint) (new-status uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-SUSPENDED) ERR-INVALID-STATUS)
    (match (map-get? brands { brand-id: brand-id })
      brand-info
        (begin
          (map-set brands
            { brand-id: brand-id }
            (merge brand-info { status: new-status })
          )
          (ok true)
        )
      ERR-INVALID-BRAND
    )
  )
)

;; === PRODUCT MANAGEMENT FUNCTIONS ===

;; Add a new authentic product
(define-public (add-product (brand-id uint) (name (string-ascii 50)) (description (string-ascii 200)) (authentic-hash (string-ascii 64)))
  (let
    (
      (product-id (+ (var-get product-id-counter) u1))
    )
    ;; Verify brand exists and caller is owner
    (match (map-get? brands { brand-id: brand-id })
      brand-info
        (begin
          (asserts! (is-eq tx-sender (get owner brand-info)) ERR-NOT-AUTHORIZED)
          (asserts! (is-eq (get status brand-info) STATUS-VERIFIED) ERR-INVALID-BRAND)
          
          ;; Increment counters
          (var-set product-id-counter product-id)
          
          ;; Store product information
          (map-set products
            { product-id: product-id }
            {
              brand-id: brand-id,
              name: name,
              description: description,
              authentic-hash: authentic-hash,
              registration-date: stacks-block-height,
              verification-count: u0,
              last-verified: u0
            }
          )
          
          ;; Update brand product count
          (map-set brands
            { brand-id: brand-id }
            (merge brand-info { product-count: (+ (get product-count brand-info) u1) })
          )
          
          ;; Set product-brand mapping
          (map-set product-brands
            { product-id: product-id }
            { brand-id: brand-id }
          )
          
          (ok product-id)
        )
      ERR-INVALID-BRAND
    )
  )
)

;; === VERIFICATION FUNCTIONS ===

;; Verify product authenticity
(define-public (verify-product (product-id uint) (provided-hash (string-ascii 64)) (location (string-ascii 100)))
  (let
    (
      (verification-id (+ (var-get verification-id-counter) u1))
    )
    ;; Check if product exists
    (match (map-get? products { product-id: product-id })
      product-info
        (let
          (
            (is-authentic (is-eq (get authentic-hash product-info) provided-hash))
          )
          ;; Increment verification counter
          (var-set verification-id-counter verification-id)
          
          ;; Record verification attempt
          (map-set verifications
            { verification-id: verification-id }
            {
              product-id: product-id,
              verifier: tx-sender,
              provided-hash: provided-hash,
              is-authentic: is-authentic,
              verification-date: stacks-block-height,
              location: location
            }
          )
          
          ;; Update product verification stats if authentic
          (if is-authentic
            (map-set products
              { product-id: product-id }
              (merge product-info {
                verification-count: (+ (get verification-count product-info) u1),
                last-verified: stacks-block-height
              })
            )
            false
          )
          
          (ok { verification-id: verification-id, is-authentic: is-authentic })
        )
      ERR-INVALID-PRODUCT
    )
  )
)

;; === VIOLATION REPORTING FUNCTIONS ===

;; Report a counterfeit product
(define-public (report-violation (product-id uint) (evidence (string-ascii 200)) (reporter-contact (string-ascii 100)))
  (let
    (
      (violation-id (+ (var-get violation-id-counter) u1))
    )
    ;; Verify product exists
    (asserts! (is-some (map-get? products { product-id: product-id })) ERR-INVALID-PRODUCT)
    
    ;; Increment counter and store violation
    (var-set violation-id-counter violation-id)
    (map-set violations
      { violation-id: violation-id }
      {
        product-id: product-id,
        reporter: tx-sender,
        evidence: evidence,
        reporter-contact: reporter-contact,
        report-date: stacks-block-height,
        status: STATUS-PENDING,
        resolution: ""
      }
    )
    (ok violation-id)
  )
)

;; Resolve violation report (admin only)
(define-public (resolve-violation (violation-id uint) (resolution (string-ascii 200)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (match (map-get? violations { violation-id: violation-id })
      violation-info
        (begin
          (map-set violations
            { violation-id: violation-id }
            (merge violation-info {
              status: STATUS-VERIFIED,
              resolution: resolution
            })
          )
          (ok true)
        )
      ERR-VIOLATION-NOT-FOUND
    )
  )
)

;; === READ-ONLY FUNCTIONS ===

;; Get brand information
(define-read-only (get-brand-info (brand-id uint))
  (map-get? brands { brand-id: brand-id })
)

;; Get product information
(define-read-only (get-product-info (product-id uint))
  (map-get? products { product-id: product-id })
)

;; Check if product is authentic (quick check)
(define-read-only (is-authentic-product (product-id uint) (provided-hash (string-ascii 64)))
  (match (map-get? products { product-id: product-id })
    product-info (ok (is-eq (get authentic-hash product-info) provided-hash))
    ERR-INVALID-PRODUCT
  )
)

;; Get verification record
(define-read-only (get-verification (verification-id uint))
  (map-get? verifications { verification-id: verification-id })
)

;; Get violation report
(define-read-only (get-violation (violation-id uint))
  (map-get? violations { violation-id: violation-id })
)

;; Get violation count for a brand
(define-read-only (get-brand-violation-count (brand-id uint))
  (let
    (
      (total-violations u0)
    )
    ;; Note: In a real implementation, you'd iterate through violations
    ;; For now, returning a placeholder that would need proper implementation
    (ok u0)
  )
)

;; Check if address is authorized verifier
(define-read-only (is-authorized-verifier (verifier principal))
  (is-some (map-get? authorized-verifiers { verifier: verifier }))
)

;; Check if address owns a brand
(define-read-only (is-brand-owner (owner principal) (brand-id uint))
  (default-to false (get is-owner (map-get? brand-owners { owner: owner, brand-id: brand-id })))
)

;; Get current counters (for debugging)
(define-read-only (get-counters)
  {
    brand-counter: (var-get brand-id-counter),
    product-counter: (var-get product-id-counter),
    violation-counter: (var-get violation-id-counter),
    verification-counter: (var-get verification-id-counter)
  }
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

