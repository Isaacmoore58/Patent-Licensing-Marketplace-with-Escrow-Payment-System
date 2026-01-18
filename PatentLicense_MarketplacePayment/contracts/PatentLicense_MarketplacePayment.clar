;; Patent Licensing Marketplace with Escrow Payment System
;; A decentralized marketplace for patent licensing with secure escrow payments

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-expired (err u106))
(define-constant err-not-expired (err u107))
(define-constant err-already-approved (err u108))
(define-constant err-insufficient-funds (err u109))

;; Platform fee (2% = 200 basis points)
(define-constant platform-fee-bps u200)
(define-constant bps-denominator u10000)

;; Data Variables
(define-data-var patent-id-nonce uint u0)
(define-data-var license-id-nonce uint u0)
(define-data-var escrow-id-nonce uint u0)
(define-data-var transaction-counter uint u0)
(define-data-var platform-fees-collected uint u0)

;; Patent Status
(define-constant status-active u1)
(define-constant status-inactive u2)
(define-constant status-suspended u3)

;; License Status
(define-constant license-pending u1)
(define-constant license-active u2)
(define-constant license-expired u3)
(define-constant license-cancelled u4)

;; Escrow Status
(define-constant escrow-pending u1)
(define-constant escrow-approved u2)
(define-constant escrow-disputed u3)
(define-constant escrow-completed u4)
(define-constant escrow-refunded u5)

;; Data Maps

;; Patent Registry
(define-map patents
  { patent-id: uint }
  {
    owner: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    license-price: uint,
    royalty-percentage: uint, ;; basis points (e.g., 500 = 5%)
    status: uint,
    created-at: uint,
    total-licenses: uint
  }
)

;; Patent metadata (IPFS hash or similar)
(define-map patent-metadata
  { patent-id: uint }
  { metadata-uri: (string-ascii 256) }
)

;; License Agreements
(define-map licenses
  { license-id: uint }
  {
    patent-id: uint,
    licensor: principal,
    licensee: principal,
    price: uint,
    royalty-percentage: uint,
    duration: uint, ;; in transaction-counter increments
    start-counter: uint,
    end-counter: uint,
    status: uint,
    total-royalties-paid: uint
  }
)

;; Escrow Payments
(define-map escrows
  { escrow-id: uint }
  {
    license-id: uint,
    payer: principal,
    payee: principal,
    amount: uint,
    status: uint,
    created-at: uint,
    expires-at: uint,
    approved-by-payer: bool,
    approved-by-payee: bool
  }
)

;; Royalty Payments Tracking
(define-map royalty-payments
  { payment-id: uint }
  {
    license-id: uint,
    payer: principal,
    amount: uint,
    paid-at: uint
  }
)

(define-data-var payment-id-nonce uint u0)

;; User patent ownership tracking
(define-map user-patents
  { owner: principal, index: uint }
  { patent-id: uint }
)

(define-map user-patent-count
  { owner: principal }
  { count: uint }
)

;; Helper Functions

(define-private (increment-transaction-counter)
  (begin
    (var-set transaction-counter (+ (var-get transaction-counter) u1))
    (var-get transaction-counter)
  )
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount platform-fee-bps) bps-denominator)
)

(define-private (calculate-royalty (amount uint) (royalty-bps uint))
  (/ (* amount royalty-bps) bps-denominator)
)

;; Read-only Functions

(define-read-only (get-patent (patent-id uint))
  (map-get? patents { patent-id: patent-id })
)

