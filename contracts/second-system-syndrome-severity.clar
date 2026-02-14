;; title: second-system-syndrome-severity
;; version: 1.0.0
;; summary: Measure the severity of believing a rewrite will fix everything
;; description: A smart contract to track and quantify Second System Syndrome -
;; the dangerous conviction that a complete rewrite will solve all problems.
;; Spoiler: It won't. Monitors rewrite proposals, feature creep, complexity gaps,
;; and historical outcomes to prevent developers from falling into this trap.

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_SEVERITY (err u201))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u202))
(define-constant ERR_ALREADY_EXISTS (err u203))
(define-constant ERR_INVALID_COMPLEXITY (err u204))
(define-constant ERR_PROPOSAL_CLOSED (err u205))
(define-constant ERR_INVALID_OUTCOME (err u206))

(define-constant MAX_SEVERITY u100)
(define-constant MIN_SEVERITY u0)
(define-constant FEATURE_CREEP_THRESHOLD u10)
(define-constant COMPLEXITY_MULTIPLIER u3)
(define-constant WARNING_THRESHOLD u70)

;; data vars
(define-data-var total-proposals uint u0)
(define-data-var successful-rewrites uint u0)
(define-data-var failed-rewrites uint u0)
(define-data-var average-severity uint u0)
(define-data-var total-feature-creep uint u0)

;; data maps
;; Map rewrite proposals to their syndrome metrics
(define-map rewrite-proposals
  { proposer: principal, proposal-id: uint }
  {
    severity-score: uint,
    estimated-complexity: uint,
    actual-complexity: uint,
    planned-features: uint,
    added-features: uint,
    original-system-age: uint,
    created-at: uint,
    completed-at: (optional uint),
    status: (string-ascii 20),
    success: (optional bool)
  }
)

;; Map to track feature creep over time
(define-map feature-creep-log
  { proposer: principal, proposal-id: uint, creep-id: uint }
  {
    feature-description: (string-ascii 100),
    added-at: uint,
    complexity-increase: uint
  }
)

;; Map to track complexity estimation accuracy
(define-map complexity-gaps
  { proposer: principal, proposal-id: uint }
  {
    estimated: uint,
    actual: uint,
    gap-percentage: uint,
    underestimated: bool
  }
)

;; Map to store developer rewrite history
(define-map developer-rewrite-stats
  principal
  {
    total-proposals: uint,
    completed-rewrites: uint,
    abandoned-rewrites: uint,
    average-severity: uint,
    total-feature-creep: uint,
    success-rate: uint,
    highest-severity: uint
  }
)

;; Map to track warning flags for high-risk rewrites
(define-map rewrite-warnings
  { proposer: principal, proposal-id: uint }
  {
    high-severity: bool,
    excessive-scope: bool,
    feature-creep-risk: bool,
    complexity-underestimation: bool,
    warning-count: uint
  }
)

;; public functions

;; Propose a new rewrite
(define-public (propose-rewrite 
  (proposal-id uint) 
  (initial-severity uint) 
  (estimated-complexity uint)
  (planned-features uint)
  (original-age uint))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (<= initial-severity MAX_SEVERITY) ERR_INVALID_SEVERITY)
    (asserts! (> estimated-complexity u0) ERR_INVALID_COMPLEXITY)
    (asserts! (is-none (map-get? rewrite-proposals { proposer: caller, proposal-id: proposal-id })) ERR_ALREADY_EXISTS)
    
    (map-set rewrite-proposals
      { proposer: caller, proposal-id: proposal-id }
      {
        severity-score: initial-severity,
        estimated-complexity: estimated-complexity,
        actual-complexity: u0,
        planned-features: planned-features,
        added-features: u0,
        original-system-age: original-age,
        created-at: stacks-block-height,
        completed-at: none,
        status: "in-progress",
        success: none
      }
    )
    
    ;; Check for warnings
    (if (>= initial-severity WARNING_THRESHOLD)
      (begin
        (map-set rewrite-warnings
          { proposer: caller, proposal-id: proposal-id }
          {
            high-severity: true,
            excessive-scope: (> planned-features FEATURE_CREEP_THRESHOLD),
            feature-creep-risk: false,
            complexity-underestimation: false,
            warning-count: u1
          }
        )
        true
      )
      true
    )
    
    (var-set total-proposals (+ (var-get total-proposals) u1))
    (update-developer-stats caller initial-severity)
    (ok true)
  )
)

;; Update severity score during rewrite
(define-public (update-severity (proposal-id uint) (new-severity uint))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: caller, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (<= new-severity MAX_SEVERITY) ERR_INVALID_SEVERITY)
    (asserts! (is-eq (get status proposal) "in-progress") ERR_PROPOSAL_CLOSED)
    
    (map-set rewrite-proposals
      { proposer: caller, proposal-id: proposal-id }
      (merge proposal { severity-score: new-severity })
    )
    (ok true)
  )
)

;; Record feature creep
(define-public (add-feature-creep 
  (proposal-id uint) 
  (description (string-ascii 100)) 
  (complexity-increase uint))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: caller, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
      (creep-id (get added-features proposal))
    )
    (asserts! (is-eq (get status proposal) "in-progress") ERR_PROPOSAL_CLOSED)
    
    (map-set feature-creep-log
      { proposer: caller, proposal-id: proposal-id, creep-id: creep-id }
      {
        feature-description: description,
        added-at: stacks-block-height,
        complexity-increase: complexity-increase
      }
    )
    
    (let
      (
        (new-added-features (+ (get added-features proposal) u1))
        (increased-severity (+ (get severity-score proposal) (* complexity-increase u2)))
        (capped-severity (if (> increased-severity MAX_SEVERITY) MAX_SEVERITY increased-severity))
      )
      (map-set rewrite-proposals
        { proposer: caller, proposal-id: proposal-id }
        (merge proposal {
          added-features: new-added-features,
          severity-score: capped-severity
        })
      )
      
      ;; Update warnings if feature creep is getting excessive
      (if (>= new-added-features FEATURE_CREEP_THRESHOLD)
        (update-warnings caller proposal-id "feature-creep")
        true
      )
      
      (var-set total-feature-creep (+ (var-get total-feature-creep) u1))
      (ok true)
    )
  )
)

;; Complete a rewrite and record outcome
(define-public (complete-rewrite 
  (proposal-id uint) 
  (actual-complexity uint) 
  (was-successful bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: caller, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (is-eq (get status proposal) "in-progress") ERR_PROPOSAL_CLOSED)
    (asserts! (> actual-complexity u0) ERR_INVALID_COMPLEXITY)
    
    (let
      (
        (estimated (get estimated-complexity proposal))
        (gap (if (> actual-complexity estimated) (- actual-complexity estimated) u0))
        (gap-percentage (if (> estimated u0) (/ (* gap u100) estimated) u0))
        (underestimated (> actual-complexity estimated))
      )
      ;; Record complexity gap
      (map-set complexity-gaps
        { proposer: caller, proposal-id: proposal-id }
        {
          estimated: estimated,
          actual: actual-complexity,
          gap-percentage: gap-percentage,
          underestimated: underestimated
        }
      )
      
      ;; Update proposal
      (map-set rewrite-proposals
        { proposer: caller, proposal-id: proposal-id }
        (merge proposal {
          actual-complexity: actual-complexity,
          completed-at: (some stacks-block-height),
          status: (if was-successful "completed" "failed"),
          success: (some was-successful)
        })
      )
      
      ;; Update global stats
      (if was-successful
        (var-set successful-rewrites (+ (var-get successful-rewrites) u1))
        (var-set failed-rewrites (+ (var-get failed-rewrites) u1))
      )
      
      (ok true)
    )
  )
)

;; Abandon a rewrite
(define-public (abandon-rewrite (proposal-id uint))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: caller, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
    (asserts! (is-eq (get status proposal) "in-progress") ERR_PROPOSAL_CLOSED)
    
    (map-set rewrite-proposals
      { proposer: caller, proposal-id: proposal-id }
      (merge proposal {
        completed-at: (some stacks-block-height),
        status: "abandoned",
        success: (some false)
      })
    )
    
    (var-set failed-rewrites (+ (var-get failed-rewrites) u1))
    (ok true)
  )
)

;; read only functions

;; Get proposal details
(define-read-only (get-proposal (proposer principal) (proposal-id uint))
  (ok (map-get? rewrite-proposals { proposer: proposer, proposal-id: proposal-id }))
)

;; Get developer rewrite statistics
(define-read-only (get-developer-stats (developer principal))
  (ok (map-get? developer-rewrite-stats developer))
)

;; Get feature creep details
(define-read-only (get-feature-creep (proposer principal) (proposal-id uint) (creep-id uint))
  (ok (map-get? feature-creep-log { proposer: proposer, proposal-id: proposal-id, creep-id: creep-id }))
)

;; Get complexity gap analysis
(define-read-only (get-complexity-gap (proposer principal) (proposal-id uint))
  (ok (map-get? complexity-gaps { proposer: proposer, proposal-id: proposal-id }))
)

;; Get warnings for a proposal
(define-read-only (get-warnings (proposer principal) (proposal-id uint))
  (ok (map-get? rewrite-warnings { proposer: proposer, proposal-id: proposal-id }))
)

;; Calculate success rate percentage
(define-read-only (get-success-rate)
  (let
    (
      (total-completed (+ (var-get successful-rewrites) (var-get failed-rewrites)))
    )
    (if (> total-completed u0)
      (ok (/ (* (var-get successful-rewrites) u100) total-completed))
      (ok u0)
    )
  )
)

;; Get total statistics
(define-read-only (get-global-stats)
  (ok {
    total-proposals: (var-get total-proposals),
    successful-rewrites: (var-get successful-rewrites),
    failed-rewrites: (var-get failed-rewrites),
    average-severity: (var-get average-severity),
    total-feature-creep: (var-get total-feature-creep)
  })
)

;; Check if proposal is high risk
(define-read-only (is-high-risk (proposer principal) (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: proposer, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
    (ok (or 
      (>= (get severity-score proposal) WARNING_THRESHOLD)
      (>= (get added-features proposal) FEATURE_CREEP_THRESHOLD)
    ))
  )
)

;; Calculate total feature count (planned + added)
(define-read-only (get-total-features (proposer principal) (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? rewrite-proposals { proposer: proposer, proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    )
    (ok (+ (get planned-features proposal) (get added-features proposal)))
  )
)

;; private functions

;; Update developer statistics
(define-private (update-developer-stats (developer principal) (severity uint))
  (let
    (
      (current-stats (default-to 
        { total-proposals: u0, completed-rewrites: u0, abandoned-rewrites: u0, 
          average-severity: u0, total-feature-creep: u0, success-rate: u0, highest-severity: u0 }
        (map-get? developer-rewrite-stats developer)
      ))
    )
    (map-set developer-rewrite-stats
      developer
      {
        total-proposals: (+ (get total-proposals current-stats) u1),
        completed-rewrites: (get completed-rewrites current-stats),
        abandoned-rewrites: (get abandoned-rewrites current-stats),
        average-severity: severity,
        total-feature-creep: (get total-feature-creep current-stats),
        success-rate: (get success-rate current-stats),
        highest-severity: (if (> severity (get highest-severity current-stats)) severity (get highest-severity current-stats))
      }
    )
  )
)

;; Update warning flags
(define-private (update-warnings (proposer principal) (proposal-id uint) (warning-type (string-ascii 30)))
  (let
    (
      (current-warnings (default-to
        { high-severity: false, excessive-scope: false, feature-creep-risk: false, 
          complexity-underestimation: false, warning-count: u0 }
        (map-get? rewrite-warnings { proposer: proposer, proposal-id: proposal-id })
      ))
    )
    (if (is-eq warning-type "feature-creep")
      (map-set rewrite-warnings
        { proposer: proposer, proposal-id: proposal-id }
        (merge current-warnings {
          feature-creep-risk: true,
          warning-count: (+ (get warning-count current-warnings) u1)
        })
      )
      true
    )
  )
)
