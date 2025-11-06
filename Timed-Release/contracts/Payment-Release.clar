;; Continuous Payment Streams Protocol Smart Contract
;; A decentralized protocol enabling time-based continuous payment flows on Stacks blockchain
;; Supports progressive fund unlocking for salaries, vesting schedules, subscriptions, and any time-dependent financial arrangements
;; Compatible with native STX and SIP-010 fungible tokens with precise block-based calculation

(use-trait fungible-token-trait .sip-010-trait.sip-010-trait)

;; Error constants for contract operation failures
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-PAYMENT-STREAM-NOT-FOUND (err u101))
(define-constant ERR-STREAM-ALREADY-TERMINATED (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-TIME-RANGE (err u104))
(define-constant ERR-INVALID-DEPOSIT-AMOUNT (err u105))
(define-constant ERR-STREAM-ALREADY-COMPLETED (err u106))
(define-constant ERR-NO-FUNDS-AVAILABLE (err u107))
(define-constant ERR-IDENTICAL-SENDER-RECIPIENT (err u108))
(define-constant ERR-ZERO-AMOUNT-NOT-ALLOWED (err u109))
(define-constant ERR-INVALID-STREAM-IDENTIFIER (err u110))

;; Data structure containing all payment stream parameters and current state
(define-map continuous-payment-streams
  { payment-stream-id: uint }
  {
    fund-sender: principal,
    fund-recipient: principal,
    token-contract: (optional principal),
    stream-start-height: uint,
    stream-end-height: uint,
    total-deposited-amount: uint,
    total-withdrawn-amount: uint,
    is-terminated: bool
  }
)

;; Global counter for generating unique payment stream identifiers
(define-data-var next-stream-identifier uint u1)

;; Helper function returning the smaller of two unsigned integers
(define-private (get-minimum-value (first-value uint) (second-value uint))
  (if (<= first-value second-value) 
    first-value 
    second-value)
)

;; Validates whether a given stream identifier exists in the system
(define-private (is-valid-stream-identifier (payment-stream-id uint))
  (and 
    (> payment-stream-id u0) 
    (< payment-stream-id (var-get next-stream-identifier)))
)

;; Calculates the currently available withdrawal amount for a specific payment stream
;; Uses proportional time-based calculation for active streams
;; Returns full remaining balance for streams past their end block
(define-private (calculate-available-withdrawal (payment-stream-id uint))
  (let (
    (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
    (current-block-height block-height)
    (stream-beginning (get stream-start-height stream-record))
    (stream-ending (get stream-end-height stream-record))
    (full-deposit (get total-deposited-amount stream-record))
    (previous-withdrawals (get total-withdrawn-amount stream-record))
    (stream-terminated (get is-terminated stream-record))
  )
    (if stream-terminated
      ERR-STREAM-ALREADY-TERMINATED
      (if (> current-block-height stream-ending)
        (ok (- full-deposit previous-withdrawals))
        (let (
          (full-stream-duration (- stream-ending stream-beginning))
          (blocks-elapsed (- (get-minimum-value current-block-height stream-ending) stream-beginning))
          (proportional-earned-amount (/ (* full-deposit blocks-elapsed) full-stream-duration))
        )
          (ok (- proportional-earned-amount previous-withdrawals))
        )
      )
    )
  )
)

;; Transfers STX with zero-amount safety check
(define-private (execute-stx-transfer (transfer-amount uint) (destination-address principal))
  (if (> transfer-amount u0)
    (as-contract (stx-transfer? transfer-amount (as-contract tx-sender) destination-address))
    (ok true)
  )
)

;; Initializes a new continuous payment stream using native STX tokens
;; Locks specified STX amount in escrow and establishes time-based release schedule
;; Returns unique identifier for the newly created stream
(define-public (initialize-stx-payment-stream 
  (recipient-address principal) 
  (start-block-height uint) 
  (end-block-height uint) 
  (deposit-amount uint))
  (begin
    (asserts! (not (is-eq tx-sender recipient-address)) ERR-IDENTICAL-SENDER-RECIPIENT)
    (asserts! (> end-block-height start-block-height) ERR-INVALID-TIME-RANGE)
    (asserts! (>= start-block-height block-height) ERR-INVALID-TIME-RANGE)
    (asserts! (> deposit-amount u0) ERR-INVALID-DEPOSIT-AMOUNT)
    
    (asserts! (is-ok (stx-transfer? deposit-amount tx-sender (as-contract tx-sender))) 
              ERR-INSUFFICIENT-BALANCE)
    
    (let ((stream-identifier (var-get next-stream-identifier)))
      (map-set continuous-payment-streams 
        { payment-stream-id: stream-identifier }
        {
          fund-sender: tx-sender,
          fund-recipient: recipient-address,
          token-contract: none,
          stream-start-height: start-block-height,
          stream-end-height: end-block-height,
          total-deposited-amount: deposit-amount,
          total-withdrawn-amount: u0,
          is-terminated: false
        }
      )
      
      (var-set next-stream-identifier (+ stream-identifier u1))
      
      (ok stream-identifier)
    )
  )
)

;; Initializes a new continuous payment stream using SIP-010 compliant fungible tokens
;; Locks specified token amount in escrow and establishes time-based release schedule
;; Returns unique identifier for the newly created stream
(define-public (initialize-token-payment-stream 
  (recipient-address principal) 
  (token-contract <fungible-token-trait>) 
  (start-block-height uint) 
  (end-block-height uint) 
  (deposit-amount uint))
  (begin
    (asserts! (not (is-eq tx-sender recipient-address)) ERR-IDENTICAL-SENDER-RECIPIENT)
    (asserts! (> end-block-height start-block-height) ERR-INVALID-TIME-RANGE)
    (asserts! (>= start-block-height block-height) ERR-INVALID-TIME-RANGE)
    (asserts! (> deposit-amount u0) ERR-INVALID-DEPOSIT-AMOUNT)
    
    (asserts! (is-ok (contract-call? token-contract transfer 
                                    deposit-amount 
                                    tx-sender 
                                    (as-contract tx-sender) 
                                    none)) 
              ERR-INSUFFICIENT-BALANCE)
    
    (let ((stream-identifier (var-get next-stream-identifier))
          (token-principal (contract-of token-contract)))
      (map-set continuous-payment-streams 
        { payment-stream-id: stream-identifier }
        {
          fund-sender: tx-sender,
          fund-recipient: recipient-address,
          token-contract: (some token-principal),
          stream-start-height: start-block-height,
          stream-end-height: end-block-height,
          total-deposited-amount: deposit-amount,
          total-withdrawn-amount: u0,
          is-terminated: false
        }
      )
      
      (var-set next-stream-identifier (+ stream-identifier u1))
      
      (ok stream-identifier)
    )
  )
)

;; Processes withdrawal of earned STX from an active payment stream
;; Calculates available balance based on elapsed time and transfers to recipient
;; Updates stream record with new withdrawal total
(define-public (process-stx-withdrawal (payment-stream-id uint))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (let (
      (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
    )
      (asserts! (is-eq tx-sender (get fund-recipient stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (not (get is-terminated stream-record)) ERR-STREAM-ALREADY-TERMINATED)
      (asserts! (is-none (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      
      (let ((withdrawal-calculation (calculate-available-withdrawal payment-stream-id)))
        (if (is-ok withdrawal-calculation)
          (let ((available-funds (unwrap-panic withdrawal-calculation)))
            (asserts! (> available-funds u0) ERR-NO-FUNDS-AVAILABLE)
            
            (asserts! (is-ok (execute-stx-transfer available-funds (get fund-recipient stream-record))) 
                     ERR-INSUFFICIENT-BALANCE)
            
            (map-set continuous-payment-streams
              { payment-stream-id: payment-stream-id }
              (merge stream-record { total-withdrawn-amount: (+ (get total-withdrawn-amount stream-record) available-funds) })
            )
            
            (ok available-funds)
          )
          withdrawal-calculation
        )
      )
    )
  )
)

;; Processes withdrawal of earned tokens from an active payment stream
;; Calculates available balance based on elapsed time and transfers to recipient
;; Updates stream record with new withdrawal total
(define-public (process-token-withdrawal (payment-stream-id uint) (token-contract <fungible-token-trait>))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (let (
      (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
      (provided-token-principal (contract-of token-contract))
    )
      (asserts! (is-eq tx-sender (get fund-recipient stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (not (get is-terminated stream-record)) ERR-STREAM-ALREADY-TERMINATED)
      
      (asserts! (is-some (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (is-eq (some provided-token-principal) (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      
      (let ((withdrawal-calculation (calculate-available-withdrawal payment-stream-id)))
        (if (is-ok withdrawal-calculation)
          (let ((available-funds (unwrap-panic withdrawal-calculation)))
            (asserts! (> available-funds u0) ERR-NO-FUNDS-AVAILABLE)
            
            (asserts! (is-ok (as-contract (contract-call? token-contract transfer 
                                                        available-funds 
                                                        (as-contract tx-sender) 
                                                        (get fund-recipient stream-record)
                                                        none))) 
                     ERR-INSUFFICIENT-BALANCE)
            
            (map-set continuous-payment-streams
              { payment-stream-id: payment-stream-id }
              (merge stream-record { total-withdrawn-amount: (+ (get total-withdrawn-amount stream-record) available-funds) })
            )
            
            (ok available-funds)
          )
          withdrawal-calculation
        )
      )
    )
  )
)

;; Terminates an active STX payment stream and distributes remaining funds
;; Transfers earned portion to recipient and refunds unearned portion to sender
;; Marks stream as terminated to prevent future withdrawals
(define-public (terminate-stx-payment-stream (payment-stream-id uint))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (let (
      (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
      (current-block-height block-height)
    )
      (asserts! (is-eq tx-sender (get fund-sender stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (not (get is-terminated stream-record)) ERR-STREAM-ALREADY-TERMINATED)
      (asserts! (is-none (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      
      (let (
        (stream-beginning (get stream-start-height stream-record))
        (stream-ending (get stream-end-height stream-record))
        (full-deposit (get total-deposited-amount stream-record))
        (already-withdrawn (get total-withdrawn-amount stream-record))
        (recipient-principal (get fund-recipient stream-record))
        (sender-principal (get fund-sender stream-record))
        (complete-duration (- stream-ending stream-beginning))
        (elapsed-duration (- (get-minimum-value current-block-height stream-ending) stream-beginning))
        (total-earned-amount (/ (* full-deposit elapsed-duration) complete-duration))
        (remaining-recipient-balance (- total-earned-amount already-withdrawn))
        (sender-refund-amount (- full-deposit total-earned-amount))
      )
        (if (> remaining-recipient-balance u0)
          (asserts! (is-ok (execute-stx-transfer remaining-recipient-balance recipient-principal)) 
                   ERR-INSUFFICIENT-BALANCE)
          true
        )
        
        (if (> sender-refund-amount u0)
          (asserts! (is-ok (execute-stx-transfer sender-refund-amount sender-principal)) 
                   ERR-INSUFFICIENT-BALANCE)
          true
        )
        
        (map-set continuous-payment-streams
          { payment-stream-id: payment-stream-id }
          (merge stream-record { 
            is-terminated: true,
            total-withdrawn-amount: (+ already-withdrawn remaining-recipient-balance)
          })
        )
        
        (ok true)
      )
    )
  )
)

;; Terminates an active token payment stream and distributes remaining funds
;; Transfers earned portion to recipient and refunds unearned portion to sender
;; Marks stream as terminated to prevent future withdrawals
(define-public (terminate-token-payment-stream (payment-stream-id uint) (token-contract <fungible-token-trait>))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (let (
      (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
      (current-block-height block-height)
      (provided-token-principal (contract-of token-contract))
    )
      (asserts! (is-eq tx-sender (get fund-sender stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (not (get is-terminated stream-record)) ERR-STREAM-ALREADY-TERMINATED)
      
      (asserts! (is-some (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      (asserts! (is-eq (some provided-token-principal) (get token-contract stream-record)) ERR-UNAUTHORIZED-ACCESS)
      
      (let (
        (stream-beginning (get stream-start-height stream-record))
        (stream-ending (get stream-end-height stream-record))
        (full-deposit (get total-deposited-amount stream-record))
        (already-withdrawn (get total-withdrawn-amount stream-record))
        (recipient-principal (get fund-recipient stream-record))
        (sender-principal (get fund-sender stream-record))
        (complete-duration (- stream-ending stream-beginning))
        (elapsed-duration (- (get-minimum-value current-block-height stream-ending) stream-beginning))
        (total-earned-amount (/ (* full-deposit elapsed-duration) complete-duration))
        (remaining-recipient-balance (- total-earned-amount already-withdrawn))
        (sender-refund-amount (- full-deposit total-earned-amount))
      )
        (if (> remaining-recipient-balance u0)
          (asserts! (is-ok (as-contract (contract-call? token-contract transfer 
                                                      remaining-recipient-balance 
                                                      (as-contract tx-sender) 
                                                      recipient-principal
                                                      none))) 
                   ERR-INSUFFICIENT-BALANCE)
          true
        )
        
        (if (> sender-refund-amount u0)
          (asserts! (is-ok (as-contract (contract-call? token-contract transfer 
                                                       sender-refund-amount 
                                                       (as-contract tx-sender) 
                                                       sender-principal
                                                       none))) 
                   ERR-INSUFFICIENT-BALANCE)
          true
        )
        
        (map-set continuous-payment-streams
          { payment-stream-id: payment-stream-id }
          (merge stream-record { 
            is-terminated: true,
            total-withdrawn-amount: (+ already-withdrawn remaining-recipient-balance)
          })
        )
        
        (ok true)
      )
    )
  )
)

;; Retrieves complete information for a specific payment stream
;; Returns all stream parameters including parties, amounts, timing, and status
(define-read-only (fetch-stream-information (payment-stream-id uint))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (match (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id })
      stream-data (ok stream-data)
      ERR-PAYMENT-STREAM-NOT-FOUND)
  )
)

;; Computes the current withdrawable balance for a specified payment stream
;; Returns amount available based on time progression since stream initialization
(define-read-only (fetch-available-balance (payment-stream-id uint))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (calculate-available-withdrawal payment-stream-id)
  )
)

;; Determines the current operational status of a payment stream
;; Returns one of: "terminated", "completed", "completed-with-balance", or "active"
(define-read-only (fetch-stream-status (payment-stream-id uint))
  (begin
    (asserts! (is-valid-stream-identifier payment-stream-id) ERR-INVALID-STREAM-IDENTIFIER)
    
    (let (
      (stream-record (unwrap! (map-get? continuous-payment-streams { payment-stream-id: payment-stream-id }) ERR-PAYMENT-STREAM-NOT-FOUND))
      (current-block-height block-height)
    )
      (if (get is-terminated stream-record)
        (ok "terminated")
        (if (>= current-block-height (get stream-end-height stream-record))
          (if (is-eq (get total-withdrawn-amount stream-record) (get total-deposited-amount stream-record))
            (ok "completed")
            (ok "completed-with-balance")
          )
          (ok "active")
        )
      )
    )
  )
)