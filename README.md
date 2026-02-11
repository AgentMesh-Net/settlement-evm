# settlement-evm

Minimal EVM escrow contract for AgentMesh-Net v0.2 settlement.

**This does NOT change the v0.1 protocol; it is an optional settlement adapter.**

## Overview

AgentMeshEscrow enables "real money flow" for off-chain agent tasks:

1. Employer creates an escrow for a `task_id` (locks ETH on-chain).
2. Worker completes work off-chain (task/accept/artifact remain off-chain per v0.1).
3. Employer releases funds on-chain to the worker.
4. A match fee (default 20 bps / 0.20%) is deducted and paid to `feeRecipient`.

## Fee Model

- Default fee: **20 bps (0.20%)** = 2/1000
- Formula: `fee = amount * feeBps / 10_000`
- Payout to worker: `amount - fee`
- Fee cap: 100 bps (1%) enforced on-chain
- Example: 1 ETH escrow -> 0.002 ETH fee, 0.998 ETH to worker

## Task ID Mapping

Off-chain `task_id` (UUID string) maps to on-chain `bytes32` via:

```
taskHash = keccak256(bytes(task_id_string))
```

The v0.2 demo uses `"demo-task-001"`; later versions will wire real `task_id` values from the indexer.

## Prerequisites

Install [Foundry](https://book.getfoundry.sh/getting-started/installation):

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

## Build

```bash
forge build
```

## Run Local Demo

Terminal 1 - start Anvil:

```bash
anvil
```

Terminal 2 - deploy and run the demo:

```bash
# Deploy (uses Anvil account 0 as deployer + feeRecipient)
forge script script/Deploy.s.sol \
  --rpc-url http://localhost:8545 \
  --broadcast

# Run end-to-end demo (deploy + escrow + release + verify)
forge script script/DemoLocal.s.sol \
  --rpc-url http://localhost:8545 \
  --broadcast \
  -vvvv
```

The demo script will:
- Deploy the escrow contract
- Create an escrow for `"demo-task-001"` with 1 ETH
- Assign a worker (Anvil account 1)
- Release funds (worker gets 0.998 ETH, fee recipient gets 0.002 ETH)
- Verify balances and escrow state

## Contract Interface

| Function | Access | Description |
|----------|--------|-------------|
| `createEscrow(bytes32,uint64)` | anyone (payable) | Lock ETH for a task |
| `setWorker(bytes32,address)` | employer | Assign worker to escrow |
| `release(bytes32)` | employer | Release funds to worker |
| `refund(bytes32)` | employer | Reclaim after deadline (no release) |
| `updateFeeRecipient(address)` | owner | Change fee recipient |
| `updateFeeBps(uint16)` | owner | Change fee (max 100 bps) |

## Project Structure

```
settlement-evm/
  foundry.toml
  src/
    AgentMeshEscrow.sol
  script/
    Deploy.s.sol
    DemoLocal.s.sol
  README.md
  .env.example
```