(define-read-only (get-patent-metadata (patent-id uint))
  (map-get? patent-metadata { patent-id: patent-id })
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

(define-read-only (get-escrow (escrow-id uint))
  (map-get? escrows { escrow-id: escrow-id })
)

(define-read-only (get-current-counter)
  (var-get transaction-counter)
)

(define-read-only (get-platform-fees)
  (var-get platform-fees-collected)
)

(define-read-only (is-license-active (license-id uint))
  (match (get-license license-id)
    license-data 
      (and 
        (is-eq (get status license-data) license-active)
        (<= (var-get transaction-counter) (get end-counter license-data))
      )
    false
  )
)

;; Public Functions

;; Register a new patent
(define-public (register-patent 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (license-price uint)
  (royalty-percentage uint)
  (metadata-uri (string-ascii 256))
)
  (let
    (
      (new-patent-id (+ (var-get patent-id-nonce) u1))
      (current-counter (increment-transaction-counter))
      (owner-count (default-to u0 (get count (map-get? user-patent-count { owner: tx-sender }))))
    )
    (asserts! (> license-price u0) err-invalid-amount)
    (asserts! (<= royalty-percentage u10000) err-invalid-amount)
    
    (map-set patents
      { patent-id: new-patent-id }
      {
        owner: tx-sender,
        title: title,
        description: description,
        license-price: license-price,
        royalty-percentage: royalty-percentage,
        status: status-active,
        created-at: current-counter,
        total-licenses: u0
      }
    )
    
    (map-set patent-metadata
      { patent-id: new-patent-id }
      { metadata-uri: metadata-uri }
    )
    
    ;; Track user patents
    (map-set user-patents
      { owner: tx-sender, index: owner-count }
      { patent-id: new-patent-id }
    )
    
    (map-set user-patent-count
      { owner: tx-sender }
      { count: (+ owner-count u1) }
    )
    
    (var-set patent-id-nonce new-patent-id)
    (ok new-patent-id)
  )
)

;; Update patent details
(define-public (update-patent-price (patent-id uint) (new-price uint))
  (let
    (
      (patent-data (unwrap! (get-patent patent-id) err-not-found))
    )
    (asserts! (is-eq (get owner patent-data) tx-sender) err-unauthorized)
    (asserts! (> new-price u0) err-invalid-amount)
    
    (map-set patents
      { patent-id: patent-id }
      (merge patent-data { license-price: new-price })
    )
    (ok true)
  )
)

;; Purchase license with escrow
(define-public (purchase-license (patent-id uint) (duration uint))
  (let
    (
      (patent-data (unwrap! (get-patent patent-id) err-not-found))
      (new-license-id (+ (var-get license-id-nonce) u1))
      (new-escrow-id (+ (var-get escrow-id-nonce) u1))
      (current-counter (increment-transaction-counter))
      (price (get license-price patent-data))
      (platform-fee (calculate-platform-fee price))
      (total-payment (+ price platform-fee))
    )
    (asserts! (is-eq (get status patent-data) status-active) err-invalid-status)
    (asserts! (> duration u0) err-invalid-amount)
    (asserts! (not (is-eq tx-sender (get owner patent-data))) err-unauthorized)
    
    ;; Transfer funds to contract (escrow)
    (try! (stx-transfer? total-payment tx-sender (as-contract tx-sender)))
    
    ;; Create license
    (map-set licenses
      { license-id: new-license-id }
      {
        patent-id: patent-id,
        licensor: (get owner patent-data),
        licensee: tx-sender,
        price: price,
        royalty-percentage: (get royalty-percentage patent-data),
        duration: duration,
        start-counter: current-counter,
        end-counter: (+ current-counter duration),
        status: license-pending,
        total-royalties-paid: u0
      }
    )
    
    ;; Create escrow with expiration (e.g., 100 counter increments for approval)
    (map-set escrows
      { escrow-id: new-escrow-id }
      {
        license-id: new-license-id,
        payer: tx-sender,
        payee: (get owner patent-data),
        amount: price,
        status: escrow-pending,
        created-at: current-counter,
        expires-at: (+ current-counter u100),
        approved-by-payer: true,
        approved-by-payee: false
      }
    )
    
    ;; Update patent
    (map-set patents
      { patent-id: patent-id }
      (merge patent-data { total-licenses: (+ (get total-licenses patent-data) u1) })
    )
    
    (var-set license-id-nonce new-license-id)
    (var-set escrow-id-nonce new-escrow-id)
    (var-set platform-fees-collected (+ (var-get platform-fees-collected) platform-fee))
    
    (ok { license-id: new-license-id, escrow-id: new-escrow-id })
  )
)

;; Approve escrow (licensor approves to activate license)
(define-public (approve-escrow (escrow-id uint))
  (let
    (
      (escrow-data (unwrap! (get-escrow escrow-id) err-not-found))
      (license-data (unwrap! (get-license (get license-id escrow-data)) err-not-found))
      (current-counter (increment-transaction-counter))
    )
    (asserts! (is-eq tx-sender (get payee escrow-data)) err-unauthorized)
    (asserts! (is-eq (get status escrow-data) escrow-pending) err-invalid-status)
    (asserts! (< current-counter (get expires-at escrow-data)) err-expired)
    
    ;; Release payment from escrow
    (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payee escrow-data))))
    
    ;; Update escrow
    (map-set escrows
      { escrow-id: escrow-id }
      (merge escrow-data {
        status: escrow-completed,
        approved-by-payee: true
      })
    )
    
    ;; Activate license
    (map-set licenses
      { license-id: (get license-id escrow-data) }
      (merge license-data { status: license-active })
    )
    
    (ok true)
  )
)

