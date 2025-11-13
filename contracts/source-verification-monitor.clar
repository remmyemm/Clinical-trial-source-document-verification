;; title: source-verification-monitor
;; version: 1.0.0
;; summary: Clinical trial source document verification and discrepancy management
;; description: Verify data accuracy, compare with source documents, identify discrepancies, 
;;              correct errors, and ensure research integrity in clinical trials

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-severity (err u105))

;; Verification status codes
(define-constant status-pending u0)
(define-constant status-verified u1)
(define-constant status-discrepancy u2)
(define-constant status-resolved u3)
(define-constant status-queried u4)

;; Discrepancy severity levels
(define-constant severity-minor u1)
(define-constant severity-major u2)
(define-constant severity-critical u3)

;; Data Variables
(define-data-var verification-counter uint u0)
(define-data-var discrepancy-counter uint u0)
(define-data-var query-counter uint u0)

;; Data Maps

;; Verification records: track each verification activity
(define-map verification-records
    { verification-id: uint }
    {
        trial-id: (string-ascii 64),
        subject-id: (string-ascii 64),
        data-point: (string-ascii 128),
        crf-value: (string-ascii 256),
        source-value: (string-ascii 256),
        verifier: principal,
        verification-date: uint,
        status: uint,
        notes: (string-utf8 500)
    }
)

;; Discrepancy records: track identified data mismatches
(define-map discrepancy-records
    { discrepancy-id: uint }
    {
        verification-id: uint,
        severity: uint,
        description: (string-utf8 500),
        root-cause: (string-utf8 500),
        corrective-action: (string-utf8 500),
        reporter: principal,
        report-date: uint,
        resolution-date: (optional uint),
        resolved: bool
    }
)

;; Query records: track data queries and resolutions
(define-map query-records
    { query-id: uint }
    {
        verification-id: uint,
        discrepancy-id: uint,
        query-text: (string-utf8 500),
        response-text: (optional (string-utf8 500)),
        queried-by: principal,
        query-date: uint,
        response-date: (optional uint),
        completed: bool
    }
)

;; Authorized monitors: control access to verification functions
(define-map authorized-monitors
    { monitor: principal }
    { authorized: bool, added-at: uint }
)

;; Trial statistics: aggregate metrics per trial
(define-map trial-stats
    { trial-id: (string-ascii 64) }
    {
        total-verifications: uint,
        total-discrepancies: uint,
        total-queries: uint,
        resolved-discrepancies: uint,
        completed-queries: uint
    }
)

;; Public Functions

;; Add authorized monitor
(define-public (add-monitor (monitor principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-monitors
            { monitor: monitor }
            { authorized: true, added-at: block-height }
        ))
    )
)

;; Remove authorized monitor
(define-public (remove-monitor (monitor principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-monitors
            { monitor: monitor }
            { authorized: false, added-at: block-height }
        ))
    )
)

