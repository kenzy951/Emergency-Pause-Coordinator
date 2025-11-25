;; Emergency Pause Coordinator
;; Circuit breaker system for protocol safety

(define-constant guardian tx-sender)
(define-constant err-guardian-only (err u400))
(define-constant err-already-initialized (err u401))
(define-constant err-not-initialized (err u402))
(define-constant err-circuit-open (err u403))
(define-constant err-circuit-closed (err u404))
(define-constant err-invalid-operator (err u405))
(define-constant err-name-required (err u406))
(define-constant err-threshold-invalid (err u407))
(define-constant err-cooldown-invalid (err u408))
(define-constant err-not-authorized (err u409))
(define-constant err-trigger-failed (err u410))
(define-constant err-operator-not-found (err u411))
(define-constant err-invalid-limit (err u412))
(define-constant err-invalid-circuit (err u413))

(define-data-var initialized bool false)
(define-data-var circuit-id-counter uint u0)
(define-data-var event-counter uint u0)

(define-map circuit-breakers
  { circuit-id: uint }
  {
    circuit-name: (string-ascii 50),
    is-paused: bool,
    trigger-threshold: uint,
    cooldown-blocks: uint,
    operator-list: (list 50 principal),
    last-pause-block: uint,
    creation-block: uint
  }
)

(define-map pause-events
  { event-id: uint }
  {
    circuit-id: uint,
    triggered-by: principal,
    event-type: (string-ascii 20),
    event-block: uint
  }
)

;; Validation helper
(define-private (is-valid-circuit (circuit-id uint))
  (is-some (map-get? circuit-breakers { circuit-id: circuit-id }))
)

(define-private (log-event (circuit-id uint) (triggered-by principal) (event-type (string-ascii 20)))
  (let ((event-id (+ (var-get event-counter) u1)))
    (var-set event-counter event-id)
    (map-set pause-events
      { event-id: event-id }
      {
        circuit-id: circuit-id,
        triggered-by: triggered-by,
        event-type: event-type,
        event-block: block-height
      })
    event-id
  )
)

(define-public (initialize-system)
  (begin
    (asserts! (is-eq tx-sender guardian) err-guardian-only)
    (asserts! (not (var-get initialized)) err-already-initialized)
    (var-set initialized true)
    (ok true)
  )
)

(define-public (create-circuit
  (circuit-name (string-ascii 50))
  (trigger-threshold uint)
  (cooldown-blocks uint)
  (operator-list (list 50 principal)))
  (begin
    (asserts! (var-get initialized) err-not-initialized)
    (asserts! (> (len circuit-name) u0) err-name-required)
    (asserts! (> trigger-threshold u0) err-threshold-invalid)
    (asserts! (> cooldown-blocks u0) err-cooldown-invalid)
    (asserts! (> (len operator-list) u0) err-invalid-operator)
    (let ((new-circuit-id (+ (var-get circuit-id-counter) u1)))
      (map-set circuit-breakers
        { circuit-id: new-circuit-id }
        {
          circuit-name: circuit-name,
          is-paused: false,
          trigger-threshold: trigger-threshold,
          cooldown-blocks: cooldown-blocks,
          operator-list: operator-list,
          last-pause-block: u0,
          creation-block: block-height
        })
      (var-set circuit-id-counter new-circuit-id)
      (log-event new-circuit-id tx-sender "created")
      (ok new-circuit-id)
    )
  )
)

(define-public (engage-pause (circuit-id uint))
  (begin
    (asserts! (var-get initialized) err-not-initialized)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
      (asserts! (is-some (index-of (get operator-list circuit) tx-sender)) err-not-authorized)
      (asserts! (not (get is-paused circuit)) err-circuit-open)
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit { is-paused: true, last-pause-block: block-height }))
      (log-event circuit-id tx-sender "paused")
      (ok true)
    )
  )
)

