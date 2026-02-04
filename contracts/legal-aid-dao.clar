;; Legal Aid DAO Smart Contract
;; A decentralized platform for funding and managing pro bono legal cases

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-proposal-closed (err u106))
(define-constant err-proposal-active (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-invalid-status (err u109))
(define-constant err-invalid-proposal (err u110))
(define-constant err-voting-ended (err u111))
(define-constant err-voting-active (err u112))
(define-constant err-quorum-not-met (err u113))
(define-constant err-case-not-active (err u114))
(define-constant err-insufficient-voting-power (err u115))

;; Minimum contribution to become a member (1 STX)
(define-constant min-contribution u1000000)

;; Minimum proposal amount (5 STX)
(define-constant min-proposal-amount u5000000)

;; Voting period in blocks (approximately 2 weeks)
(define-constant voting-period u2016)

;; Quorum percentage (20%)
(define-constant quorum-percentage u20)

;; Data Variables
(define-data-var treasury-balance uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var case-counter uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var dao-paused bool false)

;; Data Maps

;; Member information
(define-map members
  principal
  {
    total-contributed: uint,
    voting-power: uint,
    join-block: uint,
    active: bool,
    cases-voted: uint,
    reputation-score: uint
  }
)

;; Proposal information
(define-map proposals
  uint
  {
    proposer: principal,
    case-title: (string-ascii 100),
    case-description: (string-ascii 500),
    requested-amount: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    status: (string-ascii 20),
    funded: bool,
    case-id: (optional uint)
  }
)

;; Track individual votes
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint, voted-at: uint }
)

;; Case tracking
(define-map cases
  uint
  {
    proposal-id: uint,
    lawyer: principal,
    client-info: (string-ascii 200),
    allocated-amount: uint,
    disbursed-amount: uint,
    status: (string-ascii 20),
    start-block: uint,
    completion-block: (optional uint),
    milestones-completed: uint,
    total-milestones: uint,
    outcome: (string-ascii 300)
  }
)

;; Milestone tracking
(define-map case-milestones
  { case-id: uint, milestone-id: uint }
  {
    description: (string-ascii 200),
    amount: uint,
    completed: bool,
    completion-block: (optional uint),
    verified-by: (optional principal)
  }
)

;; Contribution tracking
(define-map contributions
  { contributor: principal, contribution-id: uint }
  { amount: uint, block-height: uint, withdrawn: bool }
)

(define-map member-contribution-counter principal uint)

;; Private Functions

(define-private (calculate-voting-power (amount uint))
  ;; Simple linear voting power based on contribution
  amount
)

(define-private (is-member (account principal))
  (match (map-get? members account)
    member (get active member)
    false
  )
)

(define-private (get-member-voting-power (account principal))
  (match (map-get? members account)
    member (get voting-power member)
    u0
  )
)

(define-private (calculate-quorum (total-power uint))
  (/ (* total-power quorum-percentage) u100)
)

;; Public Functions

