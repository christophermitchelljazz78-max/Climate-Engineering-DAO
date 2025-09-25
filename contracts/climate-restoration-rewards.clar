;; climate-restoration-rewards
;; Tokens for successful atmospheric restoration and environmental healing projects
;; Reward successful climate interventions and distribute tokens based on measurable environmental impact

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-insufficient-balance (err u401))
(define-constant err-invalid-amount (err u402))
(define-constant err-project-not-found (err u403))
(define-constant err-reward-already-claimed (err u404))
(define-constant err-invalid-impact-score (err u405))
(define-constant err-unauthorized-verifier (err u406))
(define-constant err-minimum-impact-not-met (err u407))

;; Token constants
(define-constant token-name "Climate Restoration Rewards")
(define-constant token-symbol "CRR")
(define-constant token-decimals u6)
(define-constant token-max-supply u100000000000000) ;; 100M tokens with 6 decimals
(define-constant min-impact-threshold u50) ;; Minimum 50% impact score for rewards

;; Reward multipliers
(define-constant high-impact-multiplier u200) ;; 2x for >90% impact
(define-constant medium-impact-multiplier u150) ;; 1.5x for >70% impact
(define-constant base-impact-multiplier u100) ;; 1x for >50% impact

;; data vars
(define-data-var token-total-supply uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-verified-projects uint u0)
(define-data-var reward-pool uint u50000000000000) ;; 50M tokens for rewards

;; Token balances
(define-map token-balances
  { holder: principal }
  { balance: uint }
)

;; Token allowances for transfers
(define-map token-allowances
  { owner: principal, spender: principal }
  { allowance: uint }
)

;; Project rewards tracking
(define-map project-rewards
  { project-id: uint }
  {
    base-reward: uint,
    impact-multiplier: uint,
    total-reward: uint,
    claimed: bool,
    claim-date: (optional uint),
    beneficiary: principal,
    carbon-captured: uint,
    impact-score: uint,
    verification-date: uint
  }
)

;; Impact verifiers authorization
(define-map authorized-verifiers
  { verifier: principal }
  { authorized: bool, verification-count: uint }
)

;; Reward distribution history
(define-map reward-history
  { recipient: principal }
  {
    total-earned: uint,
    projects-completed: uint,
    last-reward-date: uint,
    average-impact-score: uint
  }
)

;; Monthly reward statistics
(define-map monthly-stats
  { year: uint, month: uint }
  {
    rewards-distributed: uint,
    projects-completed: uint,
    total-carbon-captured: uint,
    average-impact-score: uint
  }
)

;; Staking for enhanced rewards
(define-map staked-tokens
  { staker: principal }
  {
    amount: uint,
    stake-date: uint,
    reward-multiplier: uint, ;; bonus percentage
    lock-period: uint
  }
)

;; Milestone-based rewards
(define-map milestone-rewards
  { milestone-type: (string-ascii 50) }
  {
    reward-amount: uint,
    total-claimed: uint,
    active: bool
  }
)

;; private functions
(define-private (is-authorized-verifier (verifier principal))
  (default-to false (get authorized (map-get? authorized-verifiers { verifier: verifier })))
)

(define-private (calculate-impact-multiplier (impact-score uint))
  (if (>= impact-score u90)
    high-impact-multiplier
    (if (>= impact-score u70)
      medium-impact-multiplier
      base-impact-multiplier
    )
  )
)

(define-private (calculate-base-reward (carbon-captured uint))
  ;; Base reward: 1 token per ton of CO2 captured (scaled by decimals)
  (* carbon-captured u1000000) ;; 6 decimal places
)

(define-private (update-monthly-stats (year uint) (month uint) (reward-amount uint) (carbon-captured uint) (impact-score uint))
  (let (
    (current-stats (default-to 
      { rewards-distributed: u0, projects-completed: u0, total-carbon-captured: u0, average-impact-score: u0 }
      (map-get? monthly-stats { year: year, month: month })
    ))
  )
    (map-set monthly-stats
      { year: year, month: month }
      {
        rewards-distributed: (+ (get rewards-distributed current-stats) reward-amount),
        projects-completed: (+ (get projects-completed current-stats) u1),
        total-carbon-captured: (+ (get total-carbon-captured current-stats) carbon-captured),
        average-impact-score: (/ (+ (* (get average-impact-score current-stats) (get projects-completed current-stats)) impact-score)
                                (+ (get projects-completed current-stats) u1))
      }
    )
  )
)

