;; agent-escrow.clar
;; A multi-party real estate escrow with automated agent commission payouts.

(define-constant CONTRACT_OWNER tx-sender)

;; --- Errors
(define-constant ERR_NOT_AUTHORIZED u601)
(define-constant ERR_ESCROW_NOT_FOUND u602)
(define-constant ERR_INVALID_STATUS u603)
(define-constant ERR_INCORRECT_AMOUNT u604)
(define-constant ERR_FUNDS_NOT_SECURED u605)
(define-constant ERR_INVALID_COMMISSION u606)
(define-constant ERR_ESCROW_IS_CLOSED u607)
(define-constant ERR_SELF_DEAL u608)

;; --- Data
(define-data-var next-escrow-id uint u0)

(define-map escrows uint {
    seller: principal,
    buyer: principal,
    agent: principal,
    sale-price: uint,
    agent-commission-bps: uint, ;; Basis points, e.g., 250 for 2.5%
    status: (string-ascii 16) ;; "AwaitingFunds", "FundsSecured", "Closed", "Cancelled"
})

;; --- Escrow Lifecycle Functions ---

;; @desc Seller initiates an escrow agreement.
;; @param buyer: The buyer's principal.
;; @param agent: The agent's principal.
;; @param price: The total sale price in microSTX.
;; @param commission-bps: The agent's commission in basis points (1/100 of a percent). Max 10000.
(define-public (create-escrow (buyer principal) (agent principal) (price uint) (commission-bps uint))
    (let ((escrow-id (var-get next-escrow-id)))
        (asserts! (not (is-eq tx-sender buyer)) (err ERR_SELF_DEAL))
        (asserts! (<= commission-bps u10000) (err ERR_INVALID_COMMISSION))

        (map-set escrows escrow-id {
            seller: tx-sender,
            buyer: buyer,
            agent: agent,
            sale-price: price,
            agent-commission-bps: commission-bps,
            status: "AwaitingFunds"
        })
        (var-set next-escrow-id (+ escrow-id u1))
        (print { type: "create-escrow", id: escrow-id, seller: tx-sender, buyer: buyer, agent: agent })
        (ok escrow-id)
    )
)

;; @desc Buyer deposits the full sale price into escrow.
;; @param escrow-id: The ID of the escrow session.
(define-public (deposit-funds (escrow-id uint))
    (let ((escrow (unwrap! (map-get? escrows escrow-id) (err ERR_ESCROW_NOT_FOUND))))
        (asserts! (is-eq tx-sender (get buyer escrow)) (err ERR_NOT_AUTHORIZED))
        (asserts! (is-eq (get status escrow) "AwaitingFunds") (err ERR_INVALID_STATUS))

        ;; stx-transfer will fail if the amount is not exact, providing the check.
        (try! (stx-transfer? (get sale-price escrow) tx-sender (as-contract tx-sender)))

        (map-set escrows escrow-id (merge escrow { status: "FundsSecured" }))
        (print { type: "deposit-funds", id: escrow-id, amount: (get sale-price escrow) })
        (ok true)
    )
)

;; @desc Buyer confirms completion, releasing funds to seller and agent.
;; @param escrow-id: The ID of the escrow session.
(define-public (confirm-and-release-funds (escrow-id uint))
    (let (
        (escrow (unwrap! (map-get? escrows escrow-id) (err ERR_ESCROW_NOT_FOUND)))
        (seller (get seller escrow))
        (agent (get agent escrow))
        (total-amount (get sale-price escrow))
        (commission-bps (get agent-commission-bps escrow))
    )
        (asserts! (is-eq tx-sender (get buyer escrow)) (err ERR_NOT_AUTHORIZED))
        (asserts! (is-eq (get status escrow) "FundsSecured") (err ERR_FUNDS_NOT_SECURED))

        ;; Calculate commission
        (let (
            (commission-amount (/ (* total-amount commission-bps) u10000))
            (seller-net-amount (- total-amount commission-amount))
        )
            (asserts! (>= seller-net-amount u0) (err ERR_INVALID_COMMISSION))

            ;; Pay Agent
            (if (> commission-amount u0)
                (try! (as-contract (stx-transfer? commission-amount tx-sender agent)))
                true
            )
            ;; Pay Seller
            (try! (as-contract (stx-transfer? seller-net-amount tx-sender seller)))

            (map-set escrows escrow-id (merge escrow { status: "Closed" }))
            (print { type: "release-funds", id: escrow-id, to-seller: seller-net-amount, to-agent: commission-amount })
            (ok true)
        )
    )
)

;; @desc Seller cancels the escrow before funds are released.
;; @param escrow-id: The ID of the escrow session.
(define-public (cancel-escrow (escrow-id uint))
    (let ((escrow (unwrap! (map-get? escrows escrow-id) (err ERR_ESCROW_NOT_FOUND))))
        (asserts! (is-eq tx-sender (get seller escrow)) (err ERR_NOT_AUTHORIZED))
        (asserts! (not (is-eq (get status escrow) "Closed")) (err ERR_ESCROW_IS_CLOSED))

        (map-set escrows escrow-id (merge escrow { status: "Cancelled" }))
        (print { type: "cancel-escrow", id: escrow-id })
        (ok true)
    )
)

;; @desc Buyer withdraws funds after a cancellation.
;; @param escrow-id: The ID of the escrow session.
(define-public (withdraw-from-cancelled-escrow (escrow-id uint))
    (let ((escrow (unwrap! (map-get? escrows escrow-id) (err ERR_ESCROW_NOT_FOUND))))
        (asserts! (is-eq tx-sender (get buyer escrow)) (err ERR_NOT_AUTHORIZED))
        (asserts! (is-eq (get status escrow) "Cancelled") (err ERR_INVALID_STATUS))

        ;; Only allows withdrawal if funds were actually deposited before cancellation
        (if (is-eq (stx-get-balance (as-contract tx-sender)) (get sale-price escrow))
            (try! (as-contract (stx-transfer? (get sale-price escrow) tx-sender (get buyer escrow))))
            (ok false) ;; Funds were not present, nothing to withdraw
        )

        (map-set escrows escrow-id (merge escrow { status: "Closed" })) ;; Close after withdrawal
        (print { type: "withdraw-cancelled", id: escrow-id })
        (ok true)
    )
)

;; --- Read-Only Functions ---
(define-read-only (get-escrow-details (escrow-id uint))
    (map-get? escrows escrow-id)
)

(define-read-only (get-contract-balance)
    (stx-get-balance (as-contract tx-sender))
)

(define-read-only (get-next-escrow-id)
    (ok (var-get next-escrow-id))
)