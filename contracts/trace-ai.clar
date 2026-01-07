;; TraceAI - On-Chain AI Explainability Tracker
;; A comprehensive smart contract for logging and tracking AI model reasoning traces

;; =================
;; ERROR CONSTANTS
;; =================
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-MODEL-NOT-FOUND (err u101))
(define-constant ERR-TRACE-NOT-FOUND (err u102))
(define-constant ERR-PREDICTION-NOT-FOUND (err u103))
(define-constant ERR-INVALID-INPUT (err u104))
(define-constant ERR-MODEL-INACTIVE (err u105))
(define-constant ERR-ALREADY-EXISTS (err u106))
(define-constant ERR-INVALID-CONFIDENCE (err u107))
(define-constant ERR-EMPTY-REASONING-STEPS (err u108))
(define-constant ERR-INVALID-MODEL-OWNER (err u109))
(define-constant ERR-TRACE-LIMIT-EXCEEDED (err u110))

;; =================
;; DATA VARIABLES
;; =================
(define-data-var next-model-id uint u1)
(define-data-var next-trace-id uint u1)
(define-data-var next-prediction-id uint u1)
(define-data-var contract-owner principal tx-sender)
(define-data-var total-models uint u0)
(define-data-var total-traces uint u0)
(define-data-var total-predictions uint u0)
(define-data-var max-reasoning-steps uint u10)
(define-data-var max-traces-per-model uint u1000)

;; =================
;; DATA STRUCTURES
;; =================

;; Model structure for AI models
(define-map models
  { id: uint }
  {
    id: uint,
    name: (string-ascii 64),
    version: (string-ascii 32),
    owner: principal,
    description: (string-utf8 256),
    active: bool,
    created-at: uint,
    total-traces: uint,
    total-predictions: uint
  }
)

;; Reasoning trace structure
(define-map reasoning-traces
  { id: uint }
  {
    id: uint,
    model-id: uint,
    input-data: (string-utf8 512),
    reasoning-steps: (list 10 (string-utf8 128)),
    explanation: (string-utf8 256),
    confidence: uint,
    created-at: uint,
    created-by: principal,
    has-prediction: bool
  }
)

;; Prediction structure
(define-map predictions
  { id: uint }
  {
    id: uint,
    model-id: uint,
    trace-id: uint,
    output: (string-utf8 256),
    confidence: uint,
    metadata: (string-utf8 128),
    timestamp: uint,
    created-by: principal
  }
)

;; Model ownership mapping
(define-map model-owners
  { model-id: uint }
  { owner: principal }
)

;; Model statistics
(define-map model-stats
  { model-id: uint }
  {
    avg-confidence: uint,
    last-used: uint,
    success-count: uint,
    total-usage: uint
  }
)

;; User trace counts
(define-map user-trace-counts
  { user: principal, model-id: uint }
  { count: uint }
)

;; =================
;; PRIVATE FUNCTIONS
;; =================

;; Validate confidence score (0-100)
(define-private (is-valid-confidence (confidence uint))
  (<= confidence u100)
)

;; Validate reasoning steps list
(define-private (is-valid-reasoning-steps (steps (list 10 (string-utf8 128))))
  (and
    (> (len steps) u0)
    (<= (len steps) (var-get max-reasoning-steps))
  )
)

;; Check if model exists and is active
(define-private (is-model-active (model-id uint))
  (match (map-get? models { id: model-id })
    model-data (get active model-data)
    false
  )
)

;; Check if user is model owner
(define-private (is-model-owner (model-id uint) (user principal))
  (match (map-get? model-owners { model-id: model-id })
    owner-data (is-eq (get owner owner-data) user)
    false
  )
)

;; Update model statistics
(define-private (update-model-stats (model-id uint) (confidence uint))
  (let
    (
      (current-stats (default-to
        { avg-confidence: u0, last-used: u0, success-count: u0, total-usage: u0 }
        (map-get? model-stats { model-id: model-id })
      ))
      (new-total (+ (get total-usage current-stats) u1))
      (new-avg (/ (+ (* (get avg-confidence current-stats) (get total-usage current-stats)) confidence) new-total))
    )
    (map-set model-stats
      { model-id: model-id }
      {
        avg-confidence: new-avg,
        last-used: stacks-block-height,
        success-count: (+ (get success-count current-stats) u1),
        total-usage: new-total
      }
    )
  )
)

;; Increment user trace count for a model
(define-private (increment-user-trace-count (user principal) (model-id uint))
  (let
    (
      (current-count (default-to
        { count: u0 }
        (map-get? user-trace-counts { user: user, model-id: model-id })
      ))
    )
    (map-set user-trace-counts
      { user: user, model-id: model-id }
      { count: (+ (get count current-count) u1) }
    )
  )
)

;; =================
;; PUBLIC FUNCTIONS
;; =================

;; Register a new AI model
(define-public (register-model (name (string-ascii 64)) (version (string-ascii 32)) (description (string-utf8 256)))
  (let
    (
      (model-id (var-get next-model-id))
      (caller tx-sender)
    )
    ;; Input validation
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len version) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    
    ;; Create model
    (map-set models
      { id: model-id }
      {
        id: model-id,
        name: name,
        version: version,
        owner: caller,
        description: description,
        active: true,
        created-at: stacks-block-height,
        total-traces: u0,
        total-predictions: u0
      }
    )
    
    ;; Set model ownership
    (map-set model-owners
      { model-id: model-id }
      { owner: caller }
    )
    
    ;; Initialize model stats
    (map-set model-stats
      { model-id: model-id }
      {
        avg-confidence: u0,
        last-used: stacks-block-height,
        success-count: u0,
        total-usage: u0
      }
    )
    
    ;; Update counters
    (var-set next-model-id (+ model-id u1))
    (var-set total-models (+ (var-get total-models) u1))
    
    (ok model-id)
  )
)

;; Log a reasoning trace for a model
(define-public (log-reasoning-trace 
    (model-id uint) 
    (input-data (string-utf8 512))
    (reasoning-steps (list 10 (string-utf8 128)))
    (explanation (string-utf8 256))
    (confidence uint)
  )
  (let
    (
      (trace-id (var-get next-trace-id))
      (caller tx-sender)
      (current-model (unwrap! (map-get? models { id: model-id }) ERR-MODEL-NOT-FOUND))
    )
    ;; Validation checks
    (asserts! (get active current-model) ERR-MODEL-INACTIVE)
    (asserts! (is-valid-confidence confidence) ERR-INVALID-CONFIDENCE)
    (asserts! (is-valid-reasoning-steps reasoning-steps) ERR-EMPTY-REASONING-STEPS)
    (asserts! (> (len input-data) u0) ERR-INVALID-INPUT)
    (asserts! (> (len explanation) u0) ERR-INVALID-INPUT)
    
    ;; Check trace limit per model
    (let
      (
        (user-count (default-to
          { count: u0 }
          (map-get? user-trace-counts { user: caller, model-id: model-id })
        ))
      )
      (asserts! (< (get count user-count) (var-get max-traces-per-model)) ERR-TRACE-LIMIT-EXCEEDED)
    )
    
    ;; Create reasoning trace
    (map-set reasoning-traces
      { id: trace-id }
      {
        id: trace-id,
        model-id: model-id,
        input-data: input-data,
        reasoning-steps: reasoning-steps,
        explanation: explanation,
        confidence: confidence,
        created-at: stacks-block-height,
        created-by: caller,
        has-prediction: false
      }
    )
    
    ;; Update model total traces
    (map-set models
      { id: model-id }
      (merge current-model { total-traces: (+ (get total-traces current-model) u1) })
    )
    
    ;; Update statistics and counters
    (update-model-stats model-id confidence)
    (increment-user-trace-count caller model-id)
    (var-set next-trace-id (+ trace-id u1))
    (var-set total-traces (+ (var-get total-traces) u1))
    
    (ok trace-id)
  )
)

;; Store a prediction linked to a reasoning trace
(define-public (store-prediction 
    (model-id uint)
    (trace-id uint)
    (output (string-utf8 256))
    (confidence uint)
    (metadata (string-utf8 128))
  )
  (let
    (
      (prediction-id (var-get next-prediction-id))
      (caller tx-sender)
      (current-model (unwrap! (map-get? models { id: model-id }) ERR-MODEL-NOT-FOUND))
      (current-trace (unwrap! (map-get? reasoning-traces { id: trace-id }) ERR-TRACE-NOT-FOUND))
    )
    ;; Validation checks
    (asserts! (get active current-model) ERR-MODEL-INACTIVE)
    (asserts! (is-eq (get model-id current-trace) model-id) ERR-INVALID-INPUT)
    (asserts! (is-valid-confidence confidence) ERR-INVALID-CONFIDENCE)
    (asserts! (> (len output) u0) ERR-INVALID-INPUT)
    
    ;; Create prediction
    (map-set predictions
      { id: prediction-id }
      {
        id: prediction-id,
        model-id: model-id,
        trace-id: trace-id,
        output: output,
        confidence: confidence,
        metadata: metadata,
        timestamp: stacks-block-height,
        created-by: caller
      }
    )
    
    ;; Update trace to indicate it has a prediction
    (map-set reasoning-traces
      { id: trace-id }
      (merge current-trace { has-prediction: true })
    )
    
    ;; Update model total predictions
    (map-set models
      { id: model-id }
      (merge current-model { total-predictions: (+ (get total-predictions current-model) u1) })
    )
    
    ;; Update counters
    (var-set next-prediction-id (+ prediction-id u1))
    (var-set total-predictions (+ (var-get total-predictions) u1))
    
    (ok prediction-id)
  )
)

;; Update model status (activate/deactivate)
(define-public (update-model-status (model-id uint) (active bool))
  (let
    (
      (current-model (unwrap! (map-get? models { id: model-id }) ERR-MODEL-NOT-FOUND))
      (caller tx-sender)
    )
    ;; Check authorization
    (asserts! (or (is-eq caller (var-get contract-owner)) 
                  (is-model-owner model-id caller)) ERR-NOT-AUTHORIZED)
    
    ;; Update model status
    (map-set models
      { id: model-id }
      (merge current-model { active: active })
    )
    
    (ok true)
  )
)

;; Update model description
(define-public (update-model-description (model-id uint) (new-description (string-utf8 256)))
  (let
    (
      (current-model (unwrap! (map-get? models { id: model-id }) ERR-MODEL-NOT-FOUND))
      (caller tx-sender)
    )
    ;; Check authorization and input validation
    (asserts! (is-model-owner model-id caller) ERR-NOT-AUTHORIZED)
    (asserts! (> (len new-description) u0) ERR-INVALID-INPUT)
    
    ;; Update model description
    (map-set models
      { id: model-id }
      (merge current-model { description: new-description })
    )
    
    (ok true)
  )
)

;; =================
;; READ-ONLY FUNCTIONS
;; =================

;; Get model information by ID
(define-read-only (get-model (model-id uint))
  (map-get? models { id: model-id })
)

;; Get reasoning trace by ID
(define-read-only (get-reasoning-trace (trace-id uint))
  (map-get? reasoning-traces { id: trace-id })
)

;; Get prediction by ID
(define-read-only (get-prediction (prediction-id uint))
  (map-get? predictions { id: prediction-id })
)

;; Get model statistics
(define-read-only (get-model-stats (model-id uint))
  (map-get? model-stats { model-id: model-id })
)

;; Get user trace count for a model
(define-read-only (get-user-trace-count (user principal) (model-id uint))
  (default-to
    { count: u0 }
    (map-get? user-trace-counts { user: user, model-id: model-id })
  )
)

;; Check if user owns a model
(define-read-only (is-user-model-owner (model-id uint) (user principal))
  (is-model-owner model-id user)
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-models: (var-get total-models),
    total-traces: (var-get total-traces),
    total-predictions: (var-get total-predictions),
    next-model-id: (var-get next-model-id),
    next-trace-id: (var-get next-trace-id),
    next-prediction-id: (var-get next-prediction-id),
    contract-owner: (var-get contract-owner)
  }
)

;; Get contract configuration
(define-read-only (get-contract-config)
  {
    max-reasoning-steps: (var-get max-reasoning-steps),
    max-traces-per-model: (var-get max-traces-per-model)
  }
)

;; Check if model is active
(define-read-only (is-model-active-check (model-id uint))
  (is-model-active model-id)
)

;; Validate confidence score
(define-read-only (validate-confidence (confidence uint))
  (is-valid-confidence confidence)
)

;; =================
;; ADMIN FUNCTIONS
;; =================

;; Update contract configuration (owner only)
(define-public (update-config (max-steps uint) (max-traces uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (asserts! (and (> max-steps u0) (<= max-steps u20)) ERR-INVALID-INPUT)
    (asserts! (and (> max-traces u0) (<= max-traces u10000)) ERR-INVALID-INPUT)
    
    (var-set max-reasoning-steps max-steps)
    (var-set max-traces-per-model max-traces)
    
    (ok true)
  )
)

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; title: trace-ai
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

