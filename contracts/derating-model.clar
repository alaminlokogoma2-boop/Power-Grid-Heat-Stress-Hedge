;; derating-model.clar
;; Estimates capacity loss vs. temperature and humidity
;; for parametric grid heat stress hedge system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-invalid-temperature (err u202))
(define-constant err-invalid-humidity (err u203))
(define-constant err-invalid-capacity (err u204))
(define-constant err-no-data (err u205))
(define-constant err-invalid-threshold (err u206))

;; Derating model constants (scaled by 1000 for precision)
(define-constant base-temp-threshold u110000) ;; 110C - nominal operating temp
(define-constant critical-temp-threshold u140000) ;; 140C - critical threshold
(define-constant derating-per-degree u150) ;; 0.15% capacity loss per C above threshold
(define-constant humidity-factor u50) ;; 0.05% additional loss per % humidity above 60%
(define-constant default-humidity-threshold u60000) ;; 60% relative humidity
(define-constant max-derating u100000) ;; 100% maximum derating

;; Data Variables
(define-data-var authorized-calculators (list 10 principal) (list))
(define-data-var model-version uint u1)
(define-data-var total-calculations uint u0)

;; Data Maps
(define-map derating-calculations
  { transformer-id: (string-ascii 64), calculation-id: uint }
  {
    hotspot-temp: uint,
    ambient-temp: uint,
    humidity: uint,
    load-mva: uint,
    rated-capacity: uint,
    derating-percentage: uint,
    capacity-loss-mw: uint,
    timestamp: uint,
    calculator: principal
  }
)

(define-map transformer-derating-history
  { transformer-id: (string-ascii 64) }
  {
    latest-calculation-id: uint,
    total-calculations: uint,
    highest-derating: uint,
    last-update: uint
  }
)

(define-map custom-thresholds
  { transformer-id: (string-ascii 64) }
  {
    temp-threshold: uint,
    humidity-threshold: uint,
    derating-factor: uint
  }
)

;; Authorization Functions

(define-public (add-authorized-calculator (calculator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-calculators
      (unwrap-panic (as-max-len?
        (append (var-get authorized-calculators) calculator)
        u10))))
  )
)

(define-public (remove-authorized-calculator (calculator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-calculators
      (filter is-not-calculator (var-get authorized-calculators))))
  )
)

(define-private (is-not-calculator (calc principal))
  (not (is-eq calc tx-sender))
)

(define-private (is-authorized (source principal))
  (or
    (is-eq source contract-owner)
    (is-some (index-of? (var-get authorized-calculators) source))
  )
)

;; Custom Threshold Management

(define-public (set-custom-threshold
  (transformer-id (string-ascii 64))
  (temp-threshold uint)
  (humidity-threshold uint)
  (derating-factor uint)
)
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (and (> temp-threshold u0) (<= temp-threshold u200000)) err-invalid-threshold)
    (asserts! (<= humidity-threshold u100000) err-invalid-threshold)
    (ok (map-set custom-thresholds
      { transformer-id: transformer-id }
      {
        temp-threshold: temp-threshold,
        humidity-threshold: humidity-threshold,
        derating-factor: derating-factor
      }
    ))
  )
)

;; Derating Calculation Functions

(define-private (calculate-temperature-derating
  (hotspot-temp uint)
  (temp-threshold uint)
)
  (if (<= hotspot-temp temp-threshold)
    u0
    (let (
      (temp-excess (- hotspot-temp temp-threshold))
      (derating (/ (* temp-excess derating-per-degree) u1000))
    )
      (if (> derating max-derating)
        max-derating
        derating
      )
    )
  )
)

(define-private (calculate-humidity-derating
  (humidity uint)
  (humidity-threshold uint)
)
  (if (<= humidity humidity-threshold)
    u0
    (let (
      (humidity-excess (- humidity humidity-threshold))
      (derating (/ (* humidity-excess humidity-factor) u1000))
    )
      derating
    )
  )
)

