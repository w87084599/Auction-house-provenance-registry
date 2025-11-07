;; title: art-provenance-tracker
;; version: 1.0.0
;; summary: Records art and collectibles provenance for auction houses
;; description: Manages certificates of authenticity, ownership history, exhibition records,
;;              condition reports, and stolen art alerts for the global art market

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-params (err u104))
(define-constant err-artwork-stolen (err u105))
(define-constant err-artwork-flagged (err u106))

;; data vars
(define-data-var artwork-id-nonce uint u0)
(define-data-var provenance-record-nonce uint u0)
(define-data-var condition-report-nonce uint u0)
(define-data-var exhibition-record-nonce uint u0)

;; data maps
(define-map artworks
  uint
  {
    title: (string-ascii 256),
    artist: (string-ascii 128),
    creation-year: uint,
    current-owner: principal,
    certificate-hash: (string-ascii 64),
    registration-block: uint,
    is-stolen: bool,
    is-flagged: bool,
    total-transfers: uint
  }
)

(define-map provenance-records
  uint
  {
    artwork-id: uint,
    previous-owner: principal,
    new-owner: principal,
    transfer-block: uint,
    sale-price: (optional uint),
    transfer-type: (string-ascii 32),
    documentation-hash: (string-ascii 64)
  }
)

(define-map condition-reports
  uint
  {
    artwork-id: uint,
    inspector: principal,
    report-block: uint,
    condition-description: (string-ascii 512),
    photo-hash: (string-ascii 64),
    condition-score: uint
  }
)

(define-map exhibition-records
  uint
  {
    artwork-id: uint,
    venue: (string-ascii 256),
    exhibition-start: uint,
    exhibition-end: uint,
    curator: principal,
    documentation-hash: (string-ascii 64)
  }
)

(define-map artwork-provenance-ids
  uint
  (list 200 uint)
)

(define-map artwork-condition-ids
  uint
  (list 50 uint)
)

(define-map artwork-exhibition-ids
  uint
  (list 100 uint)
)

(define-map authorized-registrars principal bool)
(define-map authorized-inspectors principal bool)

;; Authorization functions
(define-public (add-authorized-registrar (registrar principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-registrars registrar true))
  )
)

(define-public (add-authorized-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-inspectors inspector true))
  )
)

;; Core artwork registration
(define-public (register-artwork
  (title (string-ascii 256))
  (artist (string-ascii 128))
  (creation-year uint)
  (certificate-hash (string-ascii 64))
  (origin-documentation (string-ascii 64))
  )
  (let
    (
      (new-id (+ (var-get artwork-id-nonce) u1))
      (is-authorized (default-to false (map-get? authorized-registrars tx-sender)))
    )
    (asserts! (or is-authorized (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (> (len title) u0) err-invalid-params)
    (asserts! (> (len artist) u0) err-invalid-params)
    (asserts! (> creation-year u1800) err-invalid-params)
    
    (map-set artworks new-id {
      title: title,
      artist: artist,
      creation-year: creation-year,
      current-owner: tx-sender,
      certificate-hash: certificate-hash,
      registration-block: stacks-block-height,
      is-stolen: false,
      is-flagged: false,
      total-transfers: u0
    })
    
    (var-set artwork-id-nonce new-id)
    (map-set artwork-provenance-ids new-id (list))
    (map-set artwork-condition-ids new-id (list))
    (map-set artwork-exhibition-ids new-id (list))
    (ok new-id)
  )
)

;; Transfer ownership
(define-public (transfer-ownership
  (artwork-id uint)
  (new-owner principal)
  (sale-price (optional uint))
  (transfer-type (string-ascii 32))
  (documentation-hash (string-ascii 64))
  )
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
      (new-provenance-id (+ (var-get provenance-record-nonce) u1))
      (current-provenance-ids (default-to (list) (map-get? artwork-provenance-ids artwork-id)))
    )
    (asserts! (is-eq tx-sender (get current-owner artwork)) err-unauthorized)
    (asserts! (not (get is-stolen artwork)) err-artwork-stolen)
    (asserts! (not (is-eq tx-sender new-owner)) err-invalid-params)
    
    (map-set provenance-records new-provenance-id {
      artwork-id: artwork-id,
      previous-owner: tx-sender,
      new-owner: new-owner,
      transfer-block: stacks-block-height,
      sale-price: sale-price,
      transfer-type: transfer-type,
      documentation-hash: documentation-hash
    })
    
    (map-set artworks artwork-id
      (merge artwork {
        current-owner: new-owner,
        total-transfers: (+ (get total-transfers artwork) u1)
      })
    )
    
    (map-set artwork-provenance-ids artwork-id
      (unwrap! (as-max-len? (append current-provenance-ids new-provenance-id) u200) err-invalid-params)
    )
    
    (var-set provenance-record-nonce new-provenance-id)
    (ok new-provenance-id)
  )
)

