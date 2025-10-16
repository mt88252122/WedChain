;; Marriage Registry Contract
;; This contract manages marriage proposals, acceptance, and verification
;; It provides immutable proof of marriage unions on the blockchain

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_PROPOSED (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_ALREADY_MARRIED (err u104))
(define-constant ERR_CANNOT_MARRY_SELF (err u105))
(define-constant ERR_NOT_PARTNER (err u106))
(define-constant ERR_INVALID_DATE (err u107))
(define-constant ERR_PROPOSAL_EXPIRED (err u108))
(define-constant ERR_INVALID_INPUT (err u109))
(define-constant ERR_MARRIAGE_NOT_FOUND (err u110))

;; Marriage status constants
(define-constant STATUS_PROPOSED u0)
(define-constant STATUS_ACCEPTED u1)
(define-constant STATUS_ACTIVE u2)
(define-constant STATUS_CANCELLED u3)

;; Data structures
(define-map marriage-proposals
  { proposal-id: uint }
  {
    proposer: principal,
    partner: principal,
    proposer-name: (string-ascii 100),
    partner-name: (string-ascii 100),
    vows: (string-ascii 500),
    wedding-date: uint,
    ceremony-details: (string-ascii 300),
    proposal-date: uint,
    expiry-date: uint,
    status: uint,
    acceptance-signature: (optional (string-ascii 200)),
    acceptance-date: (optional uint)
  }
)

;; Track active marriages
(define-map marriages
  { marriage-id: uint }
  {
    spouse-1: principal,
    spouse-2: principal,
    spouse-1-name: (string-ascii 100),
    spouse-2-name: (string-ascii 100),
    marriage-date: uint,
    ceremony-location: (string-ascii 300),
    vows: (string-ascii 500),
    witnesses: (list 10 (string-ascii 100)),
    certificate-id: (optional uint),
    anniversary-count: uint,
    status: uint
  }
)

;; Track marriage status by principals
(define-map marriage-status
  { person: principal }
  {
    married: bool,
    spouse: (optional principal),
    marriage-id: (optional uint),
    marriage-date: (optional uint)
  }
)

;; Track proposal relationships to prevent duplicates
(define-map proposal-pairs
  { proposer: principal, partner: principal }
  { proposal-id: uint, active: bool }
)

;; Anniversary tracking
(define-map anniversaries
  { marriage-id: uint, year: uint }
  {
    celebration-date: uint,
    message: (string-ascii 300),
    gifts-exchanged: bool
  }
)

;; Global state variables
(define-data-var next-proposal-id uint u1)
(define-data-var next-marriage-id uint u1)
(define-data-var total-proposals uint u0)
(define-data-var total-marriages uint u0)
(define-data-var total-anniversaries uint u0)
(define-data-var proposal-validity-period uint u2160) ;; ~15 days in blocks (10 min/block)

;; Read-only functions

(define-read-only (get-proposal (proposal-id uint))
  (map-get? marriage-proposals { proposal-id: proposal-id })
)

(define-read-only (get-marriage (marriage-id uint))
  (map-get? marriages { marriage-id: marriage-id })
)

(define-read-only (get-marriage-status (person principal))
  (default-to 
    { married: false, spouse: none, marriage-id: none, marriage-date: none }
    (map-get? marriage-status { person: person })
  )
)

(define-read-only (get-anniversary (marriage-id uint) (year uint))
  (map-get? anniversaries { marriage-id: marriage-id, year: year })
)

(define-read-only (get-proposal-by-pair (proposer principal) (partner principal))
  (map-get? proposal-pairs { proposer: proposer, partner: partner })
)

(define-read-only (get-platform-stats)
  {
    total-proposals: (var-get total-proposals),
    total-marriages: (var-get total-marriages),
    total-anniversaries: (var-get total-anniversaries),
    next-proposal-id: (var-get next-proposal-id),
    next-marriage-id: (var-get next-marriage-id)
  }
)

(define-read-only (is-married (person principal))
  (get married (get-marriage-status person))
)

(define-read-only (are-married-to-each-other (person1 principal) (person2 principal))
  (let
    (
      (person1-status (get-marriage-status person1))
      (person2-status (get-marriage-status person2))
    )
    (and
      (get married person1-status)
      (get married person2-status)
      (is-eq (get spouse person1-status) (some person2))
      (is-eq (get spouse person2-status) (some person1))
    )
  )
)

(define-read-only (get-years-married (person principal))
  (match (get marriage-date (get-marriage-status person))
    marriage-date
    (/ (- stacks-block-height marriage-date) u52560) ;; Approximate blocks per year
    u0
  )
)

;; Public functions

