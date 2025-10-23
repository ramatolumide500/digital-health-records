;; Digital Health Records Manager
;; Manages patient health records with encryption, access control, and audit trails

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-PROVIDER (err u103))
(define-constant ERR-ACCESS-DENIED (err u104))
(define-constant ERR-RECORD-LOCKED (err u105))
(define-constant ERR-INVALID-DATA (err u106))

;; Data Variables
(define-data-var record-counter uint u0)
(define-data-var access-log-counter uint u0)
(define-data-var provider-counter uint u0)

;; Data Maps

;; Patient health records
(define-map health-records
  { patient: principal }
  {
    record-id: uint,
    data-hash: (string-ascii 64),
    created-at: uint,
    updated-at: uint,
    version: uint,
    active: bool,
    emergency-access: bool
  }
)

;; Healthcare providers
(define-map providers
  { provider: principal }
  {
    provider-id: uint,
    provider-name: (string-ascii 100),
    license-number: (string-ascii 50),
    registered-at: uint,
    active: bool,
    access-count: uint
  }
)

;; Access permissions
(define-map access-permissions
  { patient: principal, provider: principal }
  {
    granted: bool,
    granted-at: uint,
    expires-at: uint,
    access-level: (string-ascii 20),
    revoked: bool
  }
)

;; Access audit log
(define-map access-logs
  { log-id: uint }
  {
    patient: principal,
    provider: principal,
    accessed-at: uint,
    access-type: (string-ascii 20),
    data-hash: (string-ascii 64),
    success: bool
  }
)

;; Record updates history
(define-map record-updates
  { patient: principal, version: uint }
  {
    updated-by: principal,
    data-hash: (string-ascii 64),
    updated-at: uint,
    update-type: (string-ascii 50)
  }
)

;; Patient Management Functions

;; Create a new health record
(define-public (create-health-record (data-hash (string-ascii 64)) (enable-emergency bool))
  (let
    (
      (existing-record (map-get? health-records { patient: tx-sender }))
      (new-record-id (+ (var-get record-counter) u1))
    )
    (asserts! (is-none existing-record) ERR-ALREADY-EXISTS)
    (asserts! (> (len data-hash) u0) ERR-INVALID-DATA)
    
    (var-set record-counter new-record-id)
    (map-set health-records
      { patient: tx-sender }
      {
        record-id: new-record-id,
        data-hash: data-hash,
        created-at: block-height,
        updated-at: block-height,
        version: u1,
        active: true,
        emergency-access: enable-emergency
      }
    )
    (map-set record-updates
      { patient: tx-sender, version: u1 }
      {
        updated-by: tx-sender,
        data-hash: data-hash,
        updated-at: block-height,
        update-type: "initial-creation"
      }
    )
    (ok new-record-id)
  )
)

;; Update health record
(define-public (update-health-record (new-data-hash (string-ascii 64)))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: tx-sender }) ERR-NOT-FOUND))
      (new-version (+ (get version record) u1))
    )
    (asserts! (get active record) ERR-RECORD-LOCKED)
    (asserts! (> (len new-data-hash) u0) ERR-INVALID-DATA)
    
    (map-set health-records
      { patient: tx-sender }
      (merge record {
        data-hash: new-data-hash,
        updated-at: block-height,
        version: new-version
      })
    )
    (map-set record-updates
      { patient: tx-sender, version: new-version }
      {
        updated-by: tx-sender,
        data-hash: new-data-hash,
        updated-at: block-height,
        update-type: "patient-update"
      }
    )
    (ok new-version)
  )
)

;; Toggle emergency access
(define-public (set-emergency-access (enabled bool))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: tx-sender }) ERR-NOT-FOUND))
    )
    (map-set health-records
      { patient: tx-sender }
      (merge record { emergency-access: enabled })
    )
    (ok true)
  )
)

;; Provider Management Functions

;; Register as healthcare provider
(define-public (register-provider
  (provider-name (string-ascii 100))
  (license-number (string-ascii 50)))
  (let
    (
      (existing-provider (map-get? providers { provider: tx-sender }))
      (new-provider-id (+ (var-get provider-counter) u1))
    )
    (asserts! (is-none existing-provider) ERR-ALREADY-EXISTS)
    (asserts! (> (len provider-name) u0) ERR-INVALID-DATA)
    (asserts! (> (len license-number) u0) ERR-INVALID-DATA)
    
    (var-set provider-counter new-provider-id)
    (map-set providers
      { provider: tx-sender }
      {
        provider-id: new-provider-id,
        provider-name: provider-name,
        license-number: license-number,
        registered-at: block-height,
        active: true,
        access-count: u0
      }
    )
    (ok new-provider-id)
  )
)

;; Access Control Functions

;; Grant access to a provider
(define-public (grant-access
  (provider-address principal)
  (access-level (string-ascii 20))
  (duration uint))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: tx-sender }) ERR-NOT-FOUND))
      (provider-info (unwrap! (map-get? providers { provider: provider-address }) ERR-INVALID-PROVIDER))
      (expiration (+ block-height duration))
    )
    (asserts! (get active provider-info) ERR-INVALID-PROVIDER)
    (asserts! (> duration u0) ERR-INVALID-DATA)
    
    (map-set access-permissions
      { patient: tx-sender, provider: provider-address }
      {
        granted: true,
        granted-at: block-height,
        expires-at: expiration,
        access-level: access-level,
        revoked: false
      }
    )
    (ok true)
  )
)