;; public functions

;; Mint initial token supply to contract owner
(define-public (initialize-token-supply)
  (let (
    (initial-supply (var-get reward-pool))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (var-get token-total-supply) u0) (err u408)) ;; Can only initialize once
    
    (map-set token-balances
      { holder: contract-owner }
      { balance: initial-supply }
    )
    
    (var-set token-total-supply initial-supply)
    (ok true)
  )
)

;; Add authorized verifier
(define-public (add-authorized-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-verifiers
      { verifier: verifier }
      { authorized: true, verification-count: u0 }
    ))
  )
)

;; Transfer tokens
(define-public (transfer (amount uint) (recipient principal))
  (let (
    (sender-balance (default-to u0 (get balance (map-get? token-balances { holder: tx-sender }))))
    (recipient-balance (default-to u0 (get balance (map-get? token-balances { holder: recipient }))))
  )
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set token-balances
      { holder: tx-sender }
      { balance: (- sender-balance amount) }
    )
    
    (map-set token-balances
      { holder: recipient }
      { balance: (+ recipient-balance amount) }
    )
    
    (ok true)
  )
)

;; Verify project impact and set up reward
(define-public (verify-project-impact
    (project-id uint)
    (beneficiary principal)
    (carbon-captured uint)
    (impact-score uint)
  )
  (let (
    (current-time u1000000)
    (base-reward (calculate-base-reward carbon-captured))
    (multiplier (calculate-impact-multiplier impact-score))
    (total-reward (/ (* base-reward multiplier) u100))
    (verifier-data (unwrap! (map-get? authorized-verifiers { verifier: tx-sender }) err-unauthorized-verifier))
  )
    (asserts! (get authorized verifier-data) err-unauthorized-verifier)
    (asserts! (>= impact-score min-impact-threshold) err-minimum-impact-not-met)
    (asserts! (<= impact-score u100) err-invalid-impact-score)
    (asserts! (> carbon-captured u0) err-invalid-amount)
    
    ;; Record project reward details
    (map-set project-rewards
      { project-id: project-id }
      {
        base-reward: base-reward,
        impact-multiplier: multiplier,
        total-reward: total-reward,
        claimed: false,
        claim-date: none,
        beneficiary: beneficiary,
        carbon-captured: carbon-captured,
        impact-score: impact-score,
        verification-date: current-time
      }
    )
    
    ;; Update verifier stats
    (map-set authorized-verifiers
      { verifier: tx-sender }
      (merge verifier-data { verification-count: (+ (get verification-count verifier-data) u1) })
    )
    
    (var-set total-verified-projects (+ (var-get total-verified-projects) u1))
    (ok total-reward)
  )
)

