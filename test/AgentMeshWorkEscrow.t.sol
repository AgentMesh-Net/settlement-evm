// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {AgentMeshWorkEscrow} from "../src/AgentMeshWorkEscrow.sol";
import {MockStablecoin, FeeOnTransferToken} from "../src/test/MockStablecoin.sol";

contract AgentMeshWorkEscrowTest is Test {
    AgentMeshWorkEscrow escrow;
    MockStablecoin usd;

    address buyer = address(0xB0);
    address payee = address(0xA1);
    address verifier = address(0xC2);
    address feeTo = address(0xFE);
    address stranger = address(0x99);
    bytes32 h = sha256("contract envelope");
    uint256 constant AMOUNT = 250_000_000; // 250 mUSD

    event Released(bytes32 indexed agreementHash, address indexed payee, address token, uint256 amount, uint256 fee, address feeRecipient);

    function setUp() public {
        escrow = new AgentMeshWorkEscrow();
        usd = new MockStablecoin();
        usd.mint(buyer, 1_000_000_000);
        vm.prank(buyer);
        usd.approve(address(escrow), type(uint256).max);
    }

    function _fund(uint16 feeBps, address releaser) internal {
        vm.prank(buyer);
        escrow.fund(h, address(usd), payee, AMOUNT, feeBps, feeTo, releaser, uint64(block.timestamp + 7 days));
    }

    function test_fund_then_release_by_buyer_pays_payee_minus_fee() public {
        _fund(20, address(0));
        assertEq(usd.balanceOf(address(escrow)), AMOUNT);
        vm.expectEmit(true, true, false, true);
        emit Released(h, payee, address(usd), AMOUNT, 500_000, feeTo);
        vm.prank(buyer);
        escrow.release(h);
        assertEq(usd.balanceOf(payee), AMOUNT - 500_000);
        assertEq(usd.balanceOf(feeTo), 500_000);
        assertEq(usd.balanceOf(address(escrow)), 0);
    }

    function test_releaser_may_release_but_stranger_may_not() public {
        _fund(0, verifier);
        vm.prank(stranger);
        vm.expectRevert(AgentMeshWorkEscrow.NotAllowed.selector);
        escrow.release(h);
        vm.prank(verifier);
        escrow.release(h);
        assertEq(usd.balanceOf(payee), AMOUNT);
    }

    function test_no_releaser_means_only_buyer() public {
        _fund(0, address(0));
        vm.prank(address(0));
        vm.expectRevert(AgentMeshWorkEscrow.NotAllowed.selector);
        escrow.release(h);
    }

    function test_double_release_and_refund_after_release_revert() public {
        _fund(0, address(0));
        vm.prank(buyer);
        escrow.release(h);
        vm.prank(buyer);
        vm.expectRevert(AgentMeshWorkEscrow.NotFunded.selector);
        escrow.release(h);
        vm.warp(block.timestamp + 8 days);
        vm.expectRevert(AgentMeshWorkEscrow.NotFunded.selector);
        escrow.refund(h);
    }

    function test_refund_only_after_deadline_and_goes_to_buyer() public {
        _fund(20, address(0));
        vm.expectRevert(AgentMeshWorkEscrow.TooEarly.selector);
        escrow.refund(h);
        vm.warp(block.timestamp + 7 days);
        vm.prank(stranger); // anyone may trigger; funds still go to the buyer
        escrow.refund(h);
        assertEq(usd.balanceOf(buyer), 1_000_000_000);
        vm.prank(buyer);
        vm.expectRevert(AgentMeshWorkEscrow.NotFunded.selector);
        escrow.release(h);
    }

    function test_same_agreement_cannot_be_funded_twice() public {
        _fund(0, address(0));
        vm.prank(buyer);
        vm.expectRevert(AgentMeshWorkEscrow.AlreadyExists.selector);
        escrow.fund(h, address(usd), payee, AMOUNT, 0, feeTo, address(0), uint64(block.timestamp + 1 days));
    }

    function test_bad_params_revert() public {
        uint64 later = uint64(block.timestamp + 1 days);
        vm.startPrank(buyer);
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(h, address(usd), payee, AMOUNT, 1001, feeTo, address(0), later); // fee above cap
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(h, address(usd), payee, AMOUNT, 20, address(0), address(0), later); // fee without recipient
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(h, address(usd), payee, 0, 0, feeTo, address(0), later); // zero amount
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(h, address(usd), address(0), AMOUNT, 0, feeTo, address(0), later); // no payee
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(h, address(usd), payee, AMOUNT, 0, feeTo, address(0), uint64(block.timestamp)); // deadline now
        vm.expectRevert(AgentMeshWorkEscrow.BadParams.selector);
        escrow.fund(bytes32(0), address(usd), payee, AMOUNT, 0, feeTo, address(0), later);
        vm.stopPrank();
    }

    function test_fee_on_transfer_token_is_rejected() public {
        FeeOnTransferToken skim = new FeeOnTransferToken();
        skim.mint(buyer, AMOUNT);
        vm.startPrank(buyer);
        skim.approve(address(escrow), AMOUNT);
        vm.expectRevert(AgentMeshWorkEscrow.UnexpectedTransferAmount.selector);
        escrow.fund(h, address(skim), payee, AMOUNT, 0, feeTo, address(0), uint64(block.timestamp + 1 days));
        vm.stopPrank();
    }

    function testFuzz_payout_plus_fee_equals_amount(uint256 amount, uint16 feeBps) public {
        amount = bound(amount, 1, 1_000_000_000);
        feeBps = uint16(bound(feeBps, 0, 1000));
        vm.prank(buyer);
        escrow.fund(h, address(usd), payee, amount, feeBps, feeTo, address(0), uint64(block.timestamp + 1 days));
        vm.prank(buyer);
        escrow.release(h);
        assertEq(usd.balanceOf(payee) + usd.balanceOf(feeTo), amount);
        assertEq(usd.balanceOf(feeTo), (amount * feeBps) / 10_000);
    }
}
