;; grid-heat-oracle.clar
;; Computes ambient plus load-adjusted transformer hotspot temperatures
;; for parametric heat stress hedging on electrical grid infrastructure

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-temperature (err u102))
(define-constant err-invalid-load (err u103))
(define-constant err-no-data (err u104))
(define-constant err-invalid-transformer (err u105))

;; Thermal model constants (scaled by 1000 for precision)
(define-constant base-hotspot-rise u15000) ;; 15C base rise at rated load
(define-constant thermal-coefficient u800) ;; 0.8 exponential coefficient
(define-constant ambient-factor u1000) ;; 1.0 direct ambient contribution

;; Data Variables
(define-data-var authorized-sources (list 10 principal) (list))
(define-data-var last-update-height uint u0)
(define-data-var emergency-mode bool false)

;; Data Maps
(define-map temperature-readings
  { transformer-id: (string-ascii 64), timestamp: uint }
  {
    ambient-temp: uint,
    load-mva: uint,
    rated-capacity: uint,
    hotspot-temp: uint,
    humidity: uint
  }
)

(define-map transformer-registry
  { transformer-id: (string-ascii 64) }
  {
    location: (string-ascii 128),
    rated-capacity: uint,
    operational: bool,
    last-reading-time: uint
  }
)

(define-map latest-readings
  { transformer-id: (string-ascii 64) }
  { timestamp: uint }
)

;; Authorization Functions

(define-public (add-authorized-source (source principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-sources 
      (unwrap-panic (as-max-len? 
        (append (var-get authorized-sources) source) 
        u10))))
  )
)

(define-public (remove-authorized-source (source principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set authorized-sources 
      (filter is-not-source (var-get authorized-sources))))
  )
)

(define-private (is-not-source (src principal))
  (not (is-eq src tx-sender))
)

(define-private (is-authorized (source principal))
  (or 
    (is-eq source contract-owner)
    (is-some (index-of? (var-get authorized-sources) source))
  )
)

;; Transformer Registry Functions

(define-public (register-transformer 
  (transformer-id (string-ascii 64))
  (location (string-ascii 128))
  (rated-capacity uint)
)
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (> rated-capacity u0) err-invalid-transformer)
    (ok (map-set transformer-registry
      { transformer-id: transformer-id }
      {
        location: location,
        rated-capacity: rated-capacity,
        operational: true,
        last-reading-time: u0
      }
    ))
  )
)

(define-public (update-transformer-status 
  (transformer-id (string-ascii 64))
  (operational bool)
)
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (let (
      (existing (unwrap! (map-get? transformer-registry { transformer-id: transformer-id }) err-no-data))
    )
      (ok (map-set transformer-registry
        { transformer-id: transformer-id }
        (merge existing { operational: operational })
      ))
    )
  )
)

;; Temperature Calculation Functions

(define-private (calculate-hotspot-temp 
  (ambient-temp uint)
  (load-mva uint)
  (rated-capacity uint)
)
  (let (
    (load-ratio (/ (* load-mva u1000) rated-capacity)) ;; scaled by 1000
    (load-factor (/ (* load-ratio load-ratio) u1000)) ;; (load-ratio)^2, scaled
    (hotspot-rise (/ (* base-hotspot-rise load-factor) u1000))
    (ambient-contribution (/ (* ambient-temp ambient-factor) u1000))
  )
    (+ ambient-contribution hotspot-rise)
  )
)

;; Oracle Data Submission

(define-public (submit-temperature-reading
  (transformer-id (string-ascii 64))
  (ambient-temp uint)
  (load-mva uint)
  (humidity uint)
  (timestamp uint)
)
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (and (>= ambient-temp u0) (<= ambient-temp u100000)) err-invalid-temperature)
    (asserts! (> load-mva u0) err-invalid-load)
    (asserts! (<= humidity u100000) err-invalid-temperature)
    
    (let (
      (transformer (unwrap! (map-get? transformer-registry { transformer-id: transformer-id }) err-invalid-transformer))
      (rated-capacity (get rated-capacity transformer))
      (hotspot (calculate-hotspot-temp ambient-temp load-mva rated-capacity))
    )
      ;; Store the reading
      (map-set temperature-readings
        { transformer-id: transformer-id, timestamp: timestamp }
        {
          ambient-temp: ambient-temp,
          load-mva: load-mva,
          rated-capacity: rated-capacity,
          hotspot-temp: hotspot,
          humidity: humidity
        }
      )
      
      ;; Update latest reading pointer
      (map-set latest-readings
        { transformer-id: transformer-id }
        { timestamp: timestamp }
      )
      
      ;; Update transformer registry
      (map-set transformer-registry
        { transformer-id: transformer-id }
        (merge transformer { last-reading-time: timestamp })
      )
      
      (var-set last-update-height stacks-block-height)
      (ok hotspot)
    )
  )
)

;; Query Functions

(define-read-only (get-latest-reading (transformer-id (string-ascii 64)))
  (match (map-get? latest-readings { transformer-id: transformer-id })
    latest-info
      (map-get? temperature-readings 
        { transformer-id: transformer-id, timestamp: (get timestamp latest-info) })
    none
  )
)

(define-read-only (get-hotspot-temperature (transformer-id (string-ascii 64)))
  (match (get-latest-reading transformer-id)
    reading (some (get hotspot-temp reading))
    none
  )
)

(define-read-only (get-reading-at-time 
  (transformer-id (string-ascii 64))
  (timestamp uint)
)
  (map-get? temperature-readings { transformer-id: transformer-id, timestamp: timestamp })
)

(define-read-only (get-transformer-info (transformer-id (string-ascii 64)))
  (map-get? transformer-registry { transformer-id: transformer-id })
)

(define-read-only (is-transformer-operational (transformer-id (string-ascii 64)))
  (match (map-get? transformer-registry { transformer-id: transformer-id })
    info (some (get operational info))
    none
  )
)

(define-read-only (get-last-update-height)
  (ok (var-get last-update-height))
)

(define-read-only (check-authorization (source principal))
  (ok (is-authorized source))
)

;; Emergency Controls

(define-public (toggle-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set emergency-mode (not (var-get emergency-mode))))
  )
)

(define-read-only (is-emergency-mode)
  (ok (var-get emergency-mode))
)

;; title: grid-heat-oracle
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