;; Add condition report
(define-public (add-condition-report
  (artwork-id uint)
  (condition-description (string-ascii 512))
  (photo-hash (string-ascii 64))
  (condition-score uint)
  )
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
      (is-authorized (default-to false (map-get? authorized-inspectors tx-sender)))
      (new-report-id (+ (var-get condition-report-nonce) u1))
      (current-report-ids (default-to (list) (map-get? artwork-condition-ids artwork-id)))
    )
    (asserts! (or is-authorized (is-eq tx-sender (get current-owner artwork))) err-unauthorized)
    (asserts! (and (>= condition-score u1) (<= condition-score u100)) err-invalid-params)
    
    (map-set condition-reports new-report-id {
      artwork-id: artwork-id,
      inspector: tx-sender,
      report-block: stacks-block-height,
      condition-description: condition-description,
      photo-hash: photo-hash,
      condition-score: condition-score
    })
    
    (map-set artwork-condition-ids artwork-id
      (unwrap! (as-max-len? (append current-report-ids new-report-id) u50) err-invalid-params)
    )
    
    (var-set condition-report-nonce new-report-id)
    (ok new-report-id)
  )
)

;; Add exhibition record
(define-public (add-exhibition-record
  (artwork-id uint)
  (venue (string-ascii 256))
  (exhibition-start uint)
  (exhibition-end uint)
  (documentation-hash (string-ascii 64))
  )
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
      (new-exhibition-id (+ (var-get exhibition-record-nonce) u1))
      (current-exhibition-ids (default-to (list) (map-get? artwork-exhibition-ids artwork-id)))
    )
    (asserts! (is-eq tx-sender (get current-owner artwork)) err-unauthorized)
    (asserts! (< exhibition-start exhibition-end) err-invalid-params)
    
    (map-set exhibition-records new-exhibition-id {
      artwork-id: artwork-id,
      venue: venue,
      exhibition-start: exhibition-start,
      exhibition-end: exhibition-end,
      curator: tx-sender,
      documentation-hash: documentation-hash
    })
    
    (map-set artwork-exhibition-ids artwork-id
      (unwrap! (as-max-len? (append current-exhibition-ids new-exhibition-id) u100) err-invalid-params)
    )
    
    (var-set exhibition-record-nonce new-exhibition-id)
    (ok new-exhibition-id)
  )
)

;; Flag artwork as stolen
(define-public (flag-artwork-stolen (artwork-id uint))
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set artworks artwork-id (merge artwork { is-stolen: true }))
    (ok true)
  )
)

;; Flag artwork for review
(define-public (flag-artwork-for-review (artwork-id uint))
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set artworks artwork-id (merge artwork { is-flagged: true }))
    (ok true)
  )
)

;; Clear flags
(define-public (clear-artwork-flags (artwork-id uint))
  (let
    (
      (artwork (unwrap! (map-get? artworks artwork-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set artworks artwork-id (merge artwork { is-stolen: false, is-flagged: false }))
    (ok true)
  )
)

;; read only functions
(define-read-only (get-artwork (artwork-id uint))
  (ok (map-get? artworks artwork-id))
)

(define-read-only (get-provenance-record (record-id uint))
  (ok (map-get? provenance-records record-id))
)

(define-read-only (get-condition-report (report-id uint))
  (ok (map-get? condition-reports report-id))
)

(define-read-only (get-exhibition-record (exhibition-id uint))
  (ok (map-get? exhibition-records exhibition-id))
)

(define-read-only (get-artwork-provenance-ids (artwork-id uint))
  (ok (map-get? artwork-provenance-ids artwork-id))
)

(define-read-only (get-artwork-condition-ids (artwork-id uint))
  (ok (map-get? artwork-condition-ids artwork-id))
)

(define-read-only (get-artwork-exhibition-ids (artwork-id uint))
  (ok (map-get? artwork-exhibition-ids artwork-id))
)

(define-read-only (get-total-artworks)
  (ok (var-get artwork-id-nonce))
)

(define-read-only (is-authorized-registrar (address principal))
  (ok (default-to false (map-get? authorized-registrars address)))
)

(define-read-only (is-authorized-inspector (address principal))
  (ok (default-to false (map-get? authorized-inspectors address)))
)

