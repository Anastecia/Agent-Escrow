# Agent Escrow Smart Contract

A secure, multi-party real estate escrow smart contract built on Stacks blockchain with automated agent commission payouts.

## Overview

This smart contract facilitates trustless real estate transactions between sellers, buyers, and agents. It automates the escrow process, handles commission calculations, and ensures funds are distributed correctly upon transaction completion.

## Features

- **Multi-Party Transactions**: Supports seller, buyer, and agent roles
- **Automated Commission Payouts**: Calculates and distributes agent commissions in basis points
- **Secure Escrow**: Funds held in contract until buyer confirms completion
- **Cancellation Support**: Sellers can cancel before completion; buyers can withdraw after cancellation
- **Self-Deal Prevention**: Prevents conflicts of interest where parties have multiple roles
- **Transparent Events**: Emits events for all major actions for easy tracking

## Contract Details

### Data Structures

#### Escrow Record
```clarity
{
    seller: principal,
    buyer: principal,
    agent: principal,
    sale-price: uint,
    agent-commission-bps: uint,
    status: (string-ascii 16)
}
```

#### Escrow Statuses
- `"AwaitingFunds"` - Initial state, waiting for buyer deposit
- `"FundsSecured"` - Buyer has deposited funds
- `"Closed"` - Transaction completed or cancelled escrow closed
- `"Cancelled"` - Seller cancelled the escrow

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 601 | `ERR_NOT_AUTHORIZED` | Caller not authorized for this action |
| 602 | `ERR_ESCROW_NOT_FOUND` | Escrow ID does not exist |
| 603 | `ERR_INVALID_STATUS` | Invalid escrow status for operation |
| 604 | `ERR_INCORRECT_AMOUNT` | Invalid amount provided |
| 605 | `ERR_FUNDS_NOT_SECURED` | Funds not yet deposited |
| 606 | `ERR_INVALID_COMMISSION` | Commission exceeds 100% (10000 bps) |
| 607 | `ERR_ESCROW_IS_CLOSED` | Cannot modify closed escrow |
| 608 | `ERR_SELF_DEAL` | Self-dealing detected (same party in multiple roles) |
| 609 | `ERR_NO_FUNDS_TO_WITHDRAW` | Insufficient funds in contract for withdrawal |

## Public Functions

### `create-escrow`

Creates a new escrow agreement.

**Parameters:**
- `buyer` (principal): The buyer's Stacks address
- `agent` (principal): The agent's Stacks address
- `price` (uint): Total sale price in microSTX (1 STX = 1,000,000 microSTX)
- `commission-bps` (uint): Agent commission in basis points (250 = 2.5%, max 10000 = 100%)

**Returns:** `(response uint uint)` - Escrow ID on success

**Authorization:** Must be called by seller

**Validations:**
- Seller, buyer, and agent must all be different principals
- Commission must not exceed 10000 basis points (100%)
- Price must be greater than 0

**Example:**
```clarity
;; Create escrow for 100 STX sale with 2.5% commission
(contract-call? .agent-escrow create-escrow 
    'ST1BUYER... 
    'ST1AGENT... 
    u100000000 
    u250)
```

---

### `deposit-funds`

Buyer deposits the full sale price into escrow.

**Parameters:**
- `escrow-id` (uint): The escrow session ID

**Returns:** `(response bool uint)`

**Authorization:** Must be called by buyer

**Requirements:**
- Escrow status must be `"AwaitingFunds"`
- Exact sale price amount must be transferred

**Example:**
```clarity
(contract-call? .agent-escrow deposit-funds u0)
```

---

### `confirm-and-release-funds`

Buyer confirms transaction completion, triggering automatic fund distribution.

**Parameters:**
- `escrow-id` (uint): The escrow session ID

**Returns:** `(response bool uint)`

**Authorization:** Must be called by buyer

**Requirements:**
- Escrow status must be `"FundsSecured"`

**Distribution:**
1. Agent receives commission amount
2. Seller receives remaining balance (sale price - commission)
3. Escrow status updated to `"Closed"`

**Example:**
```clarity
(contract-call? .agent-escrow confirm-and-release-funds u0)
```

---

### `cancel-escrow`

Seller cancels the escrow before completion.

**Parameters:**
- `escrow-id` (uint): The escrow session ID

**Returns:** `(response bool uint)`

**Authorization:** Must be called by seller

**Requirements:**
- Escrow status must not be `"Closed"`

**Note:** If buyer has already deposited funds, they must call `withdraw-from-cancelled-escrow` to retrieve them.

**Example:**
```clarity
(contract-call? .agent-escrow cancel-escrow u0)
```

---

### `withdraw-from-cancelled-escrow`

Buyer withdraws funds from a cancelled escrow.

**Parameters:**
- `escrow-id` (uint): The escrow session ID

**Returns:** `(response bool uint)`

**Authorization:** Must be called by buyer

**Requirements:**
- Escrow status must be `"Cancelled"`
- Contract must hold sufficient funds