;; Create verification record
(define-public (create-verification-record
    (trial-id (string-ascii 64))
    (subject-id (string-ascii 64))
    (data-point (string-ascii 128))
    (crf-value (string-ascii 256))
    (source-value (string-ascii 256))
    (notes (string-utf8 500))
)
    (let
        (
            (verification-id (+ (var-get verification-counter) u1))
            (initial-status (if (is-eq crf-value source-value) status-verified status-discrepancy))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (map-set verification-records
            { verification-id: verification-id }
            {
                trial-id: trial-id,
                subject-id: subject-id,
                data-point: data-point,
                crf-value: crf-value,
                source-value: source-value,
                verifier: tx-sender,
                verification-date: block-height,
                status: initial-status,
                notes: notes
            }
        )
        (var-set verification-counter verification-id)
        (update-trial-stats trial-id u1 u0 u0 u0 u0)
        (ok verification-id)
    )
)

;; Report discrepancy
(define-public (report-discrepancy
    (verification-id uint)
    (severity uint)
    (description (string-utf8 500))
    (root-cause (string-utf8 500))
    (corrective-action (string-utf8 500))
)
    (let
        (
            (discrepancy-id (+ (var-get discrepancy-counter) u1))
            (verification (unwrap! (map-get? verification-records { verification-id: verification-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (or (is-eq severity severity-minor) 
                     (or (is-eq severity severity-major) 
                         (is-eq severity severity-critical))) err-invalid-severity)
        (map-set discrepancy-records
            { discrepancy-id: discrepancy-id }
            {
                verification-id: verification-id,
                severity: severity,
                description: description,
                root-cause: root-cause,
                corrective-action: corrective-action,
                reporter: tx-sender,
                report-date: block-height,
                resolution-date: none,
                resolved: false
            }
        )
        (var-set discrepancy-counter discrepancy-id)
        (map-set verification-records
            { verification-id: verification-id }
            (merge verification { status: status-discrepancy })
        )
        (update-trial-stats (get trial-id verification) u0 u1 u0 u0 u0)
        (ok discrepancy-id)
    )
)

;; Create query
(define-public (create-query
    (verification-id uint)
    (discrepancy-id uint)
    (query-text (string-utf8 500))
)
    (let
        (
            (query-id (+ (var-get query-counter) u1))
            (verification (unwrap! (map-get? verification-records { verification-id: verification-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (map-set query-records
            { query-id: query-id }
            {
                verification-id: verification-id,
                discrepancy-id: discrepancy-id,
                query-text: query-text,
                response-text: none,
                queried-by: tx-sender,
                query-date: block-height,
                response-date: none,
                completed: false
            }
        )
        (var-set query-counter query-id)
        (map-set verification-records
            { verification-id: verification-id }
            (merge verification { status: status-queried })
        )
        (update-trial-stats (get trial-id verification) u0 u0 u1 u0 u0)
        (ok query-id)
    )
)

;; Respond to query
(define-public (respond-to-query
    (query-id uint)
    (response-text (string-utf8 500))
)
    (let
        (
            (query (unwrap! (map-get? query-records { query-id: query-id }) err-not-found))
            (verification (unwrap! (map-get? verification-records { verification-id: (get verification-id query) }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (map-set query-records
            { query-id: query-id }
            (merge query {
                response-text: (some response-text),
                response-date: (some block-height),
                completed: true
            })
        )
        (update-trial-stats (get trial-id verification) u0 u0 u0 u0 u1)
        (ok true)
    )
)

;; Resolve discrepancy
(define-public (resolve-discrepancy (discrepancy-id uint))
    (let
        (
            (discrepancy (unwrap! (map-get? discrepancy-records { discrepancy-id: discrepancy-id }) err-not-found))
            (verification (unwrap! (map-get? verification-records { verification-id: (get verification-id discrepancy) }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (map-set discrepancy-records
            { discrepancy-id: discrepancy-id }
            (merge discrepancy {
                resolution-date: (some block-height),
                resolved: true
            })
        )
        (map-set verification-records
            { verification-id: (get verification-id discrepancy) }
            (merge verification { status: status-resolved })
        )
        (update-trial-stats (get trial-id verification) u0 u0 u0 u1 u0)
        (ok true)
    )
)

;; Update verification status
(define-public (update-verification-status (verification-id uint) (new-status uint))
    (let
        (
            (verification (unwrap! (map-get? verification-records { verification-id: verification-id }) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (or (is-eq new-status status-pending)
                     (or (is-eq new-status status-verified)
                         (or (is-eq new-status status-discrepancy)
                             (or (is-eq new-status status-resolved)
                                 (is-eq new-status status-queried))))) err-invalid-status)
        (ok (map-set verification-records
            { verification-id: verification-id }
            (merge verification { status: new-status })
        ))
    )
)

;; Read-only Functions

;; Get verification record
(define-read-only (get-verification-record (verification-id uint))
    (map-get? verification-records { verification-id: verification-id })
)

;; Get discrepancy record
(define-read-only (get-discrepancy-record (discrepancy-id uint))
    (map-get? discrepancy-records { discrepancy-id: discrepancy-id })
)

;; Get query record
(define-read-only (get-query-record (query-id uint))
    (map-get? query-records { query-id: query-id })
)

;; Get trial statistics
(define-read-only (get-trial-stats (trial-id (string-ascii 64)))
    (map-get? trial-stats { trial-id: trial-id })
)

;; Check if monitor is authorized
(define-read-only (is-monitor-authorized (monitor principal))
    (match (map-get? authorized-monitors { monitor: monitor })
        auth-record (get authorized auth-record)
        false
    )
)

;; Get counters
(define-read-only (get-verification-counter)
    (var-get verification-counter)
)

(define-read-only (get-discrepancy-counter)
    (var-get discrepancy-counter)
)

(define-read-only (get-query-counter)
    (var-get query-counter)
)

;; Private Functions

;; Check authorization
(define-private (is-authorized (caller principal))
    (or (is-eq caller contract-owner)
        (match (map-get? authorized-monitors { monitor: caller })
            auth-record (get authorized auth-record)
            false
        )
    )
)

;; Update trial statistics
(define-private (update-trial-stats
    (trial-id (string-ascii 64))
    (verifications-delta uint)
    (discrepancies-delta uint)
    (queries-delta uint)
    (resolved-delta uint)
    (completed-queries-delta uint)
)
    (let
        (
            (current-stats (default-to
                {
                    total-verifications: u0,
                    total-discrepancies: u0,
                    total-queries: u0,
                    resolved-discrepancies: u0,
                    completed-queries: u0
                }
                (map-get? trial-stats { trial-id: trial-id })
            ))
        )
        (map-set trial-stats
            { trial-id: trial-id }
            {
                total-verifications: (+ (get total-verifications current-stats) verifications-delta),
                total-discrepancies: (+ (get total-discrepancies current-stats) discrepancies-delta),
                total-queries: (+ (get total-queries current-stats) queries-delta),
                resolved-discrepancies: (+ (get resolved-discrepancies current-stats) resolved-delta),
                completed-queries: (+ (get completed-queries current-stats) completed-queries-delta)
            }
        )
    )
)

