;; Performance Analytics and Metrics Tracking Smart Contract
;; Built for Stacks blockchain using Clarity language

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Error constants
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_METRIC (err u101))
(define-constant ERR_METRIC_NOT_FOUND (err u102))
(define-constant ERR_INVALID_TIMEFRAME (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_TIMESTAMP (err u105))

;; Contract state variables
(define-data-var metric-counter uint u0)
(define-data-var current-timestamp uint u1000000) ;; Starting timestamp

;; Data structures

;; Individual metric entry
(define-map metrics
  { metric-id: uint }
  { 
    metric-name: (string-ascii 64),
    value: uint,
    category: (string-ascii 32),
    metadata: (string-ascii 256),
    recorder: principal,
    timestamp: uint
  }
)

;; Metric definitions and configurations
(define-map metric-configs
  { metric-name: (string-ascii 64) }
  {
    description: (string-ascii 256),
    unit: (string-ascii 16),
    metric-type: (string-ascii 16), ;; "counter", "gauge", "histogram"
    is-active: bool,
    created-at: uint,
    created-by: principal
  }
)

;; Aggregated statistics per metric
(define-map metric-stats
  { metric-name: (string-ascii 64) }
  {
    total-count: uint,
    sum-value: uint,
    min-value: uint,
    max-value: uint,
    last-updated: uint,
    average: uint
  }
)

;; User performance profiles
(define-map user-profiles
  { user: principal }
  {
    total-metrics-recorded: uint,
    first-activity: uint,
    last-activity: uint,
    performance-score: uint
  }
)

;; Time-based aggregations (daily/weekly/monthly)
(define-map time-aggregations
  { 
    metric-name: (string-ascii 64),
    time-bucket: uint,
    period-type: (string-ascii 16) ;; "daily", "weekly", "monthly"
  }
  {
    count: uint,
    sum: uint,
    average: uint,
    min: uint,
    max: uint
  }
)

;; Access control list
(define-map authorized-recorders
  { user: principal }
  { is-authorized: bool, authorized-at: uint }
)

;; Metric name registry to track all created metrics
(define-map metric-registry
  { index: uint }
  { metric-name: (string-ascii 64) }
)

(define-data-var registry-counter uint u0)

;; Helper functions

;; Get current timestamp (incremented for each transaction)
(define-private (get-current-timestamp)
  (begin
    (var-set current-timestamp (+ (var-get current-timestamp) u1))
    (var-get current-timestamp)
  )
)

;; Get next metric ID
(define-private (get-next-metric-id)
  (begin
    (var-set metric-counter (+ (var-get metric-counter) u1))
    (var-get metric-counter)
  )
)

;; Public functions

;; Initialize a new metric configuration
(define-public (create-metric-config 
  (metric-name (string-ascii 64))
  (description (string-ascii 256))
  (unit (string-ascii 16))
  (metric-type (string-ascii 16)))
  (let (
    (current-time (get-current-timestamp))
  )
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) 
                  (default-to false (get is-authorized (map-get? authorized-recorders { user: tx-sender })))) 
              ERR_NOT_AUTHORIZED)
    (asserts! (is-none (map-get? metric-configs { metric-name: metric-name })) ERR_ALREADY_EXISTS)
    (asserts! (or (is-eq metric-type "counter") 
                  (is-eq metric-type "gauge") 
                  (is-eq metric-type "histogram")) ERR_INVALID_METRIC)
    
    ;; Store metric config
    (map-set metric-configs
      { metric-name: metric-name }
      {
        description: description,
        unit: unit,
        metric-type: metric-type,
        is-active: true,
        created-at: current-time,
        created-by: tx-sender
      }
    )
    
    ;; Initialize stats
    (map-set metric-stats
      { metric-name: metric-name }
      {
        total-count: u0,
        sum-value: u0,
        min-value: u0,
        max-value: u0,
        last-updated: current-time,
        average: u0
      }
    )
    
    ;; Add to registry
    (let (
      (registry-index (var-get registry-counter))
    )
      (map-set metric-registry
        { index: registry-index }
        { metric-name: metric-name }
      )
      (var-set registry-counter (+ registry-index u1))
    )
    
    (ok metric-name)
  )
)