**Example:**
```clarity
(contract-call? .agent-escrow withdraw-from-cancelled-escrow u0)
```

## Read-Only Functions

### `get-escrow-details`

Retrieves complete escrow information.

**Parameters:**
- `escrow-id` (uint): The escrow session ID

**Returns:** `(optional escrow-record)`

**Example:**
```clarity
(contract-call? .agent-escrow get-escrow-details u0)
```

---

### `get-contract-balance`

Returns the total STX balance held by the contract.

**Returns:** `uint` - Balance in microSTX

**Example:**
```clarity
(contract-call? .agent-escrow get-contract-balance)
```

---

### `get-next-escrow-id`

Returns the ID that will be assigned to the next escrow.

**Returns:** `(response uint uint)`

**Example:**
```clarity
(contract-call? .agent-escrow get-next-escrow-id)
```

## Usage Flow

### Standard Transaction Flow

```
1. Seller creates escrow
   └─> create-escrow(buyer, agent, price, commission)

2. Buyer deposits funds
   └─> deposit-funds(escrow-id)

3. Transaction completes (inspection, paperwork, etc.)

4. Buyer confirms and releases funds
   └─> confirm-and-release-funds(escrow-id)
   └─> Agent receives commission
   └─> Seller receives net amount
```

### Cancellation Flow

```
1. Seller creates escrow
   └─> create-escrow(buyer, agent, price, commission)

2. Buyer deposits funds
   └─> deposit-funds(escrow-id)

3. Transaction cancelled
   └─> Seller: cancel-escrow(escrow-id)

4. Buyer withdraws deposited funds
   └─> withdraw-from-cancelled-escrow(escrow-id)
```

## Commission Calculation

Commissions are calculated using basis points (bps):

- **1 basis point = 0.01%**
- **100 basis points = 1%**
- **10000 basis points = 100%**

**Formula:**
```
commission_amount = (sale_price × commission_bps) / 10000
seller_net_amount = sale_price - commission_amount
```

**Examples:**

| Sale Price | Commission (bps) | Commission (%) | Agent Gets | Seller Gets |
|------------|------------------|----------------|------------|-------------|
| 100 STX | 250 | 2.5% | 2.5 STX | 97.5 STX |
| 100 STX | 500 | 5% | 5 STX | 95 STX |
| 100 STX | 600 | 6% | 6 STX | 94 STX |
| 50 STX | 300 | 3% | 1.5 STX | 48.5 STX |

## Events

The contract emits events for tracking and indexing:

### `create-escrow`
```clarity
{ 
    type: "create-escrow", 
    id: uint, 
    seller: principal, 
    buyer: principal, 
    agent: principal 
}
```

### `deposit-funds`
```clarity
{ 
    type: "deposit-funds", 
    id: uint, 
    amount: uint 
}
```

### `release-funds`
```clarity
{ 
    type: "release-funds", 
    id: uint, 
    to-seller: uint, 
    to-agent: uint 
}
```

### `cancel-escrow`
```clarity
{ 
    type: "cancel-escrow", 
    id: uint 
}
```

### `withdraw-cancelled`
```clarity
{ 
    type: "withdraw-cancelled", 
    id: uint, 
    amount: uint 
}
```

## Security Features

1. **Role-Based Authorization**: Each function validates the caller's identity
2. **Self-Deal Prevention**: Prevents the same address from being seller, buyer, and agent
3. **Status Validation**: Ensures operations are performed in correct sequence
4. **Exact Amount Matching**: STX transfers will fail if amounts don't match exactly
5. **Balance Verification**: Checks contract balance before withdrawals
6. **Immutable Records**: Escrow details cannot be modified after creation

## Testing

### Prerequisites
- Clarinet 0.31.1 or higher
- Stacks blockchain node (for deployment)

### Running Tests

```bash
# Check contract syntax
clarinet check

# Run unit tests
clarinet test

# Start local development environment
clarinet integrate
```

### Example Test Scenarios

1. **Happy Path Test**: Create → Deposit → Confirm
2. **Cancellation Test**: Create → Deposit → Cancel → Withdraw
3. **Authorization Tests**: Verify only authorized parties can call functions
4. **Edge Cases**: Zero commission, maximum commission, self-deal attempts

## Deployment

### Testnet Deployment
```bash
clarinet deployments generate --testnet
clarinet deployments apply -p <deployment-plan>
```

### Mainnet Deployment
```bash
clarinet deployments generate --mainnet
clarinet deployments apply -p <deployment-plan>
```

## License

This contract is provided as-is for educational and commercial use.

## Contributing

Contributions are welcome! Please ensure:
- Code passes `clarinet check` without errors
- New features include tests
- Documentation is updated

## Changelog

### Version 1.0.0
- Initial release with core escrow functionality
- Multi-party support (seller, buyer, agent)
- Automated commission calculations
- Cancellation and withdrawal support
- Self-deal prevention
- Comprehensive error handling

## Support

For issues, questions, or contributions, please open an issue on the project repository.

---

**Built with ❤️ on Stacks blockchain**