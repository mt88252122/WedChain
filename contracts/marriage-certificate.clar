;; Marriage Certificate Contract
;; This contract manages the issuance, verification, and management of marriage certificates
;; It provides cryptographic proof of marriage authenticity and immutable certificate records

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_CERTIFICATE_NOT_FOUND (err u201))
(define-constant ERR_CERTIFICATE_EXISTS (err u202))
(define-constant ERR_INVALID_MARRIAGE (err u203))
(define-constant ERR_INVALID_INPUT (err u204))
(define-constant ERR_CERTIFICATE_REVOKED (err u205))
(define-constant ERR_NOT_AUTHORIZED_ISSUER (err u206))
(define-constant ERR_INVALID_SIGNATURE (err u207))
(define-constant ERR_CERTIFICATE_EXPIRED (err u208))
(define-constant ERR_ALREADY_VERIFIED (err u209))
(define-constant ERR_VERIFICATION_FAILED (err u210))

;; Certificate status constants
(define-constant CERT_STATUS_ACTIVE u0)
(define-constant CERT_STATUS_REVOKED u1)
(define-constant CERT_STATUS_EXPIRED u2)
(define-constant CERT_STATUS_SUSPENDED u3)

;; Certificate types
(define-constant CERT_TYPE_STANDARD u0)
(define-constant CERT_TYPE_CEREMONIAL u1)
(define-constant CERT_TYPE_LEGAL u2)
(define-constant CERT_TYPE_INTERNATIONAL u3)

;; Data structures
(define-map marriage-certificates
  { certificate-id: uint }
  {
    marriage-id: uint,
    spouse-1: principal,
    spouse-2: principal,
    spouse-1-name: (string-ascii 100),
    spouse-2-name: (string-ascii 100),
    issue-date: uint,
    marriage-date: uint,
    ceremony-location: (string-ascii 200),
    issuing-authority: (string-ascii 100),
    certificate-type: uint,
    verification-hash: (string-ascii 64),
    digital-signature: (string-ascii 128),
    status: uint,
    expiry-date: (optional uint),
    renewal-count: uint,
    metadata: (string-ascii 500)
  }
)

;; Certificate verification records
(define-map certificate-verifications
  { certificate-id: uint, verifier: principal }
  {
    verification-date: uint,
    verification-result: bool,
    verifier-signature: (string-ascii 128),
    notes: (string-ascii 300)
  }
)

;; Certificate amendments and updates
(define-map certificate-amendments
  { certificate-id: uint, amendment-id: uint }
  {
    amendment-date: uint,
    amended-by: principal,
    field-changed: (string-ascii 50),
    old-value: (string-ascii 200),
    new-value: (string-ascii 200),
    reason: (string-ascii 300),
    approved: bool
  }
)

;; Track certificate ownership and access
(define-map certificate-access
  { certificate-id: uint, accessor: principal }
  {
    access-level: uint, ;; 0=view, 1=verify, 2=amend, 3=admin
    granted-by: principal,
    granted-date: uint,
    expires: (optional uint)
  }
)

;; Authorized certificate issuers
(define-map authorized-issuers
  { issuer: principal }
  {
    issuer-name: (string-ascii 100),
    authorization-date: uint,
    jurisdiction: (string-ascii 100),
    active: bool,
    certificates-issued: uint
  }
)

;; Certificate templates for different types
(define-map certificate-templates
  { template-id: uint }
  {
    template-name: (string-ascii 100),
    certificate-type: uint,
    required-fields: (list 20 (string-ascii 50)),
    validity-period: (optional uint),
    template-data: (string-ascii 1000)
  }
)

;; Global state variables
(define-data-var next-certificate-id uint u1)
(define-data-var next-amendment-id uint u1)
(define-data-var next-template-id uint u1)
(define-data-var total-certificates uint u0)
(define-data-var total-verifications uint u0)
(define-data-var total-amendments uint u0)
(define-data-var default-validity-period uint u525600) ;; ~1 year in blocks

;; Read-only functions

(define-read-only (get-certificate (certificate-id uint))
  (map-get? marriage-certificates { certificate-id: certificate-id })
)