;; Record a new metric value
(define-public (record-metric 
  (metric-name (string-ascii 64))
  (value uint)
  (category (string-ascii 32))
  (metadata (string-ascii 256)))
  (let (
    (metric-id (get-next-metric-id))
    (current-time (get-current-timestamp))
    (current-stats (default-to 
      { total-count: u0, sum-value: u0, min-value: u0, max-value: u0, last-updated: u0, average: u0 }
      (map-get? metric-stats { metric-name: metric-name })))
    (config (map-get? metric-configs { metric-name: metric-name }))
  )
    (asserts! (is-some config) ERR_METRIC_NOT_FOUND)
    (asserts! (get is-active (unwrap-panic config)) ERR_INVALID_METRIC)
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) 
                  (default-to false (get is-authorized (map-get? authorized-recorders { user: tx-sender })))) 
              ERR_NOT_AUTHORIZED)
    
    ;; Store the metric entry
    (map-set metrics
      { metric-id: metric-id }
      {
        metric-name: metric-name,
        value: value,
        category: category,
        metadata: metadata,
        recorder: tx-sender,
        timestamp: current-time
      }
    )
    
    ;; Update aggregated statistics
    (let (
      (new-count (+ (get total-count current-stats) u1))
      (new-sum (+ (get sum-value current-stats) value))
      (new-min (if (is-eq (get total-count current-stats) u0) 
                   value 
                   (if (< value (get min-value current-stats)) value (get min-value current-stats))))
      (new-max (if (> value (get max-value current-stats)) value (get max-value current-stats)))
      (new-average (if (> new-count u0) (/ new-sum new-count) u0))
    )
      (map-set metric-stats
        { metric-name: metric-name }
        {
          total-count: new-count,
          sum-value: new-sum,
          min-value: new-min,
          max-value: new-max,
          last-updated: current-time,
          average: new-average
        }
      )
    )
    
    ;; Update user profile
    (update-user-profile tx-sender current-time)
    
    ;; Update time-based aggregations
    (update-time-aggregations metric-name value current-time)
    
    (ok metric-id)
  )
)

;; Batch record multiple metrics
(define-public (record-metrics-batch 
  (metrics-data (list 10 { name: (string-ascii 64), value: uint, category: (string-ascii 32), metadata: (string-ascii 256) })))
  (let (
    (results (map record-single-metric metrics-data))
  )
    (ok results)
  )
)

;; Helper for batch recording
(define-private (record-single-metric 
  (metric-data { name: (string-ascii 64), value: uint, category: (string-ascii 32), metadata: (string-ascii 256) }))
  (record-metric 
    (get name metric-data)
    (get value metric-data)
    (get category metric-data)
    (get metadata metric-data)
  )
)

;; Authorize a user to record metrics
(define-public (authorize-recorder (user principal))
  (let (
    (current-time (get-current-timestamp))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set authorized-recorders
      { user: user }
      { is-authorized: true, authorized-at: current-time }
    )
    (ok true)
  )
)

;; Revoke authorization
(define-public (revoke-recorder (user principal))
  (let (
    (current-time (get-current-timestamp))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set authorized-recorders
      { user: user }
      { is-authorized: false, authorized-at: current-time }
    )
    (ok true)
  )
)

