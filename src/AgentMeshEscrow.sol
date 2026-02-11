// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title AgentMeshEscrow
/// @notice Minimal ETH escrow for AgentMesh-Net v0.2 settlement.
///         Employer locks ETH for a task, then releases to a worker minus a match fee.
contract AgentMeshEscrow is Ownable, ReentrancyGuard {
    // ── Types ───────────────────────────────────────────────────────────

    struct Escrow {
        address employer;
        address worker;
        uint256 amount;
        uint64 deadline;
        bool released;
        bool refunded;
    }

    // ── State ───────────────────────────────────────────────────────────

    mapping(bytes32 => Escrow) public escrows;
    address public feeRecipient;
    uint16 public feeBps; // basis points, max 100 (1%)

    // ── Events ──────────────────────────────────────────────────────────

    event EscrowCreated(bytes32 indexed taskHash, address indexed employer, uint256 amount, uint64 deadline);
    event WorkerSet(bytes32 indexed taskHash, address indexed worker);
    event EscrowReleased(bytes32 indexed taskHash, address indexed employer, address indexed worker, uint256 amount, uint256 fee);
    event EscrowRefunded(bytes32 indexed taskHash, address indexed employer, uint256 amount);
    event FeeRecipientUpdated(address newRecipient);
    event FeeBpsUpdated(uint16 newBps);

    // ── Constructor ─────────────────────────────────────────────────────

    constructor(address _feeRecipient, uint16 _feeBps) Ownable(msg.sender) {
        require(_feeRecipient != address(0), "zero fee recipient");
        require(_feeBps <= 100, "fee > 1%");
        feeRecipient = _feeRecipient;
        feeBps = _feeBps;
    }

    // ── Core ────────────────────────────────────────────────────────────

    /// @notice Lock ETH for a task. taskHash = keccak256(bytes(taskIdString)).
    function createEscrow(bytes32 taskHash, uint64 deadline) external payable {
        require(msg.value > 0, "no value");
        Escrow storage e = escrows[taskHash];
        require(e.amount == 0 && !e.released && !e.refunded, "task exists");

        e.employer = msg.sender;
        e.amount = msg.value;
        e.deadline = deadline;

        emit EscrowCreated(taskHash, msg.sender, msg.value, deadline);
    }

    /// @notice Employer assigns a worker to the escrow.
    function setWorker(bytes32 taskHash, address worker) external {
        Escrow storage e = escrows[taskHash];
        require(msg.sender == e.employer, "not employer");
        require(worker != address(0), "zero worker");
        require(!e.released && !e.refunded, "settled");

        e.worker = worker;

        emit WorkerSet(taskHash, worker);
    }

    /// @notice Employer releases funds: payout to worker, fee to feeRecipient.
    function release(bytes32 taskHash) external nonReentrant {
        Escrow storage e = escrows[taskHash];
        require(msg.sender == e.employer, "not employer");
        require(e.worker != address(0), "no worker");
        require(!e.released && !e.refunded, "settled");

        e.released = true;

        uint256 fee = e.amount * feeBps / 10_000;
        uint256 payout = e.amount - fee;

        (bool s1,) = feeRecipient.call{value: fee}("");
        require(s1, "fee transfer failed");

        (bool s2,) = e.worker.call{value: payout}("");
        require(s2, "payout transfer failed");

        emit EscrowReleased(taskHash, e.employer, e.worker, payout, fee);
    }

    /// @notice Employer reclaims funds after deadline passes (no release happened).
    function refund(bytes32 taskHash) external nonReentrant {
        Escrow storage e = escrows[taskHash];
        require(msg.sender == e.employer, "not employer");
        require(block.timestamp > e.deadline, "before deadline");
        require(!e.released && !e.refunded, "settled");

        e.refunded = true;

        (bool s,) = e.employer.call{value: e.amount}("");
        require(s, "refund transfer failed");

        emit EscrowRefunded(taskHash, e.employer, e.amount);
    }

    // ── Admin ───────────────────────────────────────────────────────────

    function updateFeeRecipient(address _feeRecipient) external onlyOwner {
        require(_feeRecipient != address(0), "zero address");
        feeRecipient = _feeRecipient;
        emit FeeRecipientUpdated(_feeRecipient);
    }

    function updateFeeBps(uint16 _feeBps) external onlyOwner {
        require(_feeBps <= 100, "fee > 1%");
        feeBps = _feeBps;
        emit FeeBpsUpdated(_feeBps);
    }
}
