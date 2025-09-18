;; Community Governance System Smart Contract
;; Facilitates democratic decision-making, maintenance fund management,
;; conflict resolution, amenity scheduling, and transparent governance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u201))
(define-constant ERR_ALREADY_VOTED (err u202))
(define-constant ERR_VOTING_CLOSED (err u203))
(define-constant ERR_INVALID_VOTE (err u204))
(define-constant ERR_INSUFFICIENT_FUNDS (err u205))
(define-constant ERR_MEMBER_NOT_FOUND (err u206))
(define-constant ERR_RESERVATION_EXISTS (err u207))
(define-constant ERR_AMENITY_NOT_FOUND (err u208))
(define-constant ERR_DISPUTE_NOT_FOUND (err u209))

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var maintenance-fund uint u0)
(define-data-var next-dispute-id uint u1)
(define-data-var next-amenity-id uint u1)
(define-data-var voting-period uint u1008) ;; 1 week in blocks

;; Data Maps
(define-map governance-proposals
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposer: principal,
    proposal-type: (string-ascii 50),
    funding-amount: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint,
    created-at: uint,
    voting-ends: uint,
    status: (string-ascii 20),
    executed: bool
  }
)

(define-map member-votes
  { proposal-id: uint, member: principal }
  {
    vote: bool,
    timestamp: uint,
    voting-power: uint
  }
)

(define-map maintenance-contributions
  { member: principal, contribution-id: uint }
  {
    amount: uint,
    purpose: (string-ascii 100),
    timestamp: uint,
    approved-for-use: bool
  }
)

(define-map fund-allocations
  uint
  {
    purpose: (string-ascii 100),
    amount: uint,
    allocated-by: principal,
    allocated-at: uint,
    disbursed: bool,
    recipient: (optional principal)
  }
)

(define-map community-amenities
  uint
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    capacity: uint,
    hourly-rate: uint,
    available: bool,
    created-at: uint
  }
)

(define-map amenity-reservations
  { amenity-id: uint, date: uint, time-slot: uint }
  {
    reserver: principal,
    duration-hours: uint,
    total-cost: uint,
    confirmed: bool,
    created-at: uint
  }
)

(define-map conflict-disputes
  uint
  {
    disputant-a: principal,
    disputant-b: principal,
    description: (string-ascii 500),
    mediator: (optional principal),
    status: (string-ascii 20),
    resolution: (optional (string-ascii 500)),
    created-at: uint,
    resolved-at: (optional uint)
  }
)

(define-map member-governance-power
  principal
  {
    voting-power: uint,
    proposals-created: uint,
    votes-cast: uint,
    last-participation: uint
  }
)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (map-get? governance-proposals proposal-id)
)

(define-read-only (get-maintenance-fund-balance)
  (var-get maintenance-fund)
)

(define-read-only (get-member-vote (proposal-id uint) (member principal))
  (map-get? member-votes { proposal-id: proposal-id, member: member })
)

(define-read-only (get-amenity-info (amenity-id uint))
  (map-get? community-amenities amenity-id)
)

(define-read-only (get-reservation (amenity-id uint) (date uint) (time-slot uint))
  (map-get? amenity-reservations { amenity-id: amenity-id, date: date, time-slot: time-slot })
)

(define-read-only (get-dispute-info (dispute-id uint))
  (map-get? conflict-disputes dispute-id)
)

(define-read-only (get-member-governance-stats (member principal))
  (map-get? member-governance-power member)
)

(define-read-only (calculate-voting-power (member principal))
  (let ((stats (default-to 
                  { voting-power: u1, proposals-created: u0, votes-cast: u0, last-participation: u0 }
                  (map-get? member-governance-power member))))
    (let ((base-power u1)
          (participation-bonus (/ (get votes-cast stats) u10))
          (proposal-bonus (get proposals-created stats)))
      (+ base-power (+ participation-bonus proposal-bonus)))
  )
)

(define-read-only (get-proposal-result (proposal-id uint))
  (let ((proposal (unwrap! (map-get? governance-proposals proposal-id) (err u404))))
    (let ((votes-for (get votes-for proposal))
          (votes-against (get votes-against proposal))
          (total-voters (get total-voters proposal)))
      (ok {
        passed: (> votes-for votes-against),
        votes-for: votes-for,
        votes-against: votes-against,
        participation-rate: (if (> total-voters u0) 
                              (/ (* (+ votes-for votes-against) u100) total-voters)
                              u0)
      })
    )
  )
)

;; Public functions
(define-public (create-proposal (title (string-ascii 100)) 
                               (description (string-ascii 500))
                               (proposal-type (string-ascii 50))
                               (funding-amount uint))
  (let ((proposal-id (var-get next-proposal-id))
        (current-time block-height)
        (voting-ends (+ current-time (var-get voting-period))))
    
    ;; Create proposal
    (map-set governance-proposals proposal-id
      {
        title: title,
        description: description,
        proposer: tx-sender,
        proposal-type: proposal-type,
        funding-amount: funding-amount,
        votes-for: u0,
        votes-against: u0,
        total-voters: u0,
        created-at: current-time,
        voting-ends: voting-ends,
        status: "active",
        executed: false
      }
    )
    
    ;; Update member governance stats
    (let ((current-stats (default-to 
                           { voting-power: u1, proposals-created: u0, votes-cast: u0, last-participation: current-time }
                           (map-get? member-governance-power tx-sender))))
      (map-set member-governance-power tx-sender
        (merge current-stats { 
          proposals-created: (+ (get proposals-created current-stats) u1),
          last-participation: current-time
        })
      )
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let ((proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (current-time block-height)
        (existing-vote (map-get? member-votes { proposal-id: proposal-id, member: tx-sender }))
        (voting-power (calculate-voting-power tx-sender)))
    
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    (asserts! (< current-time (get voting-ends proposal)) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status proposal) "active") ERR_VOTING_CLOSED)
    
    ;; Record vote
    (map-set member-votes 
      { proposal-id: proposal-id, member: tx-sender }
      {
        vote: vote-for,
        timestamp: current-time,
        voting-power: voting-power
      }
    )
    
    ;; Update proposal vote counts
    (map-set governance-proposals proposal-id
      (merge proposal {
        votes-for: (if vote-for 
                     (+ (get votes-for proposal) voting-power)
                     (get votes-for proposal)),
        votes-against: (if vote-for 
                        (get votes-against proposal)
                        (+ (get votes-against proposal) voting-power)),
        total-voters: (+ (get total-voters proposal) u1)
      })
    )
    
    ;; Update member governance stats
    (let ((current-stats (default-to 
                           { voting-power: voting-power, proposals-created: u0, votes-cast: u0, last-participation: current-time }
                           (map-get? member-governance-power tx-sender))))
      (map-set member-governance-power tx-sender
        (merge current-stats { 
          votes-cast: (+ (get votes-cast current-stats) u1),
          last-participation: current-time
        })
      )
    )
    
    (ok true)
  )
)

(define-public (contribute-to-maintenance-fund (amount uint) (purpose (string-ascii 100)))
  (let ((current-time block-height))
    
    (asserts! (> amount u0) ERR_INSUFFICIENT_FUNDS)
    
    ;; Record contribution
    (map-set maintenance-contributions
      { member: tx-sender, contribution-id: current-time }
      {
        amount: amount,
        purpose: purpose,
        timestamp: current-time,
        approved-for-use: true
      }
    )
    
    ;; Update maintenance fund
    (var-set maintenance-fund (+ (var-get maintenance-fund) amount))
    
    (ok true)
  )
)

(define-public (allocate-maintenance-funds (purpose (string-ascii 100)) 
                                          (amount uint) 
                                          (recipient (optional principal)))
  (let ((allocation-id (+ (var-get next-proposal-id) u1000))
        (current-time block-height)
        (current-fund (var-get maintenance-fund)))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (>= current-fund amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Record allocation
    (map-set fund-allocations allocation-id
      {
        purpose: purpose,
        amount: amount,
        allocated-by: tx-sender,
        allocated-at: current-time,
        disbursed: false,
        recipient: recipient
      }
    )
    
    ;; Update maintenance fund
    (var-set maintenance-fund (- current-fund amount))
    
    (ok allocation-id)
  )
)

(define-public (add-community-amenity (name (string-ascii 50))
                                     (description (string-ascii 200))
                                     (capacity uint)
                                     (hourly-rate uint))
  (let ((amenity-id (var-get next-amenity-id))
        (current-time block-height))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set community-amenities amenity-id
      {
        name: name,
        description: description,
        capacity: capacity,
        hourly-rate: hourly-rate,
        available: true,
        created-at: current-time
      }
    )
    
    (var-set next-amenity-id (+ amenity-id u1))
    (ok amenity-id)
  )
)

(define-public (reserve-amenity (amenity-id uint) (date uint) (time-slot uint) (duration-hours uint))
  (let ((amenity (unwrap! (map-get? community-amenities amenity-id) ERR_AMENITY_NOT_FOUND))
        (existing-reservation (map-get? amenity-reservations 
                                      { amenity-id: amenity-id, date: date, time-slot: time-slot }))
        (current-time block-height)
        (total-cost (* (get hourly-rate amenity) duration-hours)))
    
    (asserts! (is-none existing-reservation) ERR_RESERVATION_EXISTS)
    (asserts! (get available amenity) ERR_AMENITY_NOT_FOUND)
    (asserts! (> duration-hours u0) ERR_INVALID_VOTE)
    
    (map-set amenity-reservations
      { amenity-id: amenity-id, date: date, time-slot: time-slot }
      {
        reserver: tx-sender,
        duration-hours: duration-hours,
        total-cost: total-cost,
        confirmed: true,
        created-at: current-time
      }
    )
    
    (ok total-cost)
  )
)

(define-public (create-dispute (disputant-b principal) (description (string-ascii 500)))
  (let ((dispute-id (var-get next-dispute-id))
        (current-time block-height))
    
    (asserts! (not (is-eq tx-sender disputant-b)) ERR_INVALID_VOTE)
    
    (map-set conflict-disputes dispute-id
      {
        disputant-a: tx-sender,
        disputant-b: disputant-b,
        description: description,
        mediator: none,
        status: "open",
        resolution: none,
        created-at: current-time,
        resolved-at: none
      }
    )
    
    (var-set next-dispute-id (+ dispute-id u1))
    (ok dispute-id)
  )
)

(define-public (assign-mediator (dispute-id uint) (mediator principal))
  (let ((dispute (unwrap! (map-get? conflict-disputes dispute-id) ERR_DISPUTE_NOT_FOUND)))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status dispute) "open") ERR_DISPUTE_NOT_FOUND)
    
    (map-set conflict-disputes dispute-id
      (merge dispute { 
        mediator: (some mediator),
        status: "mediation"
      })
    )
    
    (ok true)
  )
)

(define-public (resolve-dispute (dispute-id uint) (resolution (string-ascii 500)))
  (let ((dispute (unwrap! (map-get? conflict-disputes dispute-id) ERR_DISPUTE_NOT_FOUND))
        (current-time block-height))
    
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER)
                  (is-eq (some tx-sender) (get mediator dispute))) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status dispute) "mediation") ERR_DISPUTE_NOT_FOUND)
    
    (map-set conflict-disputes dispute-id
      (merge dispute { 
        resolution: (some resolution),
        status: "resolved",
        resolved-at: (some current-time)
      })
    )
    
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let ((proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (current-time block-height))
    
    (asserts! (>= current-time (get voting-ends proposal)) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status proposal) "active") ERR_PROPOSAL_NOT_FOUND)
    (asserts! (not (get executed proposal)) ERR_PROPOSAL_NOT_FOUND)
    
    (let ((votes-for (get votes-for proposal))
          (votes-against (get votes-against proposal))
          (passed (> votes-for votes-against)))
      
      (map-set governance-proposals proposal-id
        (merge proposal { 
          status: (if passed "passed" "rejected"),
          executed: true
        })
      )
      
      (ok passed)
    )
  )
)
