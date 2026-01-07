;; ChainCast - Decentralized Supply Chain Forecasting
;; This contract enables collaborative prediction of supply chain shortages
;; with reputation tracking and alert management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-PARAMS (err u103))
(define-constant ERR-ALREADY-RESOLVED (err u104))
(define-constant ERR-NOT-FORECASTER (err u105))
(define-constant ERR-INACTIVE-FORECASTER (err u106))
(define-constant ERR-INVALID-CONFIDENCE (err u107))
(define-constant ERR-INVALID-SEVERITY (err u108))

;; Data Variables
(define-data-var contract-initialized bool false)
(define-data-var forecast-nonce uint u0)
(define-data-var alert-nonce uint u0)
(define-data-var item-nonce uint u0)

;; Data Maps

;; Forecaster information with reputation tracking
(define-map forecasters
  principal
  {
    active: bool,
    total-forecasts: uint,
    accurate-forecasts: uint,
    reputation-score: uint,
    registered-at: uint
  }
)

;; Supply chain items/products
(define-map items
  uint
  {
    item-id: uint,
    name: (string-ascii 100),
    category: (string-ascii 50),
    current-quantity: uint,
    critical-threshold: uint,
    is-critical: bool,
    last-updated: uint,
    registered-by: principal
  }
)

;; Item name to ID mapping for lookups
(define-map item-name-map
  (string-ascii 100)
  uint
)

;; Forecasts submitted by forecasters
(define-map forecasts
  uint
  {
    forecast-id: uint,
    forecaster: principal,
    item-id: uint,
    predicted-shortage: bool,
    predicted-quantity: uint,
    confidence-score: uint,
    forecast-horizon: uint,
    submitted-at: uint,
    resolved: bool,
    was-accurate: (optional bool),
    resolved-at: (optional uint)
  }
)

;; Shortage alerts
(define-map alerts
  uint
  {
    alert-id: uint,
    item-id: uint,
    severity: uint,
    message: (string-ascii 200),
    created-by: principal,
    created-at: uint,
    resolved: bool,
    resolved-at: (optional uint)
  }
)

;; Helper Functions

;; Calculate new reputation score based on accuracy
(define-private (calculate-reputation (total uint) (accurate uint))
  (if (is-eq total u0)
    u0
    (/ (* accurate u100) total)
  )
)

;; Check if caller is contract owner
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

;; Check if caller is an active forecaster
(define-private (is-active-forecaster (forecaster principal))
  (match (map-get? forecasters forecaster)
    forecaster-data (get active forecaster-data)
    false
  )
)

;; Administrative Functions

;; Initialize contract (can only be called once)
(define-public (initialize-contract)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-initialized)) ERR-ALREADY-EXISTS)
    (var-set contract-initialized true)
    (ok true)
  )
)

;; Add a new forecaster
(define-public (add-forecaster (forecaster principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? forecasters forecaster)) ERR-ALREADY-EXISTS)
    (ok (map-set forecasters forecaster {
      active: true,
      total-forecasts: u0,
      accurate-forecasts: u0,
      reputation-score: u0,
      registered-at: stacks-block-height
    }))
  )
)