(define-private (calculate-total-derating
  (hotspot-temp uint)
  (humidity uint)
  (transformer-id (string-ascii 64))
)
  (let (
    (thresholds (map-get? custom-thresholds { transformer-id: transformer-id }))
    (temp-threshold (default-to base-temp-threshold 
      (match thresholds threshold (some (get temp-threshold threshold)) none)))
    (hum-threshold (default-to default-humidity-threshold
      (match thresholds threshold (some (get humidity-threshold threshold)) none)))
    (temp-derating (calculate-temperature-derating hotspot-temp temp-threshold))
    (hum-derating (calculate-humidity-derating humidity hum-threshold))
    (combined-derating (+ temp-derating hum-derating))
  )
    (if (> combined-derating max-derating)
      max-derating
      combined-derating
    )
  )
)

(define-private (calculate-capacity-loss-mw
  (derating-percentage uint)
  (rated-capacity uint)
)
  (/ (* rated-capacity derating-percentage) u100000)
)

;; Main Calculation Function

(define-public (calculate-derating
  (transformer-id (string-ascii 64))
  (hotspot-temp uint)
  (ambient-temp uint)
  (humidity uint)
  (load-mva uint)
  (rated-capacity uint)
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (and (>= hotspot-temp u0) (<= hotspot-temp u300000)) err-invalid-temperature)
    (asserts! (and (>= ambient-temp u0) (<= ambient-temp u100000)) err-invalid-temperature)
    (asserts! (<= humidity u100000) err-invalid-humidity)
    (asserts! (> rated-capacity u0) err-invalid-capacity)
    
    (let (
      (calculation-id (+ (var-get total-calculations) u1))
      (derating-pct (calculate-total-derating hotspot-temp humidity transformer-id))
      (capacity-loss (calculate-capacity-loss-mw derating-pct rated-capacity))
      (history (default-to 
        { latest-calculation-id: u0, total-calculations: u0, highest-derating: u0, last-update: u0 }
        (map-get? transformer-derating-history { transformer-id: transformer-id })))
    )
      ;; Store calculation
      (map-set derating-calculations
        { transformer-id: transformer-id, calculation-id: calculation-id }
        {
          hotspot-temp: hotspot-temp,
          ambient-temp: ambient-temp,
          humidity: humidity,
          load-mva: load-mva,
          rated-capacity: rated-capacity,
          derating-percentage: derating-pct,
          capacity-loss-mw: capacity-loss,
          timestamp: timestamp,
          calculator: tx-sender
        }
      )
      
      ;; Update history
      (map-set transformer-derating-history
        { transformer-id: transformer-id }
        {
          latest-calculation-id: calculation-id,
          total-calculations: (+ (get total-calculations history) u1),
          highest-derating: (if (> derating-pct (get highest-derating history))
            derating-pct
            (get highest-derating history)),
          last-update: timestamp
        }
      )
      
      (var-set total-calculations calculation-id)
      (ok { derating-percentage: derating-pct, capacity-loss-mw: capacity-loss })
    )
  )
)

;; Query Functions

(define-read-only (get-latest-derating (transformer-id (string-ascii 64)))
  (match (map-get? transformer-derating-history { transformer-id: transformer-id })
    history
      (map-get? derating-calculations
        { transformer-id: transformer-id, calculation-id: (get latest-calculation-id history) })
    none
  )
)

(define-read-only (get-derating-at-id
  (transformer-id (string-ascii 64))
  (calculation-id uint)
)
  (map-get? derating-calculations { transformer-id: transformer-id, calculation-id: calculation-id })
)

(define-read-only (get-transformer-history (transformer-id (string-ascii 64)))
  (map-get? transformer-derating-history { transformer-id: transformer-id })
)

(define-read-only (get-custom-thresholds (transformer-id (string-ascii 64)))
  (map-get? custom-thresholds { transformer-id: transformer-id })
)

(define-read-only (get-total-calculations)
  (ok (var-get total-calculations))
)

(define-read-only (get-model-version)
  (ok (var-get model-version))
)

(define-read-only (check-authorization (source principal))
  (ok (is-authorized source))
)

;; Model Management

(define-public (increment-model-version)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set model-version (+ (var-get model-version) u1)))
  )
)

;; title: derating-model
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