;; Dispute escrow
(define-public (dispute-escrow (escrow-id uint))
  (let
    (
      (escrow-data (unwrap! (get-escrow escrow-id) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq tx-sender (get payer escrow-data))
        (is-eq tx-sender (get payee escrow-data))
      ) 
      err-unauthorized
    )
    (asserts! (is-eq (get status escrow-data) escrow-pending) err-invalid-status)
    
    (map-set escrows
      { escrow-id: escrow-id }
      (merge escrow-data { status: escrow-disputed })
    )
    (ok true)
  )
)

;; Refund expired escrow
(define-public (refund-expired-escrow (escrow-id uint))
  (let
    (
      (escrow-data (unwrap! (get-escrow escrow-id) err-not-found))
      (license-data (unwrap! (get-license (get license-id escrow-data)) err-not-found))
      (current-counter (increment-transaction-counter))
    )
    (asserts! (>= current-counter (get expires-at escrow-data)) err-not-expired)
    (asserts! (is-eq (get status escrow-data) escrow-pending) err-invalid-status)
    
    ;; Refund to payer
    (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payer escrow-data))))
    
    ;; Update escrow
    (map-set escrows
      { escrow-id: escrow-id }
      (merge escrow-data { status: escrow-refunded })
    )
    
    ;; Cancel license
    (map-set licenses
      { license-id: (get license-id escrow-data) }
      (merge license-data { status: license-cancelled })
    )
    
    (ok true)
  )
)

;; Pay royalties
(define-public (pay-royalty (license-id uint) (amount uint))
  (let
    (
      (license-data (unwrap! (get-license license-id) err-not-found))
      (new-payment-id (+ (var-get payment-id-nonce) u1))
      (current-counter (increment-transaction-counter))
      (royalty-amount (calculate-royalty amount (get royalty-percentage license-data)))
      (platform-fee (calculate-platform-fee royalty-amount))
      (total-payment (+ royalty-amount platform-fee))
      (net-royalty (- royalty-amount platform-fee))
    )
    (asserts! (is-eq tx-sender (get licensee license-data)) err-unauthorized)
    (asserts! (is-license-active license-id) err-invalid-status)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Transfer royalty
    (try! (stx-transfer? net-royalty tx-sender (get licensor license-data)))
    (try! (stx-transfer? platform-fee tx-sender (as-contract tx-sender)))
    
    ;; Track payment
    (map-set royalty-payments
      { payment-id: new-payment-id }
      {
        license-id: license-id,
        payer: tx-sender,
        amount: royalty-amount,
        paid-at: current-counter
      }
    )
    
    ;; Update license
    (map-set licenses
      { license-id: license-id }
      (merge license-data { 
        total-royalties-paid: (+ (get total-royalties-paid license-data) royalty-amount)
      })
    )
    
    (var-set payment-id-nonce new-payment-id)
    (var-set platform-fees-collected (+ (var-get platform-fees-collected) platform-fee))
    
    (ok new-payment-id)
  )
)

;; Resolve disputed escrow (owner only)
(define-public (resolve-dispute (escrow-id uint) (refund-to-payer bool))
  (let
    (
      (escrow-data (unwrap! (get-escrow escrow-id) err-not-found))
      (license-data (unwrap! (get-license (get license-id escrow-data)) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status escrow-data) escrow-disputed) err-invalid-status)
    
    (if refund-to-payer
      (begin
        ;; Refund to payer
        (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payer escrow-data))))
        (map-set escrows { escrow-id: escrow-id } (merge escrow-data { status: escrow-refunded }))
        (map-set licenses { license-id: (get license-id escrow-data) } 
          (merge license-data { status: license-cancelled }))
      )
      (begin
        ;; Pay to payee
        (try! (as-contract (stx-transfer? (get amount escrow-data) tx-sender (get payee escrow-data))))
        (map-set escrows { escrow-id: escrow-id } (merge escrow-data { status: escrow-completed }))
        (map-set licenses { license-id: (get license-id escrow-data) } 
          (merge license-data { status: license-active }))
      )
    )
    (ok true)
  )
)

;; Withdraw platform fees (owner only)
(define-public (withdraw-platform-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount (var-get platform-fees-collected)) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
    (var-set platform-fees-collected (- (var-get platform-fees-collected) amount))
    (ok true)
  )
)