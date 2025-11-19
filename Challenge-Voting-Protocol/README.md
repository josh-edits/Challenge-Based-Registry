# Decentralized Token-Curated Registry with Commit-Reveal Voting

A community-governed registry smart contract that enables token holders to curate entries through economic challenges and commit-reveal voting mechanisms, ensuring fair governance and preventing vote manipulation.

## Overview

This Clarity smart contract implements a token-curated registry (TCR) where participants can submit entries, challenge existing entries, and vote on disputes using a commit-reveal voting scheme. The system uses economic incentives to maintain registry quality, with voters staking tokens on their decisions and earning rewards for correct votes.

## Core Features

### Registry Management
- Submit new entries with economic stake
- Track entry status (pending, accepted, disputed, removed)
- Content integrity verification using cryptographic hashes
- Minimum stake requirements for quality control

### Dispute Resolution
- Challenge existing entries through economic disputes
- Two-phase voting process (commit and reveal)
- Token-weighted voting mechanism
- Automatic finalization and reward distribution

### Commit-Reveal Voting
- Commit phase: Voters submit hashed votes with token stakes
- Reveal phase: Voters reveal actual votes with salt verification
- Prevents front-running and vote manipulation
- Ensures voter anonymity during commit phase

### Economic Incentives
- Stake-based entry submissions
- Reward pools aggregated from entry stakes and dispute stakes
- Proportional reward distribution to winning voters
- Token reclamation for unrevealed votes

## Constants

### Error Codes
- `ERR-UNAUTHORIZED` (u100): Unauthorized action attempted
- `ERR-ENTRY-EXISTS` (u101): Entry already exists
- `ERR-ENTRY-NOT-FOUND` (u102): Entry not found
- `ERR-INSUFFICIENT-FUNDS` (u103): Insufficient token balance
- `ERR-INVALID-AMOUNT` (u104): Invalid stake amount
- `ERR-VOTING-ENDED` (u105): Voting period has ended
- `ERR-VOTING-ACTIVE` (u106): Voting still in progress
- `ERR-DUPLICATE-VOTE` (u107): Duplicate vote detected
- `ERR-INVALID-VOTE-CHOICE` (u108): Invalid vote selection
- `ERR-REVEAL-NOT-STARTED` (u109): Reveal phase not yet active
- `ERR-COMMIT-WINDOW-CLOSED` (u110): Commit window has closed
- `ERR-REVEAL-MISMATCH` (u111): Revealed vote does not match commitment
- `ERR-VOTE-ALREADY-REVEALED` (u112): Vote already revealed
- `ERR-NO-ACTIVE-CHALLENGE` (u113): No active challenge found
- `ERR-INVALID-ENTRY-STATE` (u114): Entry in invalid state
- `ERR-INVALID-PARAMETER` (u115): Invalid parameter provided

### System Parameters
- `minimum-stake`: u1000000 (minimum tokens required for entry submission)
- `dispute-duration`: u144 blocks (total dispute duration)
- `vote-commit-window`: u72 blocks (commit phase duration)
- `vote-reveal-window`: u72 blocks (reveal phase duration)

### Entry Status Values
- `entry-status-pending` (u0): Entry awaiting acceptance
- `entry-status-accepted` (u1): Entry accepted into registry
- `entry-status-disputed` (u2): Entry under dispute
- `entry-status-removed` (u3): Entry removed from registry

### Vote Choices
- `vote-choice-approve` (u1): Vote to approve entry
- `vote-choice-reject` (u2): Vote to reject entry

## Data Structures

### Registry Entries
Stores information about submitted registry entries.

```clarity
{
  submitter: principal,
  content-hash: (buff 32),
  stake-amount: uint,
  submission-height: uint,
  current-status: uint,
  is-approved: bool
}
```

### Active Disputes
Tracks ongoing disputes and voting processes.

```clarity
{
  entry-identifier: uint,
  initiator: principal,
  total-reward-pool: uint,
  commit-deadline-height: uint,
  reveal-deadline-height: uint,
  approval-votes: uint,
  rejection-votes: uint,
  is-finalized: bool
}
```

### Vote Commitments
Records committed votes during the commit phase.

```clarity
{
  commitment-hash: (buff 32),
  token-amount: uint,
  has-revealed: bool
}
```

### Vote Revelations
Stores revealed vote information after the reveal phase.

```clarity
{
  vote-selection: uint,
  vote-salt: uint,
  token-amount: uint
}
```

### Participant Balances
Manages token balances for all participants.

```clarity
{
  token-balance: uint
}
```

## Public Functions

### setup-account-balance
Initialize or update account token balance.

```clarity
(setup-account-balance (initial-amount uint))
```

**Parameters:**
- `initial-amount`: Token amount to set (maximum 10,000,000,000)

**Returns:** `(ok true)` on success