;; Remove/deactivate a forecaster
(define-public (remove-forecaster (forecaster principal))
  (let
    (
      (forecaster-data (unwrap! (map-get? forecasters forecaster) ERR-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set forecasters forecaster
      (merge forecaster-data { active: false })
    ))
  )
)

;; Reactivate a forecaster
(define-public (reactivate-forecaster (forecaster principal))
  (let
    (
      (forecaster-data (unwrap! (map-get? forecasters forecaster) ERR-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (ok (map-set forecasters forecaster
      (merge forecaster-data { active: true })
    ))
  )
)

;; Item Management Functions

;; Register a new supply chain item
(define-public (register-item 
  (name (string-ascii 100))
  (category (string-ascii 50))
  (initial-quantity uint)
  (critical-threshold uint)
)
  (let
    (
      (new-item-id (+ (var-get item-nonce) u1))
    )
    (asserts! (is-some (map-get? forecasters tx-sender)) ERR-NOT-FORECASTER)
    (asserts! (is-active-forecaster tx-sender) ERR-INACTIVE-FORECASTER)
    (asserts! (is-none (map-get? item-name-map name)) ERR-ALREADY-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    
    (map-set items new-item-id {
      item-id: new-item-id,
      name: name,
      category: category,
      current-quantity: initial-quantity,
      critical-threshold: critical-threshold,
      is-critical: (<= initial-quantity critical-threshold),
      last-updated: stacks-block-height,
      registered-by: tx-sender
    })
    
    (map-set item-name-map name new-item-id)
    (var-set item-nonce new-item-id)
    (ok new-item-id)
  )
)

;; Update item quantity
(define-public (update-item-quantity (item-id uint) (new-quantity uint))
  (let
    (
      (item-data (unwrap! (map-get? items item-id) ERR-NOT-FOUND))
    )
    (asserts! (is-some (map-get? forecasters tx-sender)) ERR-NOT-FORECASTER)
    (asserts! (is-active-forecaster tx-sender) ERR-INACTIVE-FORECASTER)
    
    (ok (map-set items item-id
      (merge item-data {
        current-quantity: new-quantity,
        is-critical: (<= new-quantity (get critical-threshold item-data)),
        last-updated: stacks-block-height
      })
    ))
  )
)

;; Update critical threshold for an item
(define-public (update-critical-threshold (item-id uint) (new-threshold uint))
  (let
    (
      (item-data (unwrap! (map-get? items item-id) ERR-NOT-FOUND))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    
    (ok (map-set items item-id
      (merge item-data {
        critical-threshold: new-threshold,
        is-critical: (<= (get current-quantity item-data) new-threshold)
      })
    ))
  )
)

;; Forecasting Functions

;; Submit a forecast
(define-public (submit-forecast
  (item-id uint)
  (predicted-shortage bool)
  (predicted-quantity uint)
  (confidence-score uint)
  (forecast-horizon uint)
)
  (let
    (
      (new-forecast-id (+ (var-get forecast-nonce) u1))
      (forecaster-data (unwrap! (map-get? forecasters tx-sender) ERR-NOT-FORECASTER))
    )
    (asserts! (is-active-forecaster tx-sender) ERR-INACTIVE-FORECASTER)
    (asserts! (is-some (map-get? items item-id)) ERR-NOT-FOUND)
    (asserts! (and (>= confidence-score u0) (<= confidence-score u100)) ERR-INVALID-CONFIDENCE)
    (asserts! (> forecast-horizon u0) ERR-INVALID-PARAMS)
    
    (map-set forecasts new-forecast-id {
      forecast-id: new-forecast-id,
      forecaster: tx-sender,
      item-id: item-id,
      predicted-shortage: predicted-shortage,
      predicted-quantity: predicted-quantity,
      confidence-score: confidence-score,
      forecast-horizon: forecast-horizon,
      submitted-at: stacks-block-height,
      resolved: false,
      was-accurate: none,
      resolved-at: none
    })
    
    (var-set forecast-nonce new-forecast-id)
    (ok new-forecast-id)
  )
)

;; Resolve a forecast (mark as accurate or not)
(define-public (resolve-forecast (forecast-id uint) (was-accurate bool))
  (let
    (
      (forecast-data (unwrap! (map-get? forecasts forecast-id) ERR-NOT-FOUND))
      (forecaster-data (unwrap! (map-get? forecasters (get forecaster forecast-data)) ERR-NOT-FOUND))
      (new-total (+ (get total-forecasts forecaster-data) u1))
      (new-accurate (if was-accurate 
        (+ (get accurate-forecasts forecaster-data) u1)
        (get accurate-forecasts forecaster-data)
      ))
    )
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (get resolved forecast-data)) ERR-ALREADY-RESOLVED)
    
    ;; Update forecast
    (map-set forecasts forecast-id
      (merge forecast-data {
        resolved: true,
        was-accurate: (some was-accurate),
        resolved-at: (some stacks-block-height)
      })
    )
    
    ;; Update forecaster stats
    (map-set forecasters (get forecaster forecast-data)
      (merge forecaster-data {
        total-forecasts: new-total,
        accurate-forecasts: new-accurate,
        reputation-score: (calculate-reputation new-total new-accurate)
      })
    )
    
    (ok true)
  )
)

;; Alert Management Functions

;; Create a shortage alert
(define-public (create-alert
  (item-id uint)
  (severity uint)
  (message (string-ascii 200))
)
  (let
    (
      (new-alert-id (+ (var-get alert-nonce) u1))
    )
    (asserts! (is-some (map-get? forecasters tx-sender)) ERR-NOT-FORECASTER)
    (asserts! (is-active-forecaster tx-sender) ERR-INACTIVE-FORECASTER)
    (asserts! (is-some (map-get? items item-id)) ERR-NOT-FOUND)
    (asserts! (and (>= severity u1) (<= severity u5)) ERR-INVALID-SEVERITY)
    (asserts! (> (len message) u0) ERR-INVALID-PARAMS)
    
    (map-set alerts new-alert-id {
      alert-id: new-alert-id,
      item-id: item-id,
      severity: severity,
      message: message,
      created-by: tx-sender,
      created-at: stacks-block-height,
      resolved: false,
      resolved-at: none
    })
    
    (var-set alert-nonce new-alert-id)
    (ok new-alert-id)
  )
)

;; Resolve an alert
(define-public (resolve-alert (alert-id uint))
  (let
    (
      (alert-data (unwrap! (map-get? alerts alert-id) ERR-NOT-FOUND))
    )
    (asserts! (or 
      (is-contract-owner)
      (is-eq tx-sender (get created-by alert-data))
    ) ERR-NOT-AUTHORIZED)
    (asserts! (not (get resolved alert-data)) ERR-ALREADY-RESOLVED)
    
    (ok (map-set alerts alert-id
      (merge alert-data {
        resolved: true,
        resolved-at: (some stacks-block-height)
      })
    ))
  )
)

;; Read-only Functions

;; Get forecaster information
(define-read-only (get-forecaster (forecaster principal))
  (map-get? forecasters forecaster)
)

;; Get forecaster accuracy percentage
(define-read-only (get-forecaster-accuracy (forecaster principal))
  (match (map-get? forecasters forecaster)
    forecaster-data (ok (get reputation-score forecaster-data))
    ERR-NOT-FOUND
  )
)

;; Get item details
(define-read-only (get-item (item-id uint))
  (map-get? items item-id)
)

;; Get item by name
(define-read-only (get-item-by-name (name (string-ascii 100)))
  (match (map-get? item-name-map name)
    item-id (map-get? items item-id)
    none
  )
)

;; Get forecast details
(define-read-only (get-forecast (forecast-id uint))
  (map-get? forecasts forecast-id)
)

;; Get alert details
(define-read-only (get-alert (alert-id uint))
  (map-get? alerts alert-id)
)

;; Get current nonce values
(define-read-only (get-forecast-count)
  (ok (var-get forecast-nonce))
)

(define-read-only (get-alert-count)
  (ok (var-get alert-nonce))
)

(define-read-only (get-item-count)
  (ok (var-get item-nonce))
)

;; Check if item is in critical state
(define-read-only (is-item-critical (item-id uint))
  (match (map-get? items item-id)
    item-data (ok (get is-critical item-data))
    ERR-NOT-FOUND
  )
)

;; Check if contract is initialized
(define-read-only (is-initialized)
  (ok (var-get contract-initialized))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok CONTRACT-OWNER)
)

;; title: supply-chain-forecast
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