;; Revoke provider access
(define-public (revoke-access (provider-address principal))
  (let
    (
      (permission (unwrap! (map-get? access-permissions
        { patient: tx-sender, provider: provider-address }) ERR-NOT-FOUND))
    )
    (map-set access-permissions
      { patient: tx-sender, provider: provider-address }
      (merge permission { revoked: true, granted: false })
    )
    (ok true)
  )
)

;; Access health record (by provider)
(define-public (access-record (patient-address principal) (access-type (string-ascii 20)))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: patient-address }) ERR-NOT-FOUND))
      (provider-info (unwrap! (map-get? providers { provider: tx-sender }) ERR-INVALID-PROVIDER))
      (permission (map-get? access-permissions { patient: patient-address, provider: tx-sender }))
      (log-id (+ (var-get access-log-counter) u1))
      (has-access (check-access patient-address tx-sender))
    )
    (asserts! (get active provider-info) ERR-INVALID-PROVIDER)
    
    (if has-access
      (begin
        (var-set access-log-counter log-id)
        (map-set access-logs
          { log-id: log-id }
          {
            patient: patient-address,
            provider: tx-sender,
            accessed-at: block-height,
            access-type: access-type,
            data-hash: (get data-hash record),
            success: true
          }
        )
        (map-set providers
          { provider: tx-sender }
          (merge provider-info {
            access-count: (+ (get access-count provider-info) u1)
          })
        )
        (ok (get data-hash record))
      )
      (begin
        (var-set access-log-counter log-id)
        (map-set access-logs
          { log-id: log-id }
          {
            patient: patient-address,
            provider: tx-sender,
            accessed-at: block-height,
            access-type: access-type,
            data-hash: "",
            success: false
          }
        )
        ERR-ACCESS-DENIED
      )
    )
  )
)

;; Emergency access (special provision)
(define-public (emergency-access-record (patient-address principal))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: patient-address }) ERR-NOT-FOUND))
      (provider-info (unwrap! (map-get? providers { provider: tx-sender }) ERR-INVALID-PROVIDER))
      (log-id (+ (var-get access-log-counter) u1))
    )
    (asserts! (get active provider-info) ERR-INVALID-PROVIDER)
    (asserts! (get emergency-access record) ERR-ACCESS-DENIED)
    
    (var-set access-log-counter log-id)
    (map-set access-logs
      { log-id: log-id }
      {
        patient: patient-address,
        provider: tx-sender,
        accessed-at: block-height,
        access-type: "emergency",
        data-hash: (get data-hash record),
        success: true
      }
    )
    (ok (get data-hash record))
  )
)

;; Provider updates record (with patient permission)
(define-public (provider-update-record
  (patient-address principal)
  (new-data-hash (string-ascii 64)))
  (let
    (
      (record (unwrap! (map-get? health-records { patient: patient-address }) ERR-NOT-FOUND))
      (has-access (check-access patient-address tx-sender))
      (new-version (+ (get version record) u1))
    )
    (asserts! has-access ERR-ACCESS-DENIED)
    (asserts! (get active record) ERR-RECORD-LOCKED)
    (asserts! (> (len new-data-hash) u0) ERR-INVALID-DATA)
    
    (map-set health-records
      { patient: patient-address }
      (merge record {
        data-hash: new-data-hash,
        updated-at: block-height,
        version: new-version
      })
    )
    (map-set record-updates
      { patient: patient-address, version: new-version }
      {
        updated-by: tx-sender,
        data-hash: new-data-hash,
        updated-at: block-height,
        update-type: "provider-update"
      }
    )
    (ok new-version)
  )
)

;; Private Helper Functions

(define-private (check-access (patient principal) (provider principal))
  (match (map-get? access-permissions { patient: patient, provider: provider })
    permission
      (and
        (get granted permission)
        (not (get revoked permission))
        (<= block-height (get expires-at permission))
      )
    false
  )
)

;; Read-Only Functions

(define-read-only (get-health-record (patient principal))
  (map-get? health-records { patient: patient })
)

(define-read-only (get-provider-info (provider principal))
  (map-get? providers { provider: provider })
)

(define-read-only (get-access-permission (patient principal) (provider principal))
  (map-get? access-permissions { patient: patient, provider: provider })
)

(define-read-only (get-access-log (log-id uint))
  (map-get? access-logs { log-id: log-id })
)

(define-read-only (get-record-update (patient principal) (version-num uint))
  (map-get? record-updates { patient: patient, version: version-num })
)

(define-read-only (has-active-access (patient principal) (provider principal))
  (ok (check-access patient provider))
)

(define-read-only (get-stats)
  (ok {
    total-records: (var-get record-counter),
    total-providers: (var-get provider-counter),
    total-access-logs: (var-get access-log-counter)
  })
)

(define-read-only (get-record-version (patient principal))
  (match (map-get? health-records { patient: patient })
    record (ok (get version record))
    ERR-NOT-FOUND
  )
)

(define-read-only (is-emergency-enabled (patient principal))
  (match (map-get? health-records { patient: patient })
    record (ok (get emergency-access record))
    ERR-NOT-FOUND
  )
)