;; Claim project rewards
(define-public (claim-project-reward (project-id uint))
  (let (
    (reward-data (unwrap! (map-get? project-rewards { project-id: project-id }) err-project-not-found))
    (current-time u1000000)
    (beneficiary (get beneficiary reward-data))
    (reward-amount (get total-reward reward-data))
  )
    (asserts! (is-eq tx-sender beneficiary) (err u409))
    (asserts! (not (get claimed reward-data)) err-reward-already-claimed)
    
    ;; Transfer reward tokens from contract to beneficiary
    (let (
      (contract-balance (default-to u0 (get balance (map-get? token-balances { holder: contract-owner }))))
      (beneficiary-balance (default-to u0 (get balance (map-get? token-balances { holder: beneficiary }))))
    )
      (asserts! (>= contract-balance reward-amount) err-insufficient-balance)
      
      (map-set token-balances
        { holder: contract-owner }
        { balance: (- contract-balance reward-amount) }
      )
      
      (map-set token-balances
        { holder: beneficiary }
        { balance: (+ beneficiary-balance reward-amount) }
      )
    )
    
    ;; Mark reward as claimed
    (map-set project-rewards
      { project-id: project-id }
      (merge reward-data {
        claimed: true,
        claim-date: (some current-time)
      })
    )
    
    ;; Update reward history
    (let (
      (current-history (default-to
        { total-earned: u0, projects-completed: u0, last-reward-date: u0, average-impact-score: u0 }
        (map-get? reward-history { recipient: beneficiary })
      ))
      (new-projects-completed (+ (get projects-completed current-history) u1))
      (new-avg-score (/ (+ (* (get average-impact-score current-history) (get projects-completed current-history)) (get impact-score reward-data))
                       new-projects-completed))
    )
      (map-set reward-history
        { recipient: beneficiary }
        {
          total-earned: (+ (get total-earned current-history) reward-amount),
          projects-completed: new-projects-completed,
          last-reward-date: current-time,
          average-impact-score: new-avg-score
        }
      )
    )
    
    ;; Update monthly statistics
    (let (
      (year (/ current-time u31536000)) ;; Approximate year calculation
      (month (/ (mod current-time u31536000) u2628000)) ;; Approximate month
    )
      (update-monthly-stats year month reward-amount (get carbon-captured reward-data) (get impact-score reward-data))
    )
    
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
    (ok reward-amount)
  )
)

;; Stake tokens for enhanced rewards
(define-public (stake-tokens (amount uint) (lock-period uint))
  (let (
    (staker-balance (default-to u0 (get balance (map-get? token-balances { holder: tx-sender }))))
    (current-time u1000000)
    (multiplier (if (>= lock-period u31536000) u125 ;; 25% bonus for 1+ year
                   (if (>= lock-period u15552000) u115 ;; 15% bonus for 6+ months
                     u105))) ;; 5% bonus for shorter periods
  )
    (asserts! (>= staker-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= lock-period u2628000) (err u410)) ;; Minimum 1 month lock
    
    ;; Transfer tokens to staking
    (map-set token-balances
      { holder: tx-sender }
      { balance: (- staker-balance amount) }
    )
    
    ;; Record staking details
    (map-set staked-tokens
      { staker: tx-sender }
      {
        amount: amount,
        stake-date: current-time,
        reward-multiplier: multiplier,
        lock-period: lock-period
      }
    )
    
    (ok true)
  )
)

;; Set milestone rewards
(define-public (set-milestone-reward (milestone-type (string-ascii 50)) (reward-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> reward-amount u0) err-invalid-amount)
    
    (ok (map-set milestone-rewards
      { milestone-type: milestone-type }
      { reward-amount: reward-amount, total-claimed: u0, active: true }
    ))
  )
)

;; Read-only functions

;; Get token balance
(define-read-only (get-balance (holder principal))
  (default-to u0 (get balance (map-get? token-balances { holder: holder })))
)

;; Get project reward details
(define-read-only (get-project-reward (project-id uint))
  (map-get? project-rewards { project-id: project-id })
)

;; Get reward history
(define-read-only (get-reward-history (recipient principal))
  (map-get? reward-history { recipient: recipient })
)

;; Get monthly statistics
(define-read-only (get-monthly-stats (year uint) (month uint))
  (map-get? monthly-stats { year: year, month: month })
)

;; Get staking details
(define-read-only (get-staking-details (staker principal))
  (map-get? staked-tokens { staker: staker })
)

;; Get total token supply
(define-read-only (get-total-supply)
  (var-get token-total-supply)
)

;; Get total rewards distributed
(define-read-only (get-total-rewards-distributed)
  (var-get total-rewards-distributed)
)

;; Get total verified projects
(define-read-only (get-total-verified-projects)
  (var-get total-verified-projects)
)

;; Check if verifier is authorized
(define-read-only (is-verifier-authorized (verifier principal))
  (is-authorized-verifier verifier)
)

;; Get token info
(define-read-only (get-token-info)
  {
    name: token-name,
    symbol: token-symbol,
    decimals: token-decimals,
    total-supply: (var-get token-total-supply),
    max-supply: token-max-supply
  }
)

