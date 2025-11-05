;; Creator Tip Jar System
;; A decentralized tipping platform for content creators

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-creator (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-creator-exists (err u103))
(define-constant err-creator-not-found (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-withdrawal-failed (err u106))
(define-constant err-invalid-fee (err u107))
(define-constant err-creator-inactive (err u108))

;; Platform fee percentage (basis points: 250 = 2.5%)
(define-data-var platform-fee-bps uint u250)
(define-data-var platform-balance uint u0)
(define-data-var total-tips-processed uint u0)

;; Data structures
(define-map creators
  principal
  {
    username: (string-ascii 50),
    bio: (string-utf8 200),
    total-received: uint,
    tip-count: uint,
    joined-at: uint,
    is-active: bool
  }
)

(define-map creator-balances principal uint)

(define-map tips
  uint
  {
    from: principal,
    to: principal,
    amount: uint,
    message: (optional (string-utf8 280)),
    timestamp: uint
  }
)

(define-data-var tip-nonce uint u0)

;; Public functions

;; Register as a creator
(define-public (register-creator (username (string-ascii 50)) (bio (string-utf8 200)))
  (let ((caller tx-sender))
    (asserts! (is-none (map-get? creators caller)) err-creator-exists)
    (asserts! (> (len username) u0) err-invalid-amount)
    (ok (map-set creators caller {
      username: username,
      bio: bio,
      total-received: u0,
      tip-count: u0,
      joined-at: block-height,
      is-active: true
    }))
  )
)

;; Update creator profile
(define-public (update-profile (bio (string-utf8 200)))
  (let ((caller tx-sender)
        (creator-data (unwrap! (map-get? creators caller) err-creator-not-found)))
    (ok (map-set creators caller
      (merge creator-data { bio: bio })
    ))
  )
)

;; Toggle creator active status
(define-public (toggle-active-status)
  (let ((caller tx-sender)
        (creator-data (unwrap! (map-get? creators caller) err-creator-not-found)))
    (ok (map-set creators caller
      (merge creator-data { is-active: (not (get is-active creator-data)) })
    ))
  )
)

;; Send a tip to a creator
(define-public (send-tip (creator principal) (amount uint) (message (optional (string-utf8 280))))
  (let (
    (creator-data (unwrap! (map-get? creators creator) err-creator-not-found))
    (current-nonce (var-get tip-nonce))
    (fee (calculate-fee amount))
    (net-amount (- amount fee))
    (current-balance (default-to u0 (map-get? creator-balances creator)))
  )
    (asserts! (get is-active creator-data) err-creator-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= amount u10000) err-invalid-amount) ;; Minimum 0.00001 STX
    
    ;; Transfer tip amount from sender to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update creator balance
    (map-set creator-balances creator (+ current-balance net-amount))
    
    ;; Update platform balance
    (var-set platform-balance (+ (var-get platform-balance) fee))
    
    ;; Update creator stats
    (map-set creators creator
      (merge creator-data {
        total-received: (+ (get total-received creator-data) net-amount),
        tip-count: (+ (get tip-count creator-data) u1)
      })
    )
    
    ;; Record tip
    (map-set tips current-nonce {
      from: tx-sender,
      to: creator,
      amount: amount,
      message: message,
      timestamp: block-height
    })
    
    ;; Update nonce and total tips
    (var-set tip-nonce (+ current-nonce u1))
    (var-set total-tips-processed (+ (var-get total-tips-processed) amount))
    
    (ok current-nonce)
  )
)

;; Withdraw creator balance
(define-public (withdraw (amount uint))
  (let (
    (caller tx-sender)
    (creator-data (unwrap! (map-get? creators caller) err-not-creator))
    (current-balance (default-to u0 (map-get? creator-balances caller)))
  )
    (asserts! (>= current-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Update balance
    (map-set creator-balances caller (- current-balance amount))
    
    ;; Transfer from contract to creator
    (match (as-contract (stx-transfer? amount tx-sender caller))
      success (ok true)
      error err-withdrawal-failed
    )
  )
)

;; Withdraw all creator balance
(define-public (withdraw-all)
  (let (
    (caller tx-sender)
    (current-balance (default-to u0 (map-get? creator-balances caller)))
  )
    (asserts! (is-some (map-get? creators caller)) err-not-creator)
    (asserts! (> current-balance u0) err-insufficient-balance)
    
    (withdraw current-balance)
  )
)

;; Admin functions

;; Update platform fee
(define-public (set-platform-fee (new-fee-bps uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee-bps u1000) err-invalid-fee) ;; Max 10%
    (ok (var-set platform-fee-bps new-fee-bps))
  )
)

;; Withdraw platform fees
(define-public (withdraw-platform-fees (amount uint))
  (let ((current-platform-balance (var-get platform-balance)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= current-platform-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    (var-set platform-balance (- current-platform-balance amount))
    
    (match (as-contract (stx-transfer? amount tx-sender contract-owner))
      success (ok true)
      error err-withdrawal-failed
    )
  )
)

;; Read-only functions

;; Get creator info
(define-read-only (get-creator-info (creator principal))
  (map-get? creators creator)
)

;; Get creator balance
(define-read-only (get-creator-balance (creator principal))
  (ok (default-to u0 (map-get? creator-balances creator)))
)

;; Get tip details
(define-read-only (get-tip (tip-id uint))
  (map-get? tips tip-id)
)

;; Get platform fee
(define-read-only (get-platform-fee)
  (ok (var-get platform-fee-bps))
)

;; Get platform balance
(define-read-only (get-platform-balance)
  (ok (var-get platform-balance))
)

;; Get total tips processed
(define-read-only (get-total-tips-processed)
  (ok (var-get total-tips-processed))
)

;; Get current tip nonce
(define-read-only (get-tip-nonce)
  (ok (var-get tip-nonce))
)

;; Calculate fee for a given amount
(define-read-only (calculate-fee (amount uint))
  (/ (* amount (var-get platform-fee-bps)) u10000)
)

;; Calculate net amount after fee
(define-read-only (calculate-net-amount (amount uint))
  (ok (- amount (calculate-fee amount)))
)

;; Check if address is a creator
(define-read-only (is-creator (address principal))
  (ok (is-some (map-get? creators address)))
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)