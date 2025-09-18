;; Housing Cooperative Manager Smart Contract
;; Manages cooperative housing ownership with shared equity structures,
;; handles member contribution tracking, equity calculations, and housing unit allocation

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_MEMBER_EXISTS (err u101))
(define-constant ERR_MEMBER_NOT_FOUND (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_UNIT_NOT_AVAILABLE (err u104))
(define-constant ERR_UNIT_NOT_FOUND (err u105))
(define-constant ERR_INVALID_AMOUNT (err u106))
(define-constant ERR_MEMBER_NOT_ELIGIBLE (err u107))

;; Data Variables
(define-data-var cooperative-fund uint u0)
(define-data-var next-member-id uint u1)
(define-data-var next-unit-id uint u1)
(define-data-var total-equity-shares uint u0)

;; Data Maps
(define-map cooperative-members
  principal
  {
    member-id: uint,
    total-contributions: uint,
    equity-shares: uint,
    join-date: uint,
    active-status: bool,
    housing-unit-id: (optional uint),
    need-assessment-score: uint
  }
)

(define-map housing-units
  uint
  {
    unit-address: (string-ascii 100),
    market-value: uint,
    monthly-maintenance: uint,
    occupant: (optional principal),
    available: bool,
    unit-type: (string-ascii 20),
    bedrooms: uint,
    created-at: uint
  }
)

(define-map member-contributions
  { member: principal, contribution-id: uint }
  {
    amount: uint,
    contribution-type: (string-ascii 50),
    timestamp: uint,
    approved: bool
  }
)

(define-map equity-calculations
  principal
  {
    base-equity: uint,
    contribution-bonus: uint,
    time-bonus: uint,
    total-equity-percentage: uint,
    last-calculation: uint
  }
)

(define-map resource-sharing-agreements
  { member: principal, resource-type: (string-ascii 50) }
  {
    resource-description: (string-ascii 200),
    sharing-terms: (string-ascii 100),
    active: bool,
    created-at: uint
  }
)

;; Read-only functions
(define-read-only (get-member-info (member principal))
  (map-get? cooperative-members member)
)

(define-read-only (get-housing-unit (unit-id uint))
  (map-get? housing-units unit-id)
)

(define-read-only (get-cooperative-fund)
  (var-get cooperative-fund)
)

(define-read-only (get-total-members)
  (- (var-get next-member-id) u1)
)

(define-read-only (get-member-equity (member principal))
  (map-get? equity-calculations member)
)

(define-read-only (get-available-units)
  (let ((current-unit-id (var-get next-unit-id)))
    (fold check-unit-availability (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) (list))
  )
)

(define-read-only (check-unit-availability (unit-id uint) (acc (list 10 uint)))
  (let ((unit-info (map-get? housing-units unit-id)))
    (match unit-info
      unit-data (if (get available unit-data)
                   (unwrap-panic (as-max-len? (append acc unit-id) u10))
                   acc)
      acc)
  )
)

(define-read-only (calculate-equity-shares (member principal))
  (let ((member-info (unwrap! (map-get? cooperative-members member) u0))
        (contributions (get total-contributions member-info))
        (join-date (get join-date member-info))
        (current-time block-height))
    (let ((time-factor (/ (- current-time join-date) u365))
          (contribution-factor (/ contributions u1000))
          (base-shares (+ contribution-factor time-factor)))
      base-shares)
  )
)

;; Public functions
(define-public (register-member (member principal) (initial-contribution uint) (need-score uint))
  (let ((existing-member (map-get? cooperative-members member))
        (current-time block-height)
        (member-id (var-get next-member-id)))
    
    (asserts! (is-none existing-member) ERR_MEMBER_EXISTS)
    (asserts! (> initial-contribution u0) ERR_INVALID_AMOUNT)
    (asserts! (<= need-score u100) ERR_INVALID_AMOUNT)
    
    ;; Create member record
    (map-set cooperative-members member
      {
        member-id: member-id,
        total-contributions: initial-contribution,
        equity-shares: (calculate-equity-shares member),
        join-date: current-time,
        active-status: true,
        housing-unit-id: none,
        need-assessment-score: need-score
      }
    )
    
    ;; Record initial contribution
    (map-set member-contributions
      { member: member, contribution-id: u1 }
      {
        amount: initial-contribution,
        contribution-type: "initial-membership",
        timestamp: current-time,
        approved: true
      }
    )
    
    ;; Update cooperative fund and counters
    (var-set cooperative-fund (+ (var-get cooperative-fund) initial-contribution))
    (var-set next-member-id (+ member-id u1))
    (var-set total-equity-shares (+ (var-get total-equity-shares) (calculate-equity-shares member)))
    
    (ok member-id)
  )
)

(define-public (add-contribution (member principal) (amount uint) (contribution-type (string-ascii 50)))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND))
        (current-time block-height)
        (new-total (+ (get total-contributions member-info) amount)))
    
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (get active-status member-info) ERR_MEMBER_NOT_ELIGIBLE)
    
    ;; Update member contributions
    (map-set cooperative-members member
      (merge member-info { total-contributions: new-total })
    )
    
    ;; Record contribution
    (map-set member-contributions
      { member: member, contribution-id: (+ (get member-id member-info) u1) }
      {
        amount: amount,
        contribution-type: contribution-type,
        timestamp: current-time,
        approved: true
      }
    )
    
    ;; Update cooperative fund
    (var-set cooperative-fund (+ (var-get cooperative-fund) amount))
    
    ;; Recalculate equity shares
    (unwrap-panic (update-member-equity member))
    
    (ok true)
  )
)