;; Register as a DAO member
(define-public (register-member)
  (let
    (
      (caller tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (not (is-member caller)) err-already-exists)
    (ok (map-set members caller
      {
        total-contributed: u0,
        voting-power: u0,
        join-block: current-block,
        active: true,
        cases-voted: u0,
        reputation-score: u100
      }
    ))
  )
)

;; Contribute to the DAO treasury
(define-public (contribute (amount uint))
  (let
    (
      (caller tx-sender)
      (current-member (map-get? members caller))
      (new-voting-power (calculate-voting-power amount))
      (contribution-id (default-to u0 (map-get? member-contribution-counter caller)))
      (current-block stacks-block-height)
    )
    (asserts! (>= amount min-contribution) err-invalid-amount)
    (asserts! (not (var-get dao-paused)) err-unauthorized)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Update treasury
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    
    ;; Update or create member record
    (match current-member
      member
      (begin
        (map-set members caller
          {
            total-contributed: (+ (get total-contributed member) amount),
            voting-power: (+ (get voting-power member) new-voting-power),
            join-block: (get join-block member),
            active: true,
            cases-voted: (get cases-voted member),
            reputation-score: (get reputation-score member)
          }
        )
        (var-set total-voting-power (+ (var-get total-voting-power) new-voting-power))
      )
      (begin
        (map-set members caller
          {
            total-contributed: amount,
            voting-power: new-voting-power,
            join-block: current-block,
            active: true,
            cases-voted: u0,
            reputation-score: u100
          }
        )
        (var-set total-voting-power (+ (var-get total-voting-power) new-voting-power))
      )
    )
    
    ;; Record contribution
    (map-set contributions
      { contributor: caller, contribution-id: contribution-id }
      { amount: amount, block-height: current-block, withdrawn: false }
    )
    
    (map-set member-contribution-counter caller (+ contribution-id u1))
    
    (ok true)
  )
)

;; Submit a case proposal
(define-public (submit-case-proposal (title (string-ascii 100)) (description (string-ascii 500)) (amount uint))
  (let
    (
      (caller tx-sender)
      (proposal-id (+ (var-get proposal-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-member caller) err-unauthorized)
    (asserts! (>= amount min-proposal-amount) err-invalid-amount)
    (asserts! (not (var-get dao-paused)) err-unauthorized)
    
    (map-set proposals proposal-id
      {
        proposer: caller,
        case-title: title,
        case-description: description,
        requested-amount: amount,
        created-at: current-block,
        voting-ends-at: (+ current-block voting-period),
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        status: "active",
        funded: false,
        case-id: none
      }
    )
    
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (caller tx-sender)
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (voter-power (get-member-voting-power caller))
      (vote-key { proposal-id: proposal-id, voter: caller })
      (current-block stacks-block-height)
    )
    (asserts! (is-member caller) err-unauthorized)
    (asserts! (> voter-power u0) err-insufficient-voting-power)
    (asserts! (is-eq (get status proposal) "active") err-proposal-closed)
    (asserts! (<= current-block (get voting-ends-at proposal)) err-voting-ended)
    (asserts! (is-none (map-get? votes vote-key)) err-already-voted)
    
    ;; Record vote
    (map-set votes vote-key
      { vote: vote-for, weight: voter-power, voted-at: current-block }
    )
    
    ;; Update proposal vote counts
    (map-set proposals proposal-id
      (merge proposal
        {
          votes-for: (if vote-for (+ (get votes-for proposal) voter-power) (get votes-for proposal)),
          votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-power)),
          total-votes: (+ (get total-votes proposal) voter-power)
        }
      )
    )
    
    ;; Update member stats
    (match (map-get? members caller)
      member
      (map-set members caller
        (merge member { cases-voted: (+ (get cases-voted member) u1) })
      )
      false
    )
    
    (ok true)
  )
)

;; Finalize a proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (required-quorum (calculate-quorum (var-get total-voting-power)))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status proposal) "active") err-proposal-closed)
    (asserts! (> current-block (get voting-ends-at proposal)) err-voting-active)
    
    ;; Check if quorum met and votes passed
    (if (and 
          (>= (get total-votes proposal) required-quorum)
          (> (get votes-for proposal) (get votes-against proposal))
        )
      ;; Proposal approved
      (begin
        (map-set proposals proposal-id
          (merge proposal { status: "approved" })
        )
        (ok true)
      )
      ;; Proposal rejected
      (begin
        (map-set proposals proposal-id
          (merge proposal { status: "rejected" })
        )
        (ok false)
      )
    )
  )
)

;; Create a case from approved proposal
(define-public (create-case-from-proposal (proposal-id uint) (client-info (string-ascii 200)) (total-milestones uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (case-id (+ (var-get case-counter) u1))
      (caller tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (is-eq caller (get proposer proposal)) err-unauthorized)
    (asserts! (is-eq (get status proposal) "approved") err-invalid-status)
    (asserts! (not (get funded proposal)) err-already-exists)
    (asserts! (>= (var-get treasury-balance) (get requested-amount proposal)) err-insufficient-funds)
    
    ;; Create case
    (map-set cases case-id
      {
        proposal-id: proposal-id,
        lawyer: caller,
        client-info: client-info,
        allocated-amount: (get requested-amount proposal),
        disbursed-amount: u0,
        status: "active",
        start-block: current-block,
        completion-block: none,
        milestones-completed: u0,
        total-milestones: total-milestones,
        outcome: ""
      }
    )
    
    ;; Update proposal
    (map-set proposals proposal-id
      (merge proposal { funded: true, case-id: (some case-id) })
    )
    
    (var-set case-counter case-id)
    (ok case-id)
  )
)

;; Disburse funds for completed milestone
(define-public (disburse-funds (case-id uint) (milestone-id uint) (amount uint))
  (let
    (
      (case-data (unwrap! (map-get? cases case-id) err-not-found))
      (milestone (unwrap! (map-get? case-milestones { case-id: case-id, milestone-id: milestone-id }) err-not-found))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller contract-owner) (is-eq caller (get lawyer case-data))) err-unauthorized)
    (asserts! (is-eq (get status case-data) "active") err-case-not-active)
    (asserts! (get completed milestone) err-invalid-status)
    (asserts! (>= (var-get treasury-balance) amount) err-insufficient-funds)
    (asserts! (<= (+ (get disbursed-amount case-data) amount) (get allocated-amount case-data)) err-invalid-amount)
    
    ;; Transfer funds to lawyer
    (try! (as-contract (stx-transfer? amount tx-sender (get lawyer case-data))))
    
    ;; Update treasury and case
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (map-set cases case-id
      (merge case-data 
        { 
          disbursed-amount: (+ (get disbursed-amount case-data) amount),
          milestones-completed: (+ (get milestones-completed case-data) u1)
        }
      )
    )
    
    (ok true)
  )
)

;; Add a milestone to a case
(define-public (add-case-milestone (case-id uint) (milestone-id uint) (description (string-ascii 200)) (amount uint))
  (let
    (
      (case-data (unwrap! (map-get? cases case-id) err-not-found))
      (caller tx-sender)
    )
    (asserts! (is-eq caller (get lawyer case-data)) err-unauthorized)
    (asserts! (is-eq (get status case-data) "active") err-case-not-active)
    
    (ok (map-set case-milestones
      { case-id: case-id, milestone-id: milestone-id }
      {
        description: description,
        amount: amount,
        completed: false,
        completion-block: none,
        verified-by: none
      }
    ))
  )
)

;; Complete a milestone
(define-public (complete-milestone (case-id uint) (milestone-id uint))
  (let
    (
      (case-data (unwrap! (map-get? cases case-id) err-not-found))
      (milestone (unwrap! (map-get? case-milestones { case-id: case-id, milestone-id: milestone-id }) err-not-found))
      (caller tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (is-eq caller (get lawyer case-data)) err-unauthorized)
    (asserts! (not (get completed milestone)) err-already-exists)
    
    (ok (map-set case-milestones
      { case-id: case-id, milestone-id: milestone-id }
      (merge milestone
        {
          completed: true,
          completion-block: (some current-block)
        }
      )
    ))
  )
)

;; Update case status
(define-public (update-case-status (case-id uint) (new-status (string-ascii 20)) (outcome (string-ascii 300)))
  (let
    (
      (case-data (unwrap! (map-get? cases case-id) err-not-found))
      (caller tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (is-eq caller (get lawyer case-data)) err-unauthorized)
    
    (ok (map-set cases case-id
      (merge case-data
        {
          status: new-status,
          outcome: outcome,
          completion-block: (if (or (is-eq new-status "completed") (is-eq new-status "closed"))
                              (some current-block)
                              (get completion-block case-data))
        }
      )
    ))
  )
)

;; Emergency pause (owner only)
(define-public (pause-dao)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set dao-paused true)
    (ok true)
  )
)

;; Resume DAO (owner only)
(define-public (resume-dao)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set dao-paused false)
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-treasury-balance)
  (ok (var-get treasury-balance))
)

(define-read-only (get-proposal-details (proposal-id uint))
  (ok (map-get? proposals proposal-id))
)

(define-read-only (get-case-details (case-id uint))
  (ok (map-get? cases case-id))
)

(define-read-only (get-member-info (account principal))
  (ok (map-get? members account))
)

(define-read-only (get-voting-power (account principal))
  (ok (get-member-voting-power account))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-milestone (case-id uint) (milestone-id uint))
  (ok (map-get? case-milestones { case-id: case-id, milestone-id: milestone-id }))
)

(define-read-only (get-total-voting-power)
  (ok (var-get total-voting-power))
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-counter))
)

(define-read-only (get-case-count)
  (ok (var-get case-counter))
)

(define-read-only (is-dao-paused)
  (ok (var-get dao-paused))
)

(define-read-only (get-contribution (contributor principal) (contribution-id uint))
  (ok (map-get? contributions { contributor: contributor, contribution-id: contribution-id }))
)

(define-read-only (check-quorum-status (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (required-quorum (calculate-quorum (var-get total-voting-power)))
    )
    (ok {
      total-votes: (get total-votes proposal),
      required-quorum: required-quorum,
      quorum-met: (>= (get total-votes proposal) required-quorum),
      votes-for: (get votes-for proposal),
      votes-against: (get votes-against proposal)
    })
  )
)

;; title: legal-aid-dao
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

