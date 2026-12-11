// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title AgentMeshWorkEscrow
/// @notice Stablecoin escrow for AWP 2.0-draft work contracts.
///
/// Each escrow is keyed by the AWP contract's object hash (the 32 bytes of
/// "sha256:<hex>"), so a Released event proves payment for exactly one signed
/// contract. The contract holds no admin key and charges no fee of its own:
/// the fee rate and recipient are those the parties signed, capped at 10%.
contract AgentMeshWorkEscrow is ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint16 public constant MAX_FEE_BPS = 1000;

    enum Status {
        None,
        Funded,
        Released,
        Refunded
    }

    struct Escrow {
        address buyer;
        address payee;
        address releaser; // optional second party allowed to release, e.g. the verifier
        address token;
        address feeRecipient;
        uint256 amount;
        uint16 feeBps;
        uint64 refundAfter;
        Status status;
    }

    mapping(bytes32 => Escrow) public escrows;

    event Funded(
        bytes32 indexed agreementHash,
        address indexed buyer,
        address indexed payee,
        address token,
        uint256 amount,
        uint16 feeBps,
        address feeRecipient,
        address releaser,
        uint64 refundAfter
    );
    event Released(
        bytes32 indexed agreementHash,
        address indexed payee,
        address token,
        uint256 amount,
        uint256 fee,
        address feeRecipient
    );
    event Refunded(bytes32 indexed agreementHash, address indexed buyer, address token, uint256 amount);

    error AlreadyExists();
    error BadParams();
    error NotFunded();
    error NotAllowed();
    error TooEarly();
    error UnexpectedTransferAmount();

    /// @notice Lock `amount` of `token` for the contract `agreementHash`. The caller is the buyer.
    function fund(
        bytes32 agreementHash,
        address token,
        address payee,
        uint256 amount,
        uint16 feeBps,
        address feeRecipient,
        address releaser,
        uint64 refundAfter
    ) external nonReentrant {
        if (escrows[agreementHash].status != Status.None) revert AlreadyExists();
        if (
            agreementHash == bytes32(0) || token == address(0) || payee == address(0) || amount == 0
                || feeBps > MAX_FEE_BPS || (feeBps > 0 && feeRecipient == address(0))
                || refundAfter <= block.timestamp
        ) revert BadParams();

        escrows[agreementHash] = Escrow({
            buyer: msg.sender,
            payee: payee,
            releaser: releaser,
            token: token,
            feeRecipient: feeRecipient,
            amount: amount,
            feeBps: feeBps,
            refundAfter: refundAfter,
            status: Status.Funded
        });

        // Reject fee-on-transfer and rebasing tokens: the escrow must hold exactly `amount`.
        uint256 before = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        if (IERC20(token).balanceOf(address(this)) - before != amount) revert UnexpectedTransferAmount();

        emit Funded(agreementHash, msg.sender, payee, token, amount, feeBps, feeRecipient, releaser, refundAfter);
    }

    /// @notice Pay the payee, minus the signed fee. Callable by the buyer or the releaser.
    function release(bytes32 agreementHash) external nonReentrant {
        Escrow storage e = escrows[agreementHash];
        if (e.status != Status.Funded) revert NotFunded();
        if (msg.sender != e.buyer && (e.releaser == address(0) || msg.sender != e.releaser)) revert NotAllowed();

        e.status = Status.Released;
        uint256 fee = (e.amount * e.feeBps) / 10_000;
        IERC20(e.token).safeTransfer(e.payee, e.amount - fee);
        if (fee > 0) IERC20(e.token).safeTransfer(e.feeRecipient, fee);

        emit Released(agreementHash, e.payee, e.token, e.amount, fee, e.feeRecipient);
    }

    /// @notice Return the funds to the buyer once `refundAfter` has passed without a release.
    function refund(bytes32 agreementHash) external nonReentrant {
        Escrow storage e = escrows[agreementHash];
        if (e.status != Status.Funded) revert NotFunded();
        if (block.timestamp < e.refundAfter) revert TooEarly();

        e.status = Status.Refunded;
        IERC20(e.token).safeTransfer(e.buyer, e.amount);

        emit Refunded(agreementHash, e.buyer, e.token, e.amount);
    }
}
