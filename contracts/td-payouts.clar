;; td-payouts.clar
;; Pays per MW of modeled derating above deductible
;; for parametric grid heat stress hedge system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-authorized (err u301))
(define-constant err-invalid-policy (err u302))
(define-constant err-policy-not-found (err u303))
(define-constant err-insufficient-funds (err u304))
(define-constant err-policy-expired (err u305))
(define-constant err-policy-inactive (err u306))
(define-constant err-deductible-not-met (err u307))
(define-constant err-already-paid (err u308))
(define-constant err-invalid-amount (err u309))

;; Payout model constants
(define-constant min-deductible u1000) ;; 1 MW minimum deductible
(define-constant max-payout-per-mw u1000000) ;; Maximum rate per MW
(define-constant precision-factor u1000) ;; For decimal calculations

;; Data Variables
(define-data-var authorized-operators (list 10 principal) (list))
(define-data-var policy-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var total-payouts uint u0)
(define-data-var contract-balance uint u0)

;; Data Maps
(define-map hedge-policies
  { policy-id: uint }
  {
    policyholder: principal,
    transformer-id: (string-ascii 64),
    deductible-mw: uint,
    payout-rate-per-mw: uint,
    max-payout: uint,
    coverage-start: uint,
    coverage-end: uint,
    premium-paid: uint,
    active: bool,
    total-claims: uint,
    total-paid: uint
  }
)

(define-map policyholder-policies
  { policyholder: principal, index: uint }
  { policy-id: uint }
)

(define-map policyholder-count
  { policyholder: principal }
  { count: uint }
)

(define-map payout-claims
  { claim-id: uint }
  {
    policy-id: uint,
    transformer-id: (string-ascii 64),
    capacity-loss-mw: uint,
    derating-percentage: uint,
    deductible-mw: uint,
    payout-amount: uint,
    timestamp: uint,
    claim-status: (string-ascii 20),
    paid-at: uint
  }
)

(define-map policy-claims
  { policy-id: uint, claim-index: uint }
  { claim-id: uint }
)

;; Authorization Functions

(define-public (add-authorized-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-operators
      (unwrap-panic (as-max-len?
        (append (var-get authorized-operators) operator)
        u10))))
  )
)

(define-public (remove-authorized-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-operators
      (filter is-not-operator (var-get authorized-operators))))
  )
)

(define-private (is-not-operator (op principal))
  (not (is-eq op tx-sender))
)

(define-private (is-authorized (source principal))
  (or
    (is-eq source contract-owner)
    (is-some (index-of? (var-get authorized-operators) source))
  )
)

;; Policy Management Functions

(define-public (create-hedge-policy
  (transformer-id (string-ascii 64))
  (deductible-mw uint)
  (payout-rate-per-mw uint)
  (max-payout uint)
  (coverage-start uint)
  (coverage-end uint)
  (premium-paid uint)
)
  (let (
    (policy-id (+ (var-get policy-counter) u1))
    (policyholder tx-sender)
    (holder-count (default-to { count: u0 } (map-get? policyholder-count { policyholder: policyholder })))
  )
    (asserts! (>= deductible-mw min-deductible) err-invalid-policy)
    (asserts! (and (> payout-rate-per-mw u0) (<= payout-rate-per-mw max-payout-per-mw)) err-invalid-policy)
    (asserts! (> max-payout u0) err-invalid-policy)
    (asserts! (< coverage-start coverage-end) err-invalid-policy)
    
    ;; Create policy
    (map-set hedge-policies
      { policy-id: policy-id }
      {
        policyholder: policyholder,
        transformer-id: transformer-id,
        deductible-mw: deductible-mw,
        payout-rate-per-mw: payout-rate-per-mw,
        max-payout: max-payout,
        coverage-start: coverage-start,
        coverage-end: coverage-end,
        premium-paid: premium-paid,
        active: true,
        total-claims: u0,
        total-paid: u0
      }
    )
    
    ;; Update policyholder tracking
    (map-set policyholder-policies
      { policyholder: policyholder, index: (get count holder-count) }
      { policy-id: policy-id }
    )
    
    (map-set policyholder-count
      { policyholder: policyholder }
      { count: (+ (get count holder-count) u1) }
    )
    
    (var-set policy-counter policy-id)
    (ok policy-id)
  )
)

(define-public (deactivate-policy (policy-id uint))
  (let (
    (policy (unwrap! (map-get? hedge-policies { policy-id: policy-id }) err-policy-not-found))
  )
    (asserts! (or (is-eq tx-sender (get policyholder policy)) (is-authorized tx-sender)) err-not-authorized)
    (ok (map-set hedge-policies
      { policy-id: policy-id }
      (merge policy { active: false })
    ))
  )
)

;; Payout Calculation Functions

