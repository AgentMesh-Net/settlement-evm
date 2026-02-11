// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {AgentMeshEscrow} from "../src/AgentMeshEscrow.sol";

/// @notice End-to-end demo against local Anvil.
///         Anvil account 0 = employer, account 1 = worker.
contract DemoLocal is Script {
    // Anvil default accounts
    uint256 constant EMPLOYER_KEY = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 constant WORKER_KEY   = 0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;

    function run() external {
        address employer = vm.addr(EMPLOYER_KEY);
        address worker   = vm.addr(WORKER_KEY);

        console.log("=== AgentMesh Escrow Demo ===");
        console.log("Employer:", employer);
        console.log("Worker:  ", worker);

        // ── 1. Deploy ───────────────────────────────────────────────────
        vm.startBroadcast(EMPLOYER_KEY);
        AgentMeshEscrow escrow = new AgentMeshEscrow(employer, 20);
        vm.stopBroadcast();
        console.log("Escrow deployed at:", address(escrow));

        // ── 2. Create escrow ────────────────────────────────────────────
        bytes32 taskHash = keccak256(bytes("demo-task-001"));
        uint64 deadline  = uint64(block.timestamp + 3600);
        uint256 escrowAmount = 1 ether;

        console.log("Task ID:   demo-task-001");
        console.log("Task hash:");
        console.logBytes32(taskHash);

        vm.startBroadcast(EMPLOYER_KEY);
        escrow.createEscrow{value: escrowAmount}(taskHash, deadline);
        vm.stopBroadcast();
        console.log("Escrow created: 1 ETH locked");

        // ── 3. Set worker ───────────────────────────────────────────────
        vm.startBroadcast(EMPLOYER_KEY);
        escrow.setWorker(taskHash, worker);
        vm.stopBroadcast();
        console.log("Worker assigned");

        uint256 workerBalBeforeRelease = worker.balance;

        // ── 4. Release ──────────────────────────────────────────────────
        vm.startBroadcast(EMPLOYER_KEY);
        escrow.release(taskHash);
        vm.stopBroadcast();

        // ── 5. Verify ──────────────────────────────────────────────────
        uint256 expectedFee    = escrowAmount * 20 / 10_000; // 0.002 ether
        uint256 expectedPayout = escrowAmount - expectedFee; // 0.998 ether

        uint256 workerGain = worker.balance - workerBalBeforeRelease;
        // Employer is also feeRecipient, so they get fee back minus gas
        // We check worker gain precisely since worker didn't spend gas
        console.log("");
        console.log("=== Results ===");
        console.log("Expected fee (wei):   ", expectedFee);
        console.log("Expected payout (wei):", expectedPayout);
        console.log("Worker gained (wei):  ", workerGain);

        require(workerGain == expectedPayout, "worker payout mismatch");
        console.log("Worker payout verified: 0.998 ETH");

        // Verify escrow state
        (,, uint256 amt,, bool released, bool refunded) = escrow.escrows(taskHash);
        require(released, "not released");
        require(!refunded, "refunded?!");
        require(amt == escrowAmount, "amount mismatch");
        console.log("Escrow state verified: released=true");

        console.log("");
        console.log("=== Demo complete. Fee model: 20 bps (0.20%) ===");
    }
}