(define-public (add-housing-unit (unit-address (string-ascii 100)) (market-value uint) 
                                (monthly-maintenance uint) (unit-type (string-ascii 20)) 
                                (bedrooms uint))
  (let ((unit-id (var-get next-unit-id))
        (current-time block-height))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> market-value u0) ERR_INVALID_AMOUNT)
    
    (map-set housing-units unit-id
      {
        unit-address: unit-address,
        market-value: market-value,
        monthly-maintenance: monthly-maintenance,
        occupant: none,
        available: true,
        unit-type: unit-type,
        bedrooms: bedrooms,
        created-at: current-time
      }
    )
    
    (var-set next-unit-id (+ unit-id u1))
    (ok unit-id)
  )
)

(define-public (allocate-housing-unit (member principal) (unit-id uint))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND))
        (unit-info (unwrap! (map-get? housing-units unit-id) ERR_UNIT_NOT_FOUND)))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (get available unit-info) ERR_UNIT_NOT_AVAILABLE)
    (asserts! (get active-status member-info) ERR_MEMBER_NOT_ELIGIBLE)
    (asserts! (is-none (get housing-unit-id member-info)) ERR_MEMBER_NOT_ELIGIBLE)
    
    ;; Assign unit to member
    (map-set cooperative-members member
      (merge member-info { housing-unit-id: (some unit-id) })
    )
    
    ;; Update unit status
    (map-set housing-units unit-id
      (merge unit-info { occupant: (some member), available: false })
    )
    
    (ok true)
  )
)

(define-public (create-resource-sharing-agreement (member principal) 
                                                 (resource-type (string-ascii 50))
                                                 (description (string-ascii 200))
                                                 (terms (string-ascii 100)))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND))
        (current-time block-height))
    
    (asserts! (get active-status member-info) ERR_MEMBER_NOT_ELIGIBLE)
    
    (map-set resource-sharing-agreements
      { member: member, resource-type: resource-type }
      {
        resource-description: description,
        sharing-terms: terms,
        active: true,
        created-at: current-time
      }
    )
    
    (ok true)
  )
)

(define-public (update-member-equity (member principal))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND))
        (contributions (get total-contributions member-info))
        (join-date (get join-date member-info))
        (current-time block-height)
        (time-in-coop (- current-time join-date)))
    
    (let ((base-equity (/ contributions u100))
          (contribution-bonus (if (> contributions u10000) u10 u0))
          (time-bonus (/ time-in-coop u365))
          (total-percentage (+ base-equity (+ contribution-bonus time-bonus))))
      
      (map-set equity-calculations member
        {
          base-equity: base-equity,
          contribution-bonus: contribution-bonus,
          time-bonus: time-bonus,
          total-equity-percentage: total-percentage,
          last-calculation: current-time
        }
      )
      
      ;; Update member equity shares
      (map-set cooperative-members member
        (merge member-info { equity-shares: total-percentage })
      )
      
      (ok total-percentage)
    )
  )
)

(define-public (deactivate-member (member principal))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND)))
    
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set cooperative-members member
      (merge member-info { active-status: false })
    )
    
    (ok true)
  )
)

(define-public (get-member-housing-eligibility (member principal))
  (let ((member-info (unwrap! (map-get? cooperative-members member) ERR_MEMBER_NOT_FOUND)))
    
    (let ((contributions (get total-contributions member-info))
          (need-score (get need-assessment-score member-info))
          (equity-shares (get equity-shares member-info))
          (active-status (get active-status member-info)))
      
      (ok {
        eligible: (and active-status 
                      (> contributions u5000)
                      (> need-score u50)
                      (is-none (get housing-unit-id member-info))),
        priority-score: (+ need-score equity-shares),
        member-id: (get member-id member-info)
      })
    )
  )
)