(define-private (calculate-payout-amount
  (capacity-loss-mw uint)
  (deductible-mw uint)
  (payout-rate-per-mw uint)
  (max-payout uint)
)
  (if (<= capacity-loss-mw deductible-mw)
    u0
    (let (
      (excess-mw (- capacity-loss-mw deductible-mw))
      (calculated-payout (* excess-mw payout-rate-per-mw))
    )
      (if (> calculated-payout max-payout)
        max-payout
        calculated-payout
      )
    )
  )
)

;; Claim Processing Functions

(define-public (process-claim
  (policy-id uint)
  (capacity-loss-mw uint)
  (derating-percentage uint)
  (timestamp uint)
)
  (let (
    (policy (unwrap! (map-get? hedge-policies { policy-id: policy-id }) err-policy-not-found))
    (claim-id (+ (var-get claim-counter) u1))
    (payout (calculate-payout-amount 
      capacity-loss-mw 
      (get deductible-mw policy)
      (get payout-rate-per-mw policy)
      (get max-payout policy)))
  )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (get active policy) err-policy-inactive)
    (asserts! (and (>= timestamp (get coverage-start policy)) 
                   (<= timestamp (get coverage-end policy))) err-policy-expired)
    (asserts! (> capacity-loss-mw (get deductible-mw policy)) err-deductible-not-met)
    
    ;; Create claim record
    (map-set payout-claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        transformer-id: (get transformer-id policy),
        capacity-loss-mw: capacity-loss-mw,
        derating-percentage: derating-percentage,
        deductible-mw: (get deductible-mw policy),
        payout-amount: payout,
        timestamp: timestamp,
        claim-status: "approved",
        paid-at: u0
      }
    )
    
    ;; Link claim to policy
    (map-set policy-claims
      { policy-id: policy-id, claim-index: (get total-claims policy) }
      { claim-id: claim-id }
    )
    
    ;; Update policy
    (map-set hedge-policies
      { policy-id: policy-id }
      (merge policy { 
        total-claims: (+ (get total-claims policy) u1),
        total-paid: (+ (get total-paid policy) payout)
      })
    )
    
    (var-set claim-counter claim-id)
    (var-set total-payouts (+ (var-get total-payouts) payout))
    
    (ok { claim-id: claim-id, payout-amount: payout })
  )
)

(define-public (execute-payout (claim-id uint))
  (let (
    (claim (unwrap! (map-get? payout-claims { claim-id: claim-id }) err-policy-not-found))
    (policy (unwrap! (map-get? hedge-policies { policy-id: (get policy-id claim) }) err-policy-not-found))
    (payout-amount (get payout-amount claim))
  )
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (is-eq (get claim-status claim) "approved") err-already-paid)
    (asserts! (<= payout-amount (var-get contract-balance)) err-insufficient-funds)
    
    ;; Update claim status
    (map-set payout-claims
      { claim-id: claim-id }
      (merge claim { 
        claim-status: "paid",
        paid-at: stacks-block-height
      })
    )
    
    (var-set contract-balance (- (var-get contract-balance) payout-amount))
    (ok payout-amount)
  )
)

;; Fund Management

(define-public (deposit-funds (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-amount)
    (var-set contract-balance (+ (var-get contract-balance) amount))
    (ok (var-get contract-balance))
  )
)

(define-public (withdraw-funds (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get contract-balance)) err-insufficient-funds)
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok (var-get contract-balance))
  )
)

;; Query Functions

(define-read-only (get-policy (policy-id uint))
  (map-get? hedge-policies { policy-id: policy-id })
)

(define-read-only (get-claim (claim-id uint))
  (map-get? payout-claims { claim-id: claim-id })
)

(define-read-only (get-policyholder-policy 
  (policyholder principal)
  (index uint)
)
  (match (map-get? policyholder-policies { policyholder: policyholder, index: index })
    policy-info (map-get? hedge-policies { policy-id: (get policy-id policy-info) })
    none
  )
)

(define-read-only (get-policyholder-policy-count (policyholder principal))
  (default-to { count: u0 } (map-get? policyholder-count { policyholder: policyholder }))
)

(define-read-only (get-policy-claim
  (policy-id uint)
  (claim-index uint)
)
  (match (map-get? policy-claims { policy-id: policy-id, claim-index: claim-index })
    claim-ref (map-get? payout-claims { claim-id: (get claim-id claim-ref) })
    none
  )
)

(define-read-only (get-total-payouts)
  (ok (var-get total-payouts))
)

(define-read-only (get-contract-balance)
  (ok (var-get contract-balance))
)

(define-read-only (get-policy-count)
  (ok (var-get policy-counter))
)

(define-read-only (get-claim-count)
  (ok (var-get claim-counter))
)

(define-read-only (check-authorization (source principal))
  (ok (is-authorized source))
)

;; title: td-payouts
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