;; Create a marriage proposal
(define-public (create-proposal
    (partner principal)
    (proposer-name (string-ascii 100))
    (partner-name (string-ascii 100))
    (vows (string-ascii 500))
    (wedding-date uint)
    (ceremony-details (string-ascii 300))
  )
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (expiry-date (+ stacks-block-height (var-get proposal-validity-period)))
      (existing-pair (get-proposal-by-pair tx-sender partner))
    )
    ;; Validation checks
    (asserts! (not (is-eq tx-sender partner)) ERR_CANNOT_MARRY_SELF)
    (asserts! (not (is-married tx-sender)) ERR_ALREADY_MARRIED)
    (asserts! (not (is-married partner)) ERR_ALREADY_MARRIED)
    (asserts! (> wedding-date stacks-block-height) ERR_INVALID_DATE)
    (asserts! (> (len proposer-name) u0) ERR_INVALID_INPUT)
    (asserts! (> (len partner-name) u0) ERR_INVALID_INPUT)
    (asserts! (> (len vows) u10) ERR_INVALID_INPUT)
    
    ;; Check for existing active proposal
    (asserts! 
      (match existing-pair
        pair-data (not (get active pair-data))
        true
      )
      ERR_ALREADY_PROPOSED
    )
    
    ;; Create proposal
    (map-set marriage-proposals
      { proposal-id: proposal-id }
      {
        proposer: tx-sender,
        partner: partner,
        proposer-name: proposer-name,
        partner-name: partner-name,
        vows: vows,
        wedding-date: wedding-date,
        ceremony-details: ceremony-details,
        proposal-date: stacks-block-height,
        expiry-date: expiry-date,
        status: STATUS_PROPOSED,
        acceptance-signature: none,
        acceptance-date: none
      }
    )
    
    ;; Track proposal pair
    (map-set proposal-pairs
      { proposer: tx-sender, partner: partner }
      { proposal-id: proposal-id, active: true }
    )
    
    ;; Update counters
    (var-set next-proposal-id (+ proposal-id u1))
    (var-set total-proposals (+ (var-get total-proposals) u1))
    
    (ok proposal-id)
  )
)

;; Accept a marriage proposal
(define-public (accept-proposal 
    (proposal-id uint) 
    (acceptance-signature (string-ascii 200))
  )
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (marriage-id (var-get next-marriage-id))
    )
    ;; Validation checks
    (asserts! (is-eq tx-sender (get partner proposal)) ERR_NOT_PARTNER)
    (asserts! (is-eq (get status proposal) STATUS_PROPOSED) ERR_INVALID_STATUS)
    (asserts! (< stacks-block-height (get expiry-date proposal)) ERR_PROPOSAL_EXPIRED)
    (asserts! (not (is-married tx-sender)) ERR_ALREADY_MARRIED)
    (asserts! (not (is-married (get proposer proposal))) ERR_ALREADY_MARRIED)
    (asserts! (> (len acceptance-signature) u10) ERR_INVALID_INPUT)
    
    ;; Update proposal status
    (map-set marriage-proposals
      { proposal-id: proposal-id }
      (merge proposal {
        status: STATUS_ACCEPTED,
        acceptance-signature: (some acceptance-signature),
        acceptance-date: (some stacks-block-height)
      })
    )
    
    ;; Create marriage record
    (map-set marriages
      { marriage-id: marriage-id }
      {
        spouse-1: (get proposer proposal),
        spouse-2: tx-sender,
        spouse-1-name: (get proposer-name proposal),
        spouse-2-name: (get partner-name proposal),
        marriage-date: stacks-block-height,
        ceremony-location: (get ceremony-details proposal),
        vows: (get vows proposal),
        witnesses: (list),
        certificate-id: none,
        anniversary-count: u0,
        status: STATUS_ACTIVE
      }
    )
    
    ;; Update marriage status for both spouses
    (map-set marriage-status
      { person: (get proposer proposal) }
      {
        married: true,
        spouse: (some tx-sender),
        marriage-id: (some marriage-id),
        marriage-date: (some stacks-block-height)
      }
    )
    
    (map-set marriage-status
      { person: tx-sender }
      {
        married: true,
        spouse: (some (get proposer proposal)),
        marriage-id: (some marriage-id),
        marriage-date: (some stacks-block-height)
      }
    )
    
    ;; Update proposal pair status
    (map-set proposal-pairs
      { proposer: (get proposer proposal), partner: tx-sender }
      { proposal-id: proposal-id, active: false }
    )
    
    ;; Update counters
    (var-set next-marriage-id (+ marriage-id u1))
    (var-set total-marriages (+ (var-get total-marriages) u1))
    
    (ok marriage-id)
  )
)

;; Cancel a proposal (only proposer can cancel)
(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR_PROPOSAL_NOT_FOUND))
    )
    ;; Only proposer can cancel
    (asserts! (is-eq tx-sender (get proposer proposal)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS_PROPOSED) ERR_INVALID_STATUS)
    
    ;; Update proposal status
    (map-set marriage-proposals
      { proposal-id: proposal-id }
      (merge proposal { status: STATUS_CANCELLED })
    )
    
    ;; Update proposal pair status
    (map-set proposal-pairs
      { proposer: tx-sender, partner: (get partner proposal) }
      { proposal-id: proposal-id, active: false }
    )
    
    (ok true)
  )
)

;; Add witnesses to a marriage (either spouse can add)
(define-public (add-witnesses
    (marriage-id uint)
    (witnesses-list (list 10 (string-ascii 100)))
  )
  (let
    (
      (marriage (unwrap! (get-marriage marriage-id) ERR_MARRIAGE_NOT_FOUND))
    )
    ;; Only spouses can add witnesses
    (asserts! 
      (or 
        (is-eq tx-sender (get spouse-1 marriage))
        (is-eq tx-sender (get spouse-2 marriage))
      ) 
      ERR_UNAUTHORIZED
    )
    
    ;; Update marriage with witnesses
    (map-set marriages
      { marriage-id: marriage-id }
      (merge marriage { witnesses: witnesses-list })
    )
    
    (ok true)
  )
)

;; Record anniversary celebration
(define-public (celebrate-anniversary
    (marriage-id uint)
    (year uint)
    (message (string-ascii 300))
    (gifts-exchanged bool)
  )
  (let
    (
      (marriage (unwrap! (get-marriage marriage-id) ERR_MARRIAGE_NOT_FOUND))
    )
    ;; Only spouses can record anniversary
    (asserts! 
      (or 
        (is-eq tx-sender (get spouse-1 marriage))
        (is-eq tx-sender (get spouse-2 marriage))
      ) 
      ERR_UNAUTHORIZED
    )
    (asserts! (> year u0) ERR_INVALID_INPUT)
    (asserts! (> (len message) u0) ERR_INVALID_INPUT)
    
    ;; Record anniversary
    (map-set anniversaries
      { marriage-id: marriage-id, year: year }
      {
        celebration-date: stacks-block-height,
        message: message,
        gifts-exchanged: gifts-exchanged
      }
    )
    
    ;; Update anniversary count in marriage record
    (map-set marriages
      { marriage-id: marriage-id }
      (merge marriage { anniversary-count: (+ (get anniversary-count marriage) u1) })
    )
    
    (var-set total-anniversaries (+ (var-get total-anniversaries) u1))
    
    (ok true)
  )
)

;; Verify marriage between two people (public function for verification)
(define-public (verify-marriage (person1 principal) (person2 principal))
  (ok (are-married-to-each-other person1 person2))
)

;; Get marriage details for verification
(define-public (get-marriage-details (person1 principal) (person2 principal))
  (let
    (
      (person1-status (get-marriage-status person1))
    )
    (if (are-married-to-each-other person1 person2)
      (match (get marriage-id person1-status)
        marriage-id (ok (get-marriage marriage-id))
        (err ERR_MARRIAGE_NOT_FOUND)
      )
      (err ERR_MARRIAGE_NOT_FOUND)
    )
  )
)

;; Update ceremony location (for planning purposes)
(define-public (update-ceremony-location
    (marriage-id uint)
    (new-location (string-ascii 200))
  )
  (let
    (
      (marriage (unwrap! (get-marriage marriage-id) ERR_MARRIAGE_NOT_FOUND))
    )
    ;; Only spouses can update location
    (asserts! 
      (or 
        (is-eq tx-sender (get spouse-1 marriage))
        (is-eq tx-sender (get spouse-2 marriage))
      ) 
      ERR_UNAUTHORIZED
    )
    (asserts! (> (len new-location) u0) ERR_INVALID_INPUT)
    
    ;; Update ceremony location
    (map-set marriages
      { marriage-id: marriage-id }
      (merge marriage { ceremony-location: new-location })
    )
    
    (ok true)
  )
)

;; Administrative functions

;; Set proposal validity period (contract owner only)
(define-public (set-proposal-validity-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> new-period u0) ERR_INVALID_INPUT)
    (var-set proposal-validity-period new-period)
    (ok true)
  )
)

;; Get proposal validity period
(define-read-only (get-proposal-validity-period)
  (var-get proposal-validity-period)
)

;; title: marriage-registry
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