;; Toggle metric active status
(define-public (toggle-metric-status (metric-name (string-ascii 64)))
  (let (
    (config (unwrap! (map-get? metric-configs { metric-name: metric-name }) ERR_METRIC_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set metric-configs
      { metric-name: metric-name }
      (merge config { is-active: (not (get is-active config)) })
    )
    (ok (not (get is-active config)))
  )
)

;; Update metric configuration
(define-public (update-metric-config 
  (metric-name (string-ascii 64))
  (description (string-ascii 256))
  (unit (string-ascii 16)))
  (let (
    (config (unwrap! (map-get? metric-configs { metric-name: metric-name }) ERR_METRIC_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set metric-configs
      { metric-name: metric-name }
      (merge config { 
        description: description,
        unit: unit
      })
    )
    (ok true)
  )
)

;; Private helper functions

;; Update user profile statistics
(define-private (update-user-profile (user principal) (timestamp uint))
  (let (
    (current-profile (default-to 
      { total-metrics-recorded: u0, first-activity: timestamp, last-activity: timestamp, performance-score: u0 }
      (map-get? user-profiles { user: user })))
  )
    (map-set user-profiles
      { user: user }
      {
        total-metrics-recorded: (+ (get total-metrics-recorded current-profile) u1),
        first-activity: (if (is-eq (get total-metrics-recorded current-profile) u0) 
                           timestamp 
                           (get first-activity current-profile)),
        last-activity: timestamp,
        performance-score: (calculate-performance-score user (+ (get total-metrics-recorded current-profile) u1))
      }
    )
  )
)

;; Calculate performance score based on activity
(define-private (calculate-performance-score (user principal) (total-metrics uint))
  (let (
    (base-score (* total-metrics u10))
    (activity-bonus (if (> total-metrics u100) u500 u0))
    (consistency-bonus (if (> total-metrics u50) u200 u0))
  )
    (+ base-score activity-bonus consistency-bonus)
  )
)

;; Update time-based aggregations
(define-private (update-time-aggregations (metric-name (string-ascii 64)) (value uint) (timestamp uint))
  (let (
    (daily-bucket (/ timestamp u144)) ;; Approximate daily buckets
    (weekly-bucket (/ timestamp u1008)) ;; Approximate weekly buckets  
    (monthly-bucket (/ timestamp u4320)) ;; Approximate monthly buckets
  )
    (update-time-bucket metric-name value daily-bucket "daily")
    (update-time-bucket metric-name value weekly-bucket "weekly")
    (update-time-bucket metric-name value monthly-bucket "monthly")
  )
)

;; Update specific time bucket
(define-private (update-time-bucket 
  (metric-name (string-ascii 64)) 
  (value uint) 
  (time-bucket uint) 
  (period-type (string-ascii 16)))
  (let (
    (current-agg (default-to 
      { count: u0, sum: u0, average: u0, min: u0, max: u0 }
      (map-get? time-aggregations { metric-name: metric-name, time-bucket: time-bucket, period-type: period-type })))
    (new-count (+ (get count current-agg) u1))
    (new-sum (+ (get sum current-agg) value))
    (new-min (if (is-eq (get count current-agg) u0) 
                 value 
                 (if (< value (get min current-agg)) value (get min current-agg))))
    (new-max (if (> value (get max current-agg)) value (get max current-agg)))
    (new-average (if (> new-count u0) (/ new-sum new-count) u0))
  )
    (map-set time-aggregations
      { metric-name: metric-name, time-bucket: time-bucket, period-type: period-type }
      {
        count: new-count,
        sum: new-sum,
        average: new-average,
        min: new-min,
        max: new-max
      }
    )
  )
)

;; Read-only functions for analytics

;; Get metric configuration
(define-read-only (get-metric-config (metric-name (string-ascii 64)))
  (map-get? metric-configs { metric-name: metric-name })
)

;; Get metric statistics
(define-read-only (get-metric-stats (metric-name (string-ascii 64)))
  (map-get? metric-stats { metric-name: metric-name })
)

;; Get specific metric entry by ID
(define-read-only (get-metric-entry (metric-id uint))
  (map-get? metrics { metric-id: metric-id })
)

;; Get user profile
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles { user: user })
)

;; Get time-based aggregation
(define-read-only (get-time-aggregation 
  (metric-name (string-ascii 64)) 
  (time-bucket uint) 
  (period-type (string-ascii 16)))
  (map-get? time-aggregations { metric-name: metric-name, time-bucket: time-bucket, period-type: period-type })
)

;; Check if user is authorized
(define-read-only (is-authorized-recorder (user principal))
  (default-to false (get is-authorized (map-get? authorized-recorders { user: user })))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT_OWNER
)

;; Get current metric counter
(define-read-only (get-metric-counter)
  (var-get metric-counter)
)

;; Get current timestamp
(define-read-only (get-timestamp)
  (var-get current-timestamp)
)

;; Get metric from registry by index
(define-read-only (get-metric-from-registry (index uint))
  (map-get? metric-registry { index: index })
)

;; Get total registered metrics count
(define-read-only (get-registry-count)
  (var-get registry-counter)
)

;; Advanced analytics functions

;; Get metrics for a specific user
(define-read-only (get-user-metric-count (user principal))
  (default-to u0 (get total-metrics-recorded (map-get? user-profiles { user: user })))
)

;; Calculate metric growth rate (simplified)
(define-read-only (calculate-growth-rate (metric-name (string-ascii 64)) (period-1 uint) (period-2 uint))
  (let (
    (agg-1 (map-get? time-aggregations { metric-name: metric-name, time-bucket: period-1, period-type: "daily" }))
    (agg-2 (map-get? time-aggregations { metric-name: metric-name, time-bucket: period-2, period-type: "daily" }))
  )
    (if (and (is-some agg-1) (is-some agg-2))
      (let (
        (count-1 (get count (unwrap-panic agg-1)))
        (count-2 (get count (unwrap-panic agg-2)))
      )
        (if (> count-1 u0)
          (some (/ (* (- count-2 count-1) u100) count-1)) ;; percentage change
          none
        )
      )
      none
    )
  )
)

;; Get top performing users (by metric count)
(define-read-only (get-leaderboard-score (user principal))
  (default-to u0 (get performance-score (map-get? user-profiles { user: user })))
)