(define-public (release-pause (circuit-id uint))
  (begin
    (asserts! (var-get initialized) err-not-initialized)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
      (asserts! (is-some (index-of (get operator-list circuit) tx-sender)) err-not-authorized)
      (asserts! (get is-paused circuit) err-circuit-closed)
      (asserts! (>= (- block-height (get last-pause-block circuit)) (get cooldown-blocks circuit)) err-cooldown-invalid)
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit { is-paused: false }))
      (log-event circuit-id tx-sender "resumed")
      (ok true)
    )
  )
)

(define-public (add-operator (circuit-id uint) (new-operator principal))
  (begin
    (asserts! (is-eq tx-sender guardian) err-guardian-only)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit {
          operator-list: (unwrap! (as-max-len? (append (get operator-list circuit) new-operator) u50) err-invalid-operator)
        }))
      (log-event circuit-id new-operator "operator-added")
      (ok true)
    )
  )
)

(define-public (update-threshold (circuit-id uint) (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender guardian) err-guardian-only)
    (asserts! (> new-threshold u0) err-threshold-invalid)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit { trigger-threshold: new-threshold }))
      (log-event circuit-id tx-sender "threshold-updated")
      (ok true)
    )
  )
)

;; NEW FUNCTION 1: Remove operator from circuit
(define-public (remove-operator (circuit-id uint) (operator-to-remove principal))
  (begin
    (asserts! (is-eq tx-sender guardian) err-guardian-only)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let (
      (circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator))
      (filtered-list (filter is-not-target-operator (get operator-list circuit)))
    )
      (asserts! (is-some (index-of (get operator-list circuit) operator-to-remove)) err-operator-not-found)
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit {
          operator-list: filtered-list
        }))
      (log-event circuit-id operator-to-remove "operator-removed")
      (ok true)
    )
  )
)

(define-data-var operator-to-remove-temp principal tx-sender)

(define-private (is-not-target-operator (operator principal))
  (not (is-eq operator (var-get operator-to-remove-temp)))
)

;; Helper to set removal target before filtering
(define-private (set-removal-target (target principal))
  (begin
    (var-set operator-to-remove-temp target)
    true
  )
)

;; NEW FUNCTION 2: Update cooldown period for a circuit
(define-public (update-cooldown (circuit-id uint) (new-cooldown uint))
  (begin
    (asserts! (is-eq tx-sender guardian) err-guardian-only)
    (asserts! (> new-cooldown u0) err-cooldown-invalid)
    (asserts! (is-valid-circuit circuit-id) err-invalid-circuit)
    (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
      (map-set circuit-breakers
        { circuit-id: circuit-id }
        (merge circuit { cooldown-blocks: new-cooldown }))
      (log-event circuit-id tx-sender "cooldown-updated")
      (ok true)
    )
  )
)

;; NEW FUNCTION 3: Get recent events (returns last N events metadata)
(define-read-only (get-recent-events (limit uint))
  (let (
    (total (var-get event-counter))
    (safe-limit (if (<= limit u20) limit u20))
    (start-id (if (> total safe-limit) (- total safe-limit) u1))
  )
    (ok {
      total-events: total,
      start-id: start-id,
      limit: safe-limit
    })
  )
)

;; Original read-only functions
(define-read-only (get-circuit-status (circuit-id uint))
  (ok (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator))
)

(define-read-only (is-circuit-paused (circuit-id uint))
  (let ((circuit (unwrap! (map-get? circuit-breakers { circuit-id: circuit-id }) err-invalid-operator)))
    (ok (get is-paused circuit))
  )
)

(define-read-only (get-event (event-id uint))
  (ok (unwrap! (map-get? pause-events { event-id: event-id }) err-trigger-failed))
)

(define-read-only (get-total-events)
  (ok (var-get event-counter))
)

;; Additional read-only helper
(define-read-only (get-total-circuits)
  (ok (var-get circuit-id-counter))
)