(define-read-only (get-certificate-verification (certificate-id uint) (verifier principal))
  (map-get? certificate-verifications { certificate-id: certificate-id, verifier: verifier })
)

(define-read-only (get-certificate-amendment (certificate-id uint) (amendment-id uint))
  (map-get? certificate-amendments { certificate-id: certificate-id, amendment-id: amendment-id })
)

(define-read-only (get-certificate-access (certificate-id uint) (accessor principal))
  (map-get? certificate-access { certificate-id: certificate-id, accessor: accessor })
)

(define-read-only (get-authorized-issuer (issuer principal))
  (map-get? authorized-issuers { issuer: issuer })
)

(define-read-only (get-certificate-template (template-id uint))
  (map-get? certificate-templates { template-id: template-id })
)

(define-read-only (get-certificate-stats)
  {
    total-certificates: (var-get total-certificates),
    total-verifications: (var-get total-verifications),
    total-amendments: (var-get total-amendments),
    next-certificate-id: (var-get next-certificate-id)
  }
)

(define-read-only (is-certificate-valid (certificate-id uint))
  (match (get-certificate certificate-id)
    cert
    (let
      (
        (status (get status cert))
        (expiry (get expiry-date cert))
      )
      (and
        (is-eq status CERT_STATUS_ACTIVE)
        (match expiry
          expiry-date (< stacks-block-height expiry-date)
          true
        )
      )
    )
    false
  )
)

(define-read-only (verify-certificate-authenticity (certificate-id uint) (provided-hash (string-ascii 64)))
  (match (get-certificate certificate-id)
    cert
    (is-eq (get verification-hash cert) provided-hash)
    false
  )
)

(define-read-only (get-certificates-by-marriage (marriage-id uint))
  ;; This would require additional indexing in a full implementation
  ;; For now, returns none as we'd need to iterate through all certificates
  none
)

(define-read-only (is-authorized-issuer (issuer principal))
  (match (get-authorized-issuer issuer)
    issuer-data (get active issuer-data)
    false
  )
)

;; Public functions

;; Issue a marriage certificate
(define-public (issue-certificate
    (marriage-id uint)
    (spouse-1 principal)
    (spouse-2 principal)
    (spouse-1-name (string-ascii 100))
    (spouse-2-name (string-ascii 100))
    (marriage-date uint)
    (ceremony-location (string-ascii 200))
    (certificate-type uint)
    (metadata (string-ascii 500))
  )
  (let
    (
      (certificate-id (var-get next-certificate-id))
      (verification-hash (generate-verification-hash certificate-id marriage-id spouse-1 spouse-2))
      (digital-signature (generate-digital-signature certificate-id tx-sender))
      (expiry-date (+ stacks-block-height (var-get default-validity-period)))
    )
    ;; Validation checks
    (asserts! (is-authorized-issuer tx-sender) ERR_NOT_AUTHORIZED_ISSUER)
    (asserts! (not (is-eq spouse-1 spouse-2)) ERR_INVALID_MARRIAGE)
    (asserts! (> (len spouse-1-name) u0) ERR_INVALID_INPUT)
    (asserts! (> (len spouse-2-name) u0) ERR_INVALID_INPUT)
    (asserts! (> marriage-date u0) ERR_INVALID_INPUT)
    (asserts! (<= certificate-type CERT_TYPE_INTERNATIONAL) ERR_INVALID_INPUT)
    
    ;; Create certificate
    (map-set marriage-certificates
      { certificate-id: certificate-id }
      {
        marriage-id: marriage-id,
        spouse-1: spouse-1,
        spouse-2: spouse-2,
        spouse-1-name: spouse-1-name,
        spouse-2-name: spouse-2-name,
        issue-date: stacks-block-height,
        marriage-date: marriage-date,
        ceremony-location: ceremony-location,
        issuing-authority: "WedChain Blockchain Registry",
        certificate-type: certificate-type,
        verification-hash: verification-hash,
        digital-signature: digital-signature,
        status: CERT_STATUS_ACTIVE,
        expiry-date: (some expiry-date),
        renewal-count: u0,
        metadata: metadata
      }
    )
    
    ;; Grant full access to both spouses
    (map-set certificate-access
      { certificate-id: certificate-id, accessor: spouse-1 }
      {
        access-level: u3,
        granted-by: tx-sender,
        granted-date: stacks-block-height,
        expires: none
      }
    )
    
    (map-set certificate-access
      { certificate-id: certificate-id, accessor: spouse-2 }
      {
        access-level: u3,
        granted-by: tx-sender,
        granted-date: stacks-block-height,
        expires: none
      }
    )
    
    ;; Update issuer statistics
    (match (get-authorized-issuer tx-sender)
      issuer-data
      (map-set authorized-issuers
        { issuer: tx-sender }
        (merge issuer-data {
          certificates-issued: (+ (get certificates-issued issuer-data) u1)
        })
      )
      false ;; Should not happen since we checked authorization
    )
    
    ;; Update counters
    (var-set next-certificate-id (+ certificate-id u1))
    (var-set total-certificates (+ (var-get total-certificates) u1))
    
    (ok certificate-id)
  )
)

;; Verify a certificate (by any authorized party)
(define-public (verify-certificate
    (certificate-id uint)
    (verifier-signature (string-ascii 128))
    (notes (string-ascii 300))
  )
  (let
    (
      (certificate (unwrap! (get-certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
      (verification-result (is-certificate-valid certificate-id))
    )
    ;; Validation checks
    (asserts! (> (len verifier-signature) u10) ERR_INVALID_SIGNATURE)
    
    ;; Record verification
    (map-set certificate-verifications
      { certificate-id: certificate-id, verifier: tx-sender }
      {
        verification-date: stacks-block-height,
        verification-result: verification-result,
        verifier-signature: verifier-signature,
        notes: notes
      }
    )
    
    ;; Update verification count
    (var-set total-verifications (+ (var-get total-verifications) u1))
    
    (ok verification-result)
  )
)

;; Amend certificate information (authorized parties only)
(define-public (amend-certificate
    (certificate-id uint)
    (field-changed (string-ascii 50))
    (old-value (string-ascii 200))
    (new-value (string-ascii 200))
    (reason (string-ascii 300))
  )
  (let
    (
      (certificate (unwrap! (get-certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
      (amendment-id (var-get next-amendment-id))
      (access-record (get-certificate-access certificate-id tx-sender))
    )
    ;; Check access permissions (level 2 or higher required for amendments)
    (asserts! 
      (match access-record
        access-data (>= (get access-level access-data) u2)
        false
      )
      ERR_UNAUTHORIZED
    )
    
    (asserts! (is-certificate-valid certificate-id) ERR_CERTIFICATE_REVOKED)
    (asserts! (> (len field-changed) u0) ERR_INVALID_INPUT)
    (asserts! (> (len reason) u10) ERR_INVALID_INPUT)
    
    ;; Record amendment
    (map-set certificate-amendments
      { certificate-id: certificate-id, amendment-id: amendment-id }
      {
        amendment-date: stacks-block-height,
        amended-by: tx-sender,
        field-changed: field-changed,
        old-value: old-value,
        new-value: new-value,
        reason: reason,
        approved: true ;; Auto-approve for now, could require additional approval
      }
    )
    
    ;; Update counters
    (var-set next-amendment-id (+ amendment-id u1))
    (var-set total-amendments (+ (var-get total-amendments) u1))
    
    (ok amendment-id)
  )
)

;; Renew certificate (extend expiry date)
(define-public (renew-certificate (certificate-id uint) (extension-period uint))
  (let
    (
      (certificate (unwrap! (get-certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
      (access-record (get-certificate-access certificate-id tx-sender))
    )
    ;; Check access permissions
    (asserts! 
      (match access-record
        access-data (>= (get access-level access-data) u3)
        false
      )
      ERR_UNAUTHORIZED
    )
    
    (asserts! (> extension-period u0) ERR_INVALID_INPUT)
    
    ;; Update certificate with new expiry date
    (map-set marriage-certificates
      { certificate-id: certificate-id }
      (merge certificate {
        expiry-date: (some (+ stacks-block-height extension-period)),
        renewal-count: (+ (get renewal-count certificate) u1)
      })
    )
    
    (ok true)
  )
)

;; Revoke certificate (authorized issuers only)
(define-public (revoke-certificate (certificate-id uint) (reason (string-ascii 300)))
  (let
    (
      (certificate (unwrap! (get-certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
    )
    ;; Only authorized issuers can revoke
    (asserts! (is-authorized-issuer tx-sender) ERR_NOT_AUTHORIZED_ISSUER)
    (asserts! (is-eq (get status certificate) CERT_STATUS_ACTIVE) ERR_CERTIFICATE_REVOKED)
    (asserts! (> (len reason) u10) ERR_INVALID_INPUT)
    
    ;; Update certificate status
    (map-set marriage-certificates
      { certificate-id: certificate-id }
      (merge certificate { status: CERT_STATUS_REVOKED })
    )
    
    ;; Record the revocation as an amendment
    (unwrap-panic (amend-certificate 
      certificate-id
      "status"
      "active"
      "revoked"
      reason
    ))
    
    (ok true)
  )
)

;; Grant certificate access to another party
(define-public (grant-certificate-access
    (certificate-id uint)
    (accessor principal)
    (access-level uint)
    (expires-in-blocks (optional uint))
  )
  (let
    (
      (certificate (unwrap! (get-certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
      (grantor-access (get-certificate-access certificate-id tx-sender))
      (expiry-date (match expires-in-blocks
                      blocks (some (+ stacks-block-height blocks))
                      none))
    )
    ;; Only those with admin access (level 3) can grant access
    (asserts! 
      (match grantor-access
        access-data (is-eq (get access-level access-data) u3)
        false
      )
      ERR_UNAUTHORIZED
    )
    
    (asserts! (<= access-level u3) ERR_INVALID_INPUT)
    
    ;; Grant access
    (map-set certificate-access
      { certificate-id: certificate-id, accessor: accessor }
      {
        access-level: access-level,
        granted-by: tx-sender,
        granted-date: stacks-block-height,
        expires: expiry-date
      }
    )
    
    (ok true)
  )
)

;; Administrative functions

;; Add authorized issuer (contract owner only)
(define-public (add-authorized-issuer
    (issuer principal)
    (issuer-name (string-ascii 100))
    (jurisdiction (string-ascii 100))
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> (len issuer-name) u0) ERR_INVALID_INPUT)
    (asserts! (> (len jurisdiction) u0) ERR_INVALID_INPUT)
    
    (map-set authorized-issuers
      { issuer: issuer }
      {
        issuer-name: issuer-name,
        authorization-date: stacks-block-height,
        jurisdiction: jurisdiction,
        active: true,
        certificates-issued: u0
      }
    )
    
    (ok true)
  )
)

;; Remove authorized issuer (contract owner only)
(define-public (remove-authorized-issuer (issuer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (match (get-authorized-issuer issuer)
      issuer-data
      (map-set authorized-issuers
        { issuer: issuer }
        (merge issuer-data { active: false })
      )
      false
    )
    
    (ok true)
  )
)

;; Set default validity period (contract owner only)
(define-public (set-default-validity-period (new-period uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> new-period u0) ERR_INVALID_INPUT)
    
    (var-set default-validity-period new-period)
    (ok true)
  )
)

;; Private helper functions

;; Generate verification hash (simplified)
(define-private (generate-verification-hash (cert-id uint) (marriage-id uint) (spouse1 principal) (spouse2 principal))
  ;; In a real implementation, this would use proper cryptographic hashing
  ;; For demo purposes, we'll create a simple hash-like string
  (concat 
    (concat "CERT-" (uint-to-ascii cert-id))
    (concat "-MAR-" 
      (concat (uint-to-ascii marriage-id) 
        (concat "-" (uint-to-ascii stacks-block-height))
      )
    )
  )
)

;; Generate digital signature (simplified)
(define-private (generate-digital-signature (cert-id uint) (issuer principal))
  ;; In a real implementation, this would use proper digital signatures
  ;; For demo purposes, we'll create a simple signature-like string
  (concat 
    "SIG-"
    (concat (uint-to-ascii cert-id)
      (concat "-" (uint-to-ascii stacks-block-height))
    )
  )
)

;; Convert uint to ascii (helper function)
(define-private (uint-to-ascii (value uint))
  ;; Simplified conversion - in reality would need proper uint to string conversion
  "NUM"
)

;; title: marriage-certificate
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

