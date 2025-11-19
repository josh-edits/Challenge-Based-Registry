;; Decentralized Token-Curated Registry with Commit-Reveal Voting
;; A community-governed registry where token holders vote on entries through economic challenges
;; Uses commit-reveal voting to prevent vote manipulation and ensure fair governance

(define-constant contract-owner tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-ENTRY-EXISTS (err u101))
(define-constant ERR-ENTRY-NOT-FOUND (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-VOTING-ENDED (err u105))
(define-constant ERR-VOTING-ACTIVE (err u106))
(define-constant ERR-DUPLICATE-VOTE (err u107))
(define-constant ERR-INVALID-VOTE-CHOICE (err u108))
(define-constant ERR-REVEAL-NOT-STARTED (err u109))
(define-constant ERR-COMMIT-WINDOW-CLOSED (err u110))
(define-constant ERR-REVEAL-MISMATCH (err u111))
(define-constant ERR-VOTE-ALREADY-REVEALED (err u112))
(define-constant ERR-NO-ACTIVE-CHALLENGE (err u113))
(define-constant ERR-INVALID-ENTRY-STATE (err u114))
(define-constant ERR-INVALID-PARAMETER (err u115))

(define-constant minimum-stake u1000000)
(define-constant dispute-duration u144)
(define-constant vote-commit-window u72)
(define-constant vote-reveal-window u72)
(define-constant maximum-uint u340282366920938463463374607431768211455)

(define-constant entry-status-pending u0)
(define-constant entry-status-accepted u1)
(define-constant entry-status-disputed u2)
(define-constant entry-status-removed u3)

(define-constant vote-choice-approve u1)
(define-constant vote-choice-reject u2)

(define-map registry-entries
  { entry-identifier: uint }
  {
    submitter: principal,
    content-hash: (buff 32),
    stake-amount: uint,
    submission-height: uint,
    current-status: uint,
    is-approved: bool
  }
)

(define-map active-disputes
  { dispute-identifier: uint }
  {
    entry-identifier: uint,
    initiator: principal,
    total-reward-pool: uint,
    commit-deadline-height: uint,
    reveal-deadline-height: uint,
    approval-votes: uint,
    rejection-votes: uint,
    is-finalized: bool
  }
)

(define-map vote-commitments
  { dispute-identifier: uint, participant: principal }
  {
    commitment-hash: (buff 32),
    token-amount: uint,
    has-revealed: bool
  }
)

(define-map vote-revelations
  { dispute-identifier: uint, participant: principal }
  {
    vote-selection: uint,
    vote-salt: uint,
    token-amount: uint
  }
)

(define-map participant-balances
  { account: principal }
  { token-balance: uint }
)

(define-data-var entry-counter uint u0)
(define-data-var dispute-counter uint u0)
(define-data-var token-supply uint u1000000000000)

(define-private (validate-entry-id (entry-id uint))
  (and (> entry-id u0) (<= entry-id (var-get entry-counter)))
)

(define-private (validate-dispute-id (dispute-id uint))
  (and (> dispute-id u0) (<= dispute-id (var-get dispute-counter)))
)

(define-private (validate-token-amount (amount uint))
  (and (> amount u0) (< amount maximum-uint))
)

(define-private (validate-content-hash (hash (buff 32)))
  (> (len hash) u0)
)

(define-private (validate-commitment-hash (hash (buff 32)))
  (> (len hash) u0)
)

(define-private (increment-entry-counter)
  (begin
    (var-set entry-counter (+ (var-get entry-counter) u1))
    (var-get entry-counter)
  )
)

(define-private (increment-dispute-counter)
  (begin
    (var-set dispute-counter (+ (var-get dispute-counter) u1))
    (var-get dispute-counter)
  )
)

(define-private (check-balance-sufficient (account principal) (required-amount uint))
  (let ((current-balance (default-to u0 (get token-balance (map-get? participant-balances { account: account })))))
    (>= current-balance required-amount)
  )
)

(define-private (execute-token-transfer (sender principal) (recipient principal) (transfer-amount uint))
  (let (
    (sender-balance (default-to u0 (get token-balance (map-get? participant-balances { account: sender }))))
    (recipient-balance (default-to u0 (get token-balance (map-get? participant-balances { account: recipient }))))
  )
    (if (>= sender-balance transfer-amount)
      (begin
        (map-set participant-balances { account: sender } { token-balance: (- sender-balance transfer-amount) })
        (map-set participant-balances { account: recipient } { token-balance: (+ recipient-balance transfer-amount) })
        (ok true)
      )
      ERR-INSUFFICIENT-FUNDS
    )
  )
)

(define-private (compute-voter-reward (total-winning-stake uint) (voter-stake uint) (prize-pool uint))
  (if (> total-winning-stake u0)
    (/ (* voter-stake prize-pool) total-winning-stake)
    u0
  )
)

(define-private (generate-vote-hash (selection uint) (random-salt uint) (voter-address principal))
  (keccak256 (concat (concat (unwrap-panic (to-consensus-buff? selection)) 
                            (unwrap-panic (to-consensus-buff? random-salt)))
                    (unwrap-panic (to-consensus-buff? voter-address))))
)

(define-public (setup-account-balance (initial-amount uint))
  (begin
    (asserts! (validate-token-amount initial-amount) ERR-INVALID-PARAMETER)
    (asserts! (<= initial-amount u10000000000) ERR-INVALID-AMOUNT)
    (map-set participant-balances { account: tx-sender } { token-balance: initial-amount })
    (ok true)
  )
)

(define-read-only (fetch-account-balance (account principal))
  (default-to u0 (get token-balance (map-get? participant-balances { account: account })))
)

(define-public (submit-registry-entry (content-hash (buff 32)) (stake-amount uint))
  (let ((new-entry-id (increment-entry-counter)))
    (asserts! (validate-content-hash content-hash) ERR-INVALID-PARAMETER)
    (asserts! (validate-token-amount stake-amount) ERR-INVALID-PARAMETER)
    (asserts! (>= stake-amount minimum-stake) ERR-INVALID-AMOUNT)
    (asserts! (check-balance-sufficient tx-sender stake-amount) ERR-INSUFFICIENT-FUNDS)
    
    (try! (execute-token-transfer tx-sender (as-contract tx-sender) stake-amount))
    
    (map-set registry-entries 
      { entry-identifier: new-entry-id }
      {
        submitter: tx-sender,
        content-hash: content-hash,
        stake-amount: stake-amount,
        submission-height: stacks-block-height,
        current-status: entry-status-pending,
        is-approved: false
      }
    )
    (ok new-entry-id)
  )
)

(define-public (initiate-dispute (entry-id uint) (stake-amount uint))
  (let (
    (entry-data (unwrap! (map-get? registry-entries { entry-identifier: entry-id }) ERR-ENTRY-NOT-FOUND))
    (new-dispute-id (increment-dispute-counter))
  )
    (asserts! (validate-entry-id entry-id) ERR-INVALID-PARAMETER)
    (asserts! (validate-token-amount stake-amount) ERR-INVALID-PARAMETER)
    (asserts! (>= stake-amount minimum-stake) ERR-INVALID-AMOUNT)
    (asserts! (check-balance-sufficient tx-sender stake-amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (or (is-eq (get current-status entry-data) entry-status-pending)
                  (is-eq (get current-status entry-data) entry-status-accepted)) ERR-INVALID-ENTRY-STATE)
    
    (try! (execute-token-transfer tx-sender (as-contract tx-sender) stake-amount))
    
    (map-set registry-entries 
      { entry-identifier: entry-id }
      (merge entry-data { current-status: entry-status-disputed })
    )
    
    (map-set active-disputes
      { dispute-identifier: new-dispute-id }
      {
        entry-identifier: entry-id,
        initiator: tx-sender,
        total-reward-pool: (+ stake-amount (get stake-amount entry-data)),
        commit-deadline-height: (+ stacks-block-height vote-commit-window),
        reveal-deadline-height: (+ stacks-block-height vote-commit-window vote-reveal-window),
        approval-votes: u0,
        rejection-votes: u0,
        is-finalized: false
      }
    )
    (ok new-dispute-id)
  )
)

(define-public (submit-vote-commitment (dispute-id uint) (commitment-hash (buff 32)) (token-amount uint))
  (let ((dispute-info (unwrap! (map-get? active-disputes { dispute-identifier: dispute-id }) ERR-ENTRY-NOT-FOUND)))
    (asserts! (validate-dispute-id dispute-id) ERR-INVALID-PARAMETER)
    (asserts! (validate-commitment-hash commitment-hash) ERR-INVALID-PARAMETER)
    (asserts! (validate-token-amount token-amount) ERR-INVALID-PARAMETER)
    (asserts! (< stacks-block-height (get commit-deadline-height dispute-info)) ERR-COMMIT-WINDOW-CLOSED)
    (asserts! (check-balance-sufficient tx-sender token-amount) ERR-INSUFFICIENT-FUNDS)
    (asserts! (is-none (map-get? vote-commitments { dispute-identifier: dispute-id, participant: tx-sender })) ERR-DUPLICATE-VOTE)
    
    (try! (execute-token-transfer tx-sender (as-contract tx-sender) token-amount))
    
    (map-set vote-commitments
      { dispute-identifier: dispute-id, participant: tx-sender }
      {
        commitment-hash: commitment-hash,
        token-amount: token-amount,
        has-revealed: false
      }
    )
    (ok true)
  )
)

(define-public (reveal-committed-vote (dispute-id uint) (vote-selection uint) (random-salt uint))
  (let (
    (dispute-info (unwrap! (map-get? active-disputes { dispute-identifier: dispute-id }) ERR-ENTRY-NOT-FOUND))
    (commitment-data (unwrap! (map-get? vote-commitments { dispute-identifier: dispute-id, participant: tx-sender }) ERR-ENTRY-NOT-FOUND))
  )
    (asserts! (validate-dispute-id dispute-id) ERR-INVALID-PARAMETER)
    (asserts! (or (is-eq vote-selection vote-choice-approve) (is-eq vote-selection vote-choice-reject)) ERR-INVALID-VOTE-CHOICE)
    (asserts! (> random-salt u0) ERR-INVALID-PARAMETER)
    
    (let ((computed-hash (generate-vote-hash vote-selection random-salt tx-sender)))
      (asserts! (>= stacks-block-height (get commit-deadline-height dispute-info)) ERR-REVEAL-NOT-STARTED)
      (asserts! (< stacks-block-height (get reveal-deadline-height dispute-info)) ERR-VOTING-ENDED)
      (asserts! (not (get has-revealed commitment-data)) ERR-VOTE-ALREADY-REVEALED)
      (asserts! (is-eq computed-hash (get commitment-hash commitment-data)) ERR-REVEAL-MISMATCH)
      
      (map-set vote-commitments
        { dispute-identifier: dispute-id, participant: tx-sender }
        (merge commitment-data { has-revealed: true })
      )
      
      (map-set vote-revelations
        { dispute-identifier: dispute-id, participant: tx-sender }
        {
          vote-selection: vote-selection,
          vote-salt: random-salt,
          token-amount: (get token-amount commitment-data)
        }
      )
      
      (if (is-eq vote-selection vote-choice-approve)
        (map-set active-disputes
          { dispute-identifier: dispute-id }
          (merge dispute-info { approval-votes: (+ (get approval-votes dispute-info) (get token-amount commitment-data)) })
        )
        (map-set active-disputes
          { dispute-identifier: dispute-id }
          (merge dispute-info { rejection-votes: (+ (get rejection-votes dispute-info) (get token-amount commitment-data)) })
        )
      )
      (ok true)
    )
  )
)

(define-public (finalize-dispute (dispute-id uint))
  (let (
    (dispute-info (unwrap! (map-get? active-disputes { dispute-identifier: dispute-id }) ERR-ENTRY-NOT-FOUND))
    (entry-data (unwrap! (map-get? registry-entries { entry-identifier: (get entry-identifier dispute-info) }) ERR-ENTRY-NOT-FOUND))
    (dispute-successful (> (get rejection-votes dispute-info) (get approval-votes dispute-info)))
  )
    (asserts! (validate-dispute-id dispute-id) ERR-INVALID-PARAMETER)
    (asserts! (>= stacks-block-height (get reveal-deadline-height dispute-info)) ERR-VOTING-ACTIVE)
    (asserts! (not (get is-finalized dispute-info)) ERR-ENTRY-EXISTS)
    
    (map-set active-disputes
      { dispute-identifier: dispute-id }
      (merge dispute-info { is-finalized: true })
    )
    
    (if dispute-successful
      (begin
        (map-set registry-entries
          { entry-identifier: (get entry-identifier dispute-info) }
          (merge entry-data { current-status: entry-status-removed, is-approved: false })
        )
        (try! (execute-token-transfer (as-contract tx-sender) (get initiator dispute-info) (get total-reward-pool dispute-info)))
      )
      (begin
        (map-set registry-entries
          { entry-identifier: (get entry-identifier dispute-info) }
          (merge entry-data { current-status: entry-status-accepted, is-approved: true })
        )
        (try! (execute-token-transfer (as-contract tx-sender) (get submitter entry-data) (get stake-amount entry-data)))
      )
    )
    (ok dispute-successful)
  )
)

(define-public (collect-voting-reward (dispute-id uint))
  (let (
    (dispute-info (unwrap! (map-get? active-disputes { dispute-identifier: dispute-id }) ERR-ENTRY-NOT-FOUND))
    (revelation-data (unwrap! (map-get? vote-revelations { dispute-identifier: dispute-id, participant: tx-sender }) ERR-ENTRY-NOT-FOUND))
    (dispute-successful (> (get rejection-votes dispute-info) (get approval-votes dispute-info)))
    (voter-won (if dispute-successful 
                 (is-eq (get vote-selection revelation-data) vote-choice-reject)
                 (is-eq (get vote-selection revelation-data) vote-choice-approve)))
    (total-winning-stake (if dispute-successful (get rejection-votes dispute-info) (get approval-votes dispute-info)))
    (calculated-reward (if voter-won 
               (compute-voter-reward total-winning-stake (get token-amount revelation-data) (get total-reward-pool dispute-info))
               u0))
  )
    (asserts! (validate-dispute-id dispute-id) ERR-INVALID-PARAMETER)
    (asserts! (get is-finalized dispute-info) ERR-ENTRY-NOT-FOUND)
    (asserts! voter-won ERR-UNAUTHORIZED)
    (asserts! (> calculated-reward u0) ERR-INVALID-AMOUNT)
    
    (try! (execute-token-transfer (as-contract tx-sender) tx-sender (+ (get token-amount revelation-data) calculated-reward)))
    
    (map-delete vote-revelations { dispute-identifier: dispute-id, participant: tx-sender })
    (ok calculated-reward)
  )
)

(define-public (reclaim-uncommitted-tokens (dispute-id uint))
  (let (
    (dispute-info (unwrap! (map-get? active-disputes { dispute-identifier: dispute-id }) ERR-ENTRY-NOT-FOUND))
    (commitment-data (unwrap! (map-get? vote-commitments { dispute-identifier: dispute-id, participant: tx-sender }) ERR-ENTRY-NOT-FOUND))
  )
    (asserts! (validate-dispute-id dispute-id) ERR-INVALID-PARAMETER)
    (asserts! (get is-finalized dispute-info) ERR-ENTRY-NOT-FOUND)
    (asserts! (not (get has-revealed commitment-data)) ERR-VOTE-ALREADY-REVEALED)
    
    (try! (execute-token-transfer (as-contract tx-sender) tx-sender (get token-amount commitment-data)))
    
    (map-delete vote-commitments { dispute-identifier: dispute-id, participant: tx-sender })
    (ok (get token-amount commitment-data))
  )
)

(define-read-only (fetch-entry-details (entry-id uint))
  (map-get? registry-entries { entry-identifier: entry-id })
)

(define-read-only (fetch-dispute-details (dispute-id uint))
  (map-get? active-disputes { dispute-identifier: dispute-id })
)

(define-read-only (check-entry-approved (entry-id uint))
  (match (map-get? registry-entries { entry-identifier: entry-id })
    entry-data (get is-approved entry-data)
    false
  )
)

(define-read-only (fetch-vote-commitment (dispute-id uint) (participant principal))
  (map-get? vote-commitments { dispute-identifier: dispute-id, participant: participant })
)

(define-read-only (fetch-vote-revelation (dispute-id uint) (participant principal))
  (map-get? vote-revelations { dispute-identifier: dispute-id, participant: participant })
)

(define-read-only (get-total-entries)
  (var-get entry-counter)
)

(define-read-only (get-total-disputes)
  (var-get dispute-counter)
)

(define-read-only (fetch-registry-parameters)
  {
    minimum-stake: minimum-stake,
    dispute-duration: dispute-duration,
    vote-commit-window: vote-commit-window,
    vote-reveal-window: vote-reveal-window,
    total-entries: (var-get entry-counter),
    total-disputes: (var-get dispute-counter)
  }
)