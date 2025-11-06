# Continuous Payment Streams Protocol Contract

A decentralized protocol for time-based continuous payment flows on the Stacks blockchain. This smart contract enables progressive fund unlocking for salaries, vesting schedules, subscriptions, and any time-dependent financial arrangements.

## Overview

The Continuous Payment Streams Protocol allows users to create payment streams that release funds gradually over time based on block height progression. The protocol supports both native STX tokens and SIP-010 compliant fungible tokens, providing flexible options for various use cases.

## Key Features

- **Time-Based Fund Release**: Funds are released proportionally based on elapsed time (measured in blocks)
- **Dual Token Support**: Compatible with native STX and any SIP-010 fungible token
- **Precise Calculations**: Block-based calculations ensure accurate fund distribution
- **Flexible Termination**: Stream creators can terminate streams early with automatic fund distribution
- **Secure Escrow**: Funds are held securely in the contract until withdrawal or termination

## Use Cases

- Employee salary streaming
- Token vesting schedules
- Subscription-based payments
- Rental or lease agreements
- Freelancer milestone payments
- Investment vesting periods

## Core Functions

### Creating Payment Streams

#### Initialize STX Payment Stream

```clarity
(initialize-stx-payment-stream recipient-address start-block-height end-block-height deposit-amount)
```

Creates a new payment stream using native STX tokens.

**Parameters:**
- `recipient-address`: Principal who will receive the streamed funds
- `start-block-height`: Block height when streaming begins
- `end-block-height`: Block height when streaming completes
- `deposit-amount`: Total STX amount to be streamed (in microSTX)

**Returns:** Unique stream identifier (uint)

#### Initialize Token Payment Stream

```clarity
(initialize-token-payment-stream recipient-address token-contract start-block-height end-block-height deposit-amount)
```

Creates a new payment stream using SIP-010 fungible tokens.

**Parameters:**
- `recipient-address`: Principal who will receive the streamed funds
- `token-contract`: SIP-010 compliant token contract
- `start-block-height`: Block height when streaming begins
- `end-block-height`: Block height when streaming completes
- `deposit-amount`: Total token amount to be streamed

**Returns:** Unique stream identifier (uint)

### Withdrawing Funds

#### Process STX Withdrawal

```clarity
(process-stx-withdrawal payment-stream-id)
```

Allows the recipient to withdraw earned STX from an active stream.

**Parameters:**
- `payment-stream-id`: Unique identifier of the payment stream

**Returns:** Amount withdrawn (uint)

#### Process Token Withdrawal

```clarity
(process-token-withdrawal payment-stream-id token-contract)
```

Allows the recipient to withdraw earned tokens from an active stream.

**Parameters:**
- `payment-stream-id`: Unique identifier of the payment stream
- `token-contract`: SIP-010 token contract (must match stream's token)

**Returns:** Amount withdrawn (uint)

### Terminating Streams

#### Terminate STX Payment Stream

```clarity
(terminate-stx-payment-stream payment-stream-id)
```

Allows the stream creator to terminate an active STX stream early. Automatically distributes earned funds to recipient and refunds unearned portion to sender.

**Parameters:**
- `payment-stream-id`: Unique identifier of the payment stream

**Returns:** Success boolean

#### Terminate Token Payment Stream

```clarity
(terminate-token-payment-stream payment-stream-id token-contract)
```

Allows the stream creator to terminate an active token stream early. Automatically distributes earned funds to recipient and refunds unearned portion to sender.

**Parameters:**
- `payment-stream-id`: Unique identifier of the payment stream
- `token-contract`: SIP-010 token contract (must match stream's token)

**Returns:** Success boolean

### Read-Only Functions

#### Fetch Stream Information

```clarity
(fetch-stream-information payment-stream-id)
```

Retrieves complete details about a payment stream.

**Returns:** Stream record containing:
- `fund-sender`: Stream creator's principal
- `fund-recipient`: Stream recipient's principal
- `token-contract`: Token contract (optional, none for STX)
- `stream-start-height`: Starting block height
- `stream-end-height`: Ending block height
- `total-deposited-amount`: Total deposited funds
- `total-withdrawn-amount`: Total withdrawn funds
- `is-terminated`: Termination status

#### Fetch Available Balance

```clarity
(fetch-available-balance payment-stream-id)
```

Calculates the current withdrawable amount for a stream.

**Returns:** Available balance (uint)

#### Fetch Stream Status

```clarity
(fetch-stream-status payment-stream-id)
```

Determines the current operational status of a stream.

**Returns:** One of the following strings:
- `"active"`: Stream is currently running
- `"completed"`: Stream ended and all funds withdrawn
- `"completed-with-balance"`: Stream ended but funds remain
- `"terminated"`: Stream was terminated early

## How It Works

### Fund Calculation

The protocol calculates available funds using a proportional time-based formula:

```
available_amount = (total_deposit × blocks_elapsed) ÷ total_duration - already_withdrawn
```

Where:
- `blocks_elapsed` = min(current_block, end_block) - start_block
- `total_duration` = end_block - start_block

### Stream Lifecycle

1. **Creation**: Sender deposits funds and specifies recipient, timeframe, and amount
2. **Active Period**: Recipient can withdraw earned funds at any time during the stream
3. **Completion**: After end block, recipient can withdraw remaining balance
4. **Termination** (optional): Sender can terminate early, triggering automatic distribution

### Security Features

- Sender and recipient cannot be the same address
- Only recipients can withdraw funds
- Only senders can terminate streams
- Zero-amount deposits are rejected
- Invalid time ranges are rejected
- Terminated streams cannot be modified

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-UNAUTHORIZED-ACCESS | Caller lacks permission for this action |
| u101 | ERR-PAYMENT-STREAM-NOT-FOUND | Stream ID does not exist |
| u102 | ERR-STREAM-ALREADY-TERMINATED | Stream has already been terminated |
| u103 | ERR-INSUFFICIENT-BALANCE | Insufficient funds for operation |
| u104 | ERR-INVALID-TIME-RANGE | Invalid start or end block height |
| u105 | ERR-INVALID-DEPOSIT-AMOUNT | Deposit amount is invalid or zero |
| u106 | ERR-STREAM-ALREADY-COMPLETED | Stream has reached completion |
| u107 | ERR-NO-FUNDS-AVAILABLE | No funds available for withdrawal |
| u108 | ERR-IDENTICAL-SENDER-RECIPIENT | Sender and recipient cannot be same |
| u109 | ERR-ZERO-AMOUNT-NOT-ALLOWED | Zero amounts are not permitted |
| u110 | ERR-INVALID-STREAM-IDENTIFIER | Stream identifier is invalid |

## Requirements

- Stacks blockchain
- Clarity smart contract language
- SIP-010 trait for token streams (included as `sip-010-trait.clar`)

## Example Usage

### Creating a 30-Day STX Salary Stream

```clarity
;; Stream 30,000 STX over approximately 30 days (4,320 blocks at 10 min/block)
;; Assuming current block is 100,000
(contract-call? .payment-streams initialize-stx-payment-stream
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; Employee address
  u100000  ;; Start immediately
  u104320  ;; End in ~30 days
  u30000000000  ;; 30,000 STX (in microSTX)
)
```

### Withdrawing Earned Funds

```clarity
;; Recipient withdraws available funds
(contract-call? .payment-streams process-stx-withdrawal u1)
```

### Checking Stream Status

```clarity
;; View current stream details
(contract-call? .payment-streams fetch-stream-information u1)

;; Check available balance
(contract-call? .payment-streams fetch-available-balance u1)

;; Get stream status
(contract-call? .payment-streams fetch-stream-status u1)
```

## Best Practices

1. **Timing**: Set start block at or after current block height
2. **Duration**: Ensure sufficient duration for intended use case
3. **Amounts**: Consider token decimals when setting deposit amounts
4. **Monitoring**: Recipients should regularly check available balance
5. **Withdrawal Strategy**: Recipients can withdraw at any frequency during active period

## Limitations

- Calculation precision depends on total stream duration
- Very short streams may have rounding effects
- Block time variations affect real-world timing
- Once created, stream parameters cannot be modified

## Security Considerations

- All funds are held in contract escrow
- Only authorized parties can perform sensitive operations
- Termination distributes funds atomically
- Contract uses proven Clarity patterns for safety