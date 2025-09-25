;; intervention-governance-system
;; Democratic voting on proposed geoengineering projects with scientific review
;; Enable community voting, implement scientific peer review processes

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-proposal-not-found (err u301))
(define-constant err-voting-closed (err u302))
(define-constant err-already-voted (err u303))
(define-constant err-insufficient-tokens (err u304))
(define-constant err-unauthorized-reviewer (err u305))
(define-constant err-invalid-proposal-status (err u306))
(define-constant err-voting-not-ended (err u307))

;; Proposal status constants
(define-constant status-draft u0)
(define-constant status-under-review u1)
(define-constant status-voting u2)
(define-constant status-approved u3)
(define-constant status-rejected u4)
(define-constant status-implemented u5)
(define-constant status-cancelled u6)

;; Voting constants
(define-constant min-voting-period u144) ;; ~1 day in blocks
(define-constant max-voting-period u1440) ;; ~10 days in blocks
(define-constant quorum-percentage u20) ;; 20% of total supply needed for quorum
(define-constant approval-threshold u60) ;; 60% of votes needed for approval

;; data vars
(define-data-var proposal-counter uint u0)
(define-data-var total-governance-tokens uint u1000000) ;; 1M governance tokens
(define-data-var governance-token-supply uint u0)
(define-data-var active-proposals uint u0)

;; Governance token balances
(define-map governance-balances
  { holder: principal }
  { balance: uint }
)

;; Proposal data structure
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 200),
    description: (string-ascii 1000),
    proposer: principal,
    project-type: (string-ascii 100),
    funding-requested: uint,
    environmental-impact: (string-ascii 500),
    status: uint,
    created-at: uint,
    voting-start: (optional uint),
    voting-end: (optional uint),
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    scientific-review-score: (optional uint),
    implementation-timeline: uint
  }
)

;; Scientific reviewers
(define-map scientific-reviewers
  { reviewer: principal }
  { authorized: bool, expertise: (string-ascii 100), reputation-score: uint }
)

;; Proposal reviews
(define-map proposal-reviews
  { proposal-id: uint, reviewer: principal }
  {
    technical-score: uint, ;; 0-100
    feasibility-score: uint, ;; 0-100
    environmental-score: uint, ;; 0-100
    overall-score: uint, ;; 0-100
    comments: (string-ascii 500),
    reviewed-at: uint
  }
)

;; Voting records
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint, voted-at: uint }
)

;; Proposal supporters (for funding)
(define-map proposal-supporters
  { proposal-id: uint, supporter: principal }
  { amount: uint, supported-at: uint }
)

;; Governance participation tracking
(define-map participation-history
  { participant: principal }
  { total-votes: uint, proposals-created: uint, last-activity: uint }
)

;; Implementation milestones
(define-map implementation-milestones
  { proposal-id: uint, milestone-id: uint }
  { description: (string-ascii 200), completed: bool, completion-date: (optional uint) }
)

;; private functions
(define-private (is-authorized-reviewer (reviewer principal))
  (default-to false (get authorized (map-get? scientific-reviewers { reviewer: reviewer })))
)

(define-private (calculate-quorum (total-supply uint))
  (/ (* total-supply quorum-percentage) u100)
)

(define-private (has-quorum (proposal-id uint))
  (let (
    (proposal (unwrap-panic (map-get? proposals { proposal-id: proposal-id })))
    (required-quorum (calculate-quorum (var-get governance-token-supply)))
  )
    (>= (get total-votes proposal) required-quorum)
  )
)

(define-private (is-approved (proposal-id uint))
  (let (
    (proposal (unwrap-panic (map-get? proposals { proposal-id: proposal-id })))
    (approval-votes (/ (* (get votes-for proposal) u100) (get total-votes proposal)))
  )
    (>= approval-votes approval-threshold)
  )
)

;; public functions

;; Mint governance tokens to holder
(define-public (mint-governance-tokens (recipient principal) (amount uint))
  (let (
    (current-balance (default-to u0 (get balance (map-get? governance-balances { holder: recipient }))))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= (+ (var-get governance-token-supply) amount) (var-get total-governance-tokens)) (err u308))
    
    (map-set governance-balances
      { holder: recipient }
      { balance: (+ current-balance amount) }
    )
    
    (var-set governance-token-supply (+ (var-get governance-token-supply) amount))
    (ok true)
  )
)

;; Transfer governance tokens
(define-public (transfer-governance-tokens (recipient principal) (amount uint))
  (let (
    (sender-balance (default-to u0 (get balance (map-get? governance-balances { holder: tx-sender }))))
    (recipient-balance (default-to u0 (get balance (map-get? governance-balances { holder: recipient }))))
  )
    (asserts! (>= sender-balance amount) err-insufficient-tokens)
    
    (map-set governance-balances
      { holder: tx-sender }
      { balance: (- sender-balance amount) }
    )
    
    (map-set governance-balances
      { holder: recipient }
      { balance: (+ recipient-balance amount) }
    )
    
    (ok true)
  )
)

;; Add scientific reviewer
(define-public (add-scientific-reviewer 
    (reviewer principal) 
    (expertise (string-ascii 100))
    (reputation-score uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= reputation-score u100) (err u309))
    
    (ok (map-set scientific-reviewers
      { reviewer: reviewer }
      { authorized: true, expertise: expertise, reputation-score: reputation-score }
    ))
  )
)

;; Create new proposal
(define-public (create-proposal
    (title (string-ascii 200))
    (description (string-ascii 1000))
    (project-type (string-ascii 100))
    (funding-requested uint)
    (environmental-impact (string-ascii 500))
    (implementation-timeline uint)
  )
  (let (
    (proposal-id (+ (var-get proposal-counter) u1))
    (current-time u1000000)
    (proposer-balance (default-to u0 (get balance (map-get? governance-balances { holder: tx-sender }))))
  )
    (asserts! (>= proposer-balance u1000) err-insufficient-tokens) ;; Min 1000 tokens to propose
    (asserts! (> funding-requested u0) (err u310))
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        title: title,
        description: description,
        proposer: tx-sender,
        project-type: project-type,
        funding-requested: funding-requested,
        environmental-impact: environmental-impact,
        status: status-draft,
        created-at: current-time,
        voting-start: none,
        voting-end: none,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        scientific-review-score: none,
        implementation-timeline: implementation-timeline
      }
    )
    
    ;; Update participation history
    (let (
      (current-history (default-to 
        { total-votes: u0, proposals-created: u0, last-activity: u0 }
        (map-get? participation-history { participant: tx-sender })
      ))
    )
      (map-set participation-history
        { participant: tx-sender }
        (merge current-history {
          proposals-created: (+ (get proposals-created current-history) u1),
          last-activity: current-time
        })
      )
    )
    
    (var-set proposal-counter proposal-id)
    (var-set active-proposals (+ (var-get active-proposals) u1))
    (ok proposal-id)
  )
)

;; Submit scientific review
(define-public (submit-scientific-review
    (proposal-id uint)
    (technical-score uint)
    (feasibility-score uint)
    (environmental-score uint)
    (comments (string-ascii 500))
  )
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    (current-time u1000000)
    (overall-score (/ (+ technical-score feasibility-score environmental-score) u3))
  )
    (asserts! (is-authorized-reviewer tx-sender) err-unauthorized-reviewer)
    (asserts! (is-eq (get status proposal) status-draft) err-invalid-proposal-status)
    (asserts! (<= technical-score u100) (err u311))
    (asserts! (<= feasibility-score u100) (err u311))
    (asserts! (<= environmental-score u100) (err u311))
    
    (ok (map-set proposal-reviews
      { proposal-id: proposal-id, reviewer: tx-sender }
      {
        technical-score: technical-score,
        feasibility-score: feasibility-score,
        environmental-score: environmental-score,
        overall-score: overall-score,
        comments: comments,
        reviewed-at: current-time
      }
    ))
  )
)

;; Start voting period
(define-public (start-voting (proposal-id uint) (voting-duration uint))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    (current-time u1000000)
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) status-draft) err-invalid-proposal-status)
    (asserts! (>= voting-duration min-voting-period) (err u312))
    (asserts! (<= voting-duration max-voting-period) (err u312))
    
    (ok (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        status: status-voting,
        voting-start: (some (+ current-time u1)),
        voting-end: (some (+ current-time voting-duration u1))
      })
    ))
  )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (support bool))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    (voter-balance (default-to u0 (get balance (map-get? governance-balances { holder: tx-sender }))))
    (current-time u1000000)
    (voting-end (unwrap! (get voting-end proposal) err-voting-closed))
  )
    (asserts! (is-eq (get status proposal) status-voting) err-voting-closed)
    (asserts! (< current-time voting-end) err-voting-closed)
    (asserts! (> voter-balance u0) err-insufficient-tokens)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    ;; Record the vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, weight: voter-balance, voted-at: current-time }
    )
    
    ;; Update proposal vote counts
    (let (
      (new-votes-for (if support (+ (get votes-for proposal) voter-balance) (get votes-for proposal)))
      (new-votes-against (if support (get votes-against proposal) (+ (get votes-against proposal) voter-balance)))
      (new-total-votes (+ (get total-votes proposal) voter-balance))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal {
          votes-for: new-votes-for,
          votes-against: new-votes-against,
          total-votes: new-total-votes
        })
      )
    )
    
    ;; Update participation history
    (let (
      (current-history (default-to 
        { total-votes: u0, proposals-created: u0, last-activity: u0 }
        (map-get? participation-history { participant: tx-sender })
      ))
    )
      (map-set participation-history
        { participant: tx-sender }
        (merge current-history {
          total-votes: (+ (get total-votes current-history) u1),
          last-activity: current-time
        })
      )
    )
    
    (ok true)
  )
)

;; Finalize voting and determine outcome
(define-public (finalize-voting (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-proposal-not-found))
    (current-time u1000000)
    (voting-end (unwrap! (get voting-end proposal) err-voting-closed))
  )
    (asserts! (is-eq (get status proposal) status-voting) err-invalid-proposal-status)
    (asserts! (>= current-time voting-end) err-voting-not-ended)
    
    (let (
      (has-quorum-met (has-quorum proposal-id))
      (is-proposal-approved (is-approved proposal-id))
      (final-status (if (and has-quorum-met is-proposal-approved) status-approved status-rejected))
    )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { status: final-status })
      )
      
      (if (is-eq final-status status-approved)
        (var-set active-proposals (- (var-get active-proposals) u1))
        (var-set active-proposals (- (var-get active-proposals) u1))
      )
      
      (ok final-status)
    )
  )
)

;; Read-only functions

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get scientific review
(define-read-only (get-scientific-review (proposal-id uint) (reviewer principal))
  (map-get? proposal-reviews { proposal-id: proposal-id, reviewer: reviewer })
)

;; Get vote record
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get governance token balance
(define-read-only (get-governance-balance (holder principal))
  (default-to u0 (get balance (map-get? governance-balances { holder: holder })))
)

;; Get participation history
(define-read-only (get-participation-history (participant principal))
  (map-get? participation-history { participant: participant })
)

;; Get proposal counter
(define-read-only (get-proposal-counter)
  (var-get proposal-counter)
)

;; Get total governance token supply
(define-read-only (get-governance-token-supply)
  (var-get governance-token-supply)
)

;; Get active proposals count
(define-read-only (get-active-proposals-count)
  (var-get active-proposals)
)

;; Check if reviewer is authorized
(define-read-only (is-reviewer-authorized (reviewer principal))
  (is-authorized-reviewer reviewer)
)