**Validations:**
- Amount must be valid and within maximum limit

### submit-registry-entry
Submit a new entry to the registry with stake.

```clarity
(submit-registry-entry (content-hash (buff 32)) (stake-amount uint))
```

**Parameters:**
- `content-hash`: SHA256 hash of entry content
- `stake-amount`: Token stake (minimum 1,000,000)

**Returns:** `(ok entry-id)` with new entry identifier

**Validations:**
- Content hash must be valid
- Stake amount must meet minimum requirement
- Sufficient token balance required

### initiate-dispute
Challenge an existing registry entry.

```clarity
(initiate-dispute (entry-id uint) (stake-amount uint))
```

**Parameters:**
- `entry-id`: Identifier of entry to dispute
- `stake-amount`: Token stake for dispute (minimum 1,000,000)

**Returns:** `(ok dispute-id)` with new dispute identifier

**Validations:**
- Entry must exist and be in disputable state
- Stake amount must meet minimum requirement
- Sufficient token balance required

### submit-vote-commitment
Submit a hashed vote commitment during the commit phase.

```clarity
(submit-vote-commitment (dispute-id uint) (commitment-hash (buff 32)) (token-amount uint))
```

**Parameters:**
- `dispute-id`: Identifier of dispute
- `commitment-hash`: Hash of vote (generated using keccak256)
- `token-amount`: Token stake for vote

**Returns:** `(ok true)` on success

**Validations:**
- Commit window must be active
- No duplicate votes allowed
- Sufficient token balance required

**Hash Generation:**
```clarity
keccak256(concat(concat(vote-selection, random-salt), voter-address))
```

### reveal-committed-vote
Reveal previously committed vote during the reveal phase.

```clarity
(reveal-committed-vote (dispute-id uint) (vote-selection uint) (random-salt uint))
```

**Parameters:**
- `dispute-id`: Identifier of dispute
- `vote-selection`: Vote choice (u1 for approve, u2 for reject)
- `random-salt`: Random salt used in commitment

**Returns:** `(ok true)` on success

**Validations:**
- Reveal window must be active
- Vote must not be already revealed
- Revealed hash must match commitment

### finalize-dispute
Complete dispute resolution and distribute rewards.

```clarity
(finalize-dispute (dispute-id uint))
```

**Parameters:**
- `dispute-id`: Identifier of dispute to finalize

**Returns:** `(ok dispute-result)` indicating if dispute succeeded

**Process:**
- Compares approval votes vs rejection votes
- Updates entry status based on outcome
- Returns stakes to appropriate parties

### collect-voting-reward
Claim voting rewards for winning votes.

```clarity
(collect-voting-reward (dispute-id uint))
```

**Parameters:**
- `dispute-id`: Identifier of finalized dispute

**Returns:** `(ok reward-amount)` with calculated reward

**Validations:**
- Dispute must be finalized
- Caller must have voted on winning side
- Reward must be greater than zero

**Reward Calculation:**
```
reward = (voter-stake * total-reward-pool) / total-winning-stake
```

### reclaim-uncommitted-tokens
Reclaim tokens from unrevealed votes after dispute finalization.

```clarity
(reclaim-uncommitted-tokens (dispute-id uint))
```

**Parameters:**
- `dispute-id`: Identifier of finalized dispute

**Returns:** `(ok reclaimed-amount)` with token amount

**Validations:**
- Dispute must be finalized
- Vote must not have been revealed

## Read-Only Functions

### fetch-account-balance
Query token balance for any account.

```clarity
(fetch-account-balance (account principal))
```

**Returns:** Token balance as uint

### fetch-entry-details
Retrieve complete entry information.

```clarity
(fetch-entry-details (entry-id uint))
```

**Returns:** Entry data structure or none

### fetch-dispute-details
Retrieve complete dispute information.

```clarity
(fetch-dispute-details (dispute-id uint))
```

**Returns:** Dispute data structure or none

### check-entry-approved
Check if an entry is approved.

```clarity
(check-entry-approved (entry-id uint))
```

**Returns:** Boolean indicating approval status

### fetch-vote-commitment
Retrieve vote commitment information.

```clarity
(fetch-vote-commitment (dispute-id uint) (participant principal))
```

**Returns:** Commitment data structure or none

### fetch-vote-revelation
Retrieve revealed vote information.

```clarity
(fetch-vote-revelation (dispute-id uint) (participant principal))
```

**Returns:** Revelation data structure or none

### get-total-entries
Get total number of registry entries.

```clarity
(get-total-entries)
```

**Returns:** Total entry count as uint

### get-total-disputes
Get total number of disputes.

```clarity
(get-total-disputes)
```

**Returns:** Total dispute count as uint

### fetch-registry-parameters
Retrieve all registry configuration parameters.

```clarity
(fetch-registry-parameters)
```

**Returns:** Object containing all system parameters