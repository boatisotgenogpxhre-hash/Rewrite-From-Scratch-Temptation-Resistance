;; title: legacy-code-contempt-score
;; version: 1.0.0
;; summary: Track developer contempt for legacy code over time
;; description: A smart contract to quantify and measure how much developers
;; have grown to hate the code they wrote 6 months ago. Tracks contempt scores,
;; code age metrics, paradigm shifts, and historical patterns.

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_SCORE (err u101))
(define-constant ERR_CODEBASE_NOT_FOUND (err u102))
(define-constant ERR_INVALID_AGE (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_INVALID_PARADIGM (err u105))

(define-constant MAX_CONTEMPT_SCORE u100)
(define-constant MIN_CONTEMPT_SCORE u0)
(define-constant CONTEMPT_DECAY_RATE u5)
(define-constant AGE_MULTIPLIER u2)

;; data vars
(define-data-var total-codebases uint u0)
(define-data-var global-average-contempt uint u0)
(define-data-var paradigm-shift-count uint u0)

;; data maps
;; Map codebase to its contempt metrics
(define-map codebase-contempt
  { owner: principal, codebase-id: uint }
  {
    contempt-score: uint,
    code-age-months: uint,
    last-updated: uint,
    paradigm-shifts: uint,
    initial-score: uint,
    peak-contempt: uint,
    active: bool
  }
)

;; Map to track paradigm shift impacts
(define-map paradigm-history
  { owner: principal, shift-id: uint }
  {
    codebase-id: uint,
    old-paradigm: (string-ascii 50),
    new-paradigm: (string-ascii 50),
    contempt-increase: uint,
    timestamp: uint
  }
)

;; Map to track developer statistics
(define-map developer-stats
  principal
  {
    total-codebases: uint,
    average-contempt: uint,
    total-paradigm-shifts: uint,
    highest-contempt: uint,
    last-activity: uint
  }
)

;; Map to store historical contempt snapshots
(define-map contempt-snapshots
  { owner: principal, codebase-id: uint, snapshot-id: uint }
  {
    contempt-score: uint,
    recorded-at: uint
  }
)

;; public functions

;; Register a new codebase to track contempt
(define-public (register-codebase (codebase-id uint) (initial-contempt uint) (code-age uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (<= initial-contempt MAX_CONTEMPT_SCORE) ERR_INVALID_SCORE)
    (asserts! (> code-age u0) ERR_INVALID_AGE)
    (asserts! (is-none (map-get? codebase-contempt { owner: caller, codebase-id: codebase-id })) ERR_ALREADY_EXISTS)
    
    (map-set codebase-contempt
      { owner: caller, codebase-id: codebase-id }
      {
        contempt-score: initial-contempt,
        code-age-months: code-age,
        last-updated: stacks-block-height,
        paradigm-shifts: u0,
        initial-score: initial-contempt,
        peak-contempt: initial-contempt,
        active: true
      }
    )
    
    (var-set total-codebases (+ (var-get total-codebases) u1))
    (update-developer-stats caller initial-contempt)
    (ok true)
  )
)

;; Update contempt score for a codebase
(define-public (update-contempt (codebase-id uint) (new-score uint))
  (let
    (
      (caller tx-sender)
      (codebase (unwrap! (map-get? codebase-contempt { owner: caller, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
    )
    (asserts! (<= new-score MAX_CONTEMPT_SCORE) ERR_INVALID_SCORE)
    (asserts! (get active codebase) ERR_CODEBASE_NOT_FOUND)
    
    (let
      (
        (updated-peak (if (> new-score (get peak-contempt codebase)) new-score (get peak-contempt codebase)))
      )
      (map-set codebase-contempt
        { owner: caller, codebase-id: codebase-id }
        (merge codebase {
          contempt-score: new-score,
          last-updated: stacks-block-height,
          peak-contempt: updated-peak
        })
      )
      (update-developer-stats caller new-score)
      (ok true)
    )
  )
)

;; Record a paradigm shift event
(define-public (record-paradigm-shift 
  (codebase-id uint) 
  (old-paradigm (string-ascii 50)) 
  (new-paradigm (string-ascii 50))
  (contempt-boost uint))
  (let
    (
      (caller tx-sender)
      (codebase (unwrap! (map-get? codebase-contempt { owner: caller, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
      (shift-id (var-get paradigm-shift-count))
    )
    (asserts! (get active codebase) ERR_CODEBASE_NOT_FOUND)
    (asserts! (<= contempt-boost u50) ERR_INVALID_SCORE)
    
    (let
      (
        (new-contempt (+ (get contempt-score codebase) contempt-boost))
        (capped-contempt (if (> new-contempt MAX_CONTEMPT_SCORE) MAX_CONTEMPT_SCORE new-contempt))
      )
      (map-set paradigm-history
        { owner: caller, shift-id: shift-id }
        {
          codebase-id: codebase-id,
          old-paradigm: old-paradigm,
          new-paradigm: new-paradigm,
          contempt-increase: contempt-boost,
          timestamp: stacks-block-height
        }
      )
      
      (map-set codebase-contempt
        { owner: caller, codebase-id: codebase-id }
        (merge codebase {
          contempt-score: capped-contempt,
          paradigm-shifts: (+ (get paradigm-shifts codebase) u1),
          last-updated: stacks-block-height,
          peak-contempt: (if (> capped-contempt (get peak-contempt codebase)) capped-contempt (get peak-contempt codebase))
        })
      )
      
      (var-set paradigm-shift-count (+ shift-id u1))
      (ok true)
    )
  )
)

;; Age the codebase and automatically increase contempt
(define-public (age-codebase (codebase-id uint) (months-passed uint))
  (let
    (
      (caller tx-sender)
      (codebase (unwrap! (map-get? codebase-contempt { owner: caller, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
    )
    (asserts! (> months-passed u0) ERR_INVALID_AGE)
    (asserts! (get active codebase) ERR_CODEBASE_NOT_FOUND)
    
    (let
      (
        (contempt-increase (* months-passed AGE_MULTIPLIER))
        (new-contempt (+ (get contempt-score codebase) contempt-increase))
        (capped-contempt (if (> new-contempt MAX_CONTEMPT_SCORE) MAX_CONTEMPT_SCORE new-contempt))
        (new-age (+ (get code-age-months codebase) months-passed))
      )
      (map-set codebase-contempt
        { owner: caller, codebase-id: codebase-id }
        (merge codebase {
          contempt-score: capped-contempt,
          code-age-months: new-age,
          last-updated: stacks-block-height,
          peak-contempt: (if (> capped-contempt (get peak-contempt codebase)) capped-contempt (get peak-contempt codebase))
        })
      )
      (ok true)
    )
  )
)

;; Deactivate a codebase (e.g., after successful rewrite)
(define-public (deactivate-codebase (codebase-id uint))
  (let
    (
      (caller tx-sender)
      (codebase (unwrap! (map-get? codebase-contempt { owner: caller, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
    )
    (map-set codebase-contempt
      { owner: caller, codebase-id: codebase-id }
      (merge codebase { active: false })
    )
    (ok true)
  )
)

;; read only functions

;; Get contempt score for a specific codebase
(define-read-only (get-contempt-score (owner principal) (codebase-id uint))
  (ok (map-get? codebase-contempt { owner: owner, codebase-id: codebase-id }))
)

;; Get developer statistics
(define-read-only (get-developer-stats (developer principal))
  (ok (map-get? developer-stats developer))
)

;; Get paradigm shift history
(define-read-only (get-paradigm-shift (owner principal) (shift-id uint))
  (ok (map-get? paradigm-history { owner: owner, shift-id: shift-id }))
)

;; Calculate age-adjusted contempt score
(define-read-only (calculate-adjusted-contempt (owner principal) (codebase-id uint))
  (let
    (
      (codebase (unwrap! (map-get? codebase-contempt { owner: owner, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
    )
    (ok (* (get contempt-score codebase) (get code-age-months codebase)))
  )
)

;; Get total number of tracked codebases
(define-read-only (get-total-codebases)
  (ok (var-get total-codebases))
)

;; Get global average contempt
(define-read-only (get-global-average)
  (ok (var-get global-average-contempt))
)

;; Check if codebase needs intervention (contempt > 80)
(define-read-only (needs-intervention (owner principal) (codebase-id uint))
  (let
    (
      (codebase (unwrap! (map-get? codebase-contempt { owner: owner, codebase-id: codebase-id }) ERR_CODEBASE_NOT_FOUND))
    )
    (ok (> (get contempt-score codebase) u80))
  )
)

;; private functions

;; Update developer statistics
(define-private (update-developer-stats (developer principal) (contempt uint))
  (let
    (
      (current-stats (default-to 
        { total-codebases: u0, average-contempt: u0, total-paradigm-shifts: u0, highest-contempt: u0, last-activity: u0 }
        (map-get? developer-stats developer)
      ))
    )
    (map-set developer-stats
      developer
      {
        total-codebases: (get total-codebases current-stats),
        average-contempt: contempt,
        total-paradigm-shifts: (get total-paradigm-shifts current-stats),
        highest-contempt: (if (> contempt (get highest-contempt current-stats)) contempt (get highest-contempt current-stats)),
        last-activity: stacks-block-height
      }
    )
  )
)
