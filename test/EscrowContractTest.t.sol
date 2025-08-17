// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/EscrowContract.sol";

contract EscrowContractTest is Test {
    EscrowContract escrow;
    address owner = address(0xABCD);
    address buyer = address(0xBEEF);
    address seller = address(0xCAFE);
    address arbiter = address(0xDEAD);
    address stranger = address(0xBAD1);

    uint256 amount = 1 ether;
    uint256 deadline = 1 days;

    function setUp() public {
        vm.startPrank(owner);
        escrow = new EscrowContract();
        escrow.addArbiter(arbiter);
        vm.stopPrank();
    }

    // --- createEscrow ---
    function testCreateEscrowEmitsEventAndStoresDeal() public {
        vm.prank(buyer);
        vm.expectEmit(true, true, false, true);
        emit EscrowContract.EscrowCreated(0, buyer, seller, amount);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        (address b, address s, address a, uint256 amt,, EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(b, buyer);
        assertEq(s, seller);
        assertEq(a, arbiter);
        assertEq(amt, amount);
        assertEq(uint(state), uint(EscrowContract.EscrowState.AWAITING_PAYMENT));
        assertTrue(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testCannotCreateEscrowWithZeroAddress() public {
        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InvalidAddress.selector);
        escrow.createEscrow(address(0), amount, deadline);
    }

    function testCannotCreateEscrowWithBuyerAsSeller() public {
        vm.prank(buyer);
        vm.expectRevert(EscrowContract.BuyerCantbeSeller.selector);
        escrow.createEscrow(buyer, amount, deadline);
    }

    function testCannotCreateDuplicateEscrow() public {
    vm.prank(buyer);
    escrow.createEscrow(seller, amount, deadline);
    vm.expectRevert(EscrowContract.EscrowAlreadyExists.selector);
    vm.prank(buyer);
    escrow.createEscrow(seller, amount, deadline);
    
    }
    
    function testCannotCreateEscrowWithNoArbiters() public {
        EscrowContract emptyEscrow = new EscrowContract();
        vm.prank(buyer);
        vm.expectRevert(EscrowContract.NoArbiter.selector);
        emptyEscrow.createEscrow(seller, amount, deadline);
    }
    
    function testCreateEscrowWithZeroAmountReverts() public {
        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InsufficientAmount.selector);
        escrow.createEscrow(seller, 0, deadline);
    }

    // --- addArbiter ---
    function testCannotAddZeroAddressArbiter() public {
        vm.prank(owner);
        vm.expectRevert(EscrowContract.InvalidAddress.selector);
        escrow.addArbiter(address(0));
    }

    // --- fundEscrow ---
    function testFundEscrowCorrectAmountEmitsEvent() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.PaymentDeposited(escrowId, amount);
        escrow.fundEscrow{value: amount}(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.AWAITING_DELIVERY));
    }

    function testFundEscrowWrongAmountReverts() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount - 1);
        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InsufficientAmount.selector);
        escrow.fundEscrow{value: amount - 1}(escrowId);
    }

    function testNonBuyerCannotFundEscrow() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(stranger, amount);
        vm.prank(stranger);
        vm.expectRevert(EscrowContract.NotBuyer.selector);
        escrow.fundEscrow{value: amount}(escrowId);
    }

    function testCannotFundTwice() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, 2 * amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.fundEscrow{value: amount}(escrowId);
    }

    // --- confirmDelivery ---
    function testBuyerCanConfirmDeliveryAndReleaseFundsEmitsEvent() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        uint256 sellerBalanceBefore = seller.balance;
        vm.prank(buyer);
        vm.expectEmit(true, true, false, true);
        emit EscrowContract.FundsReleased(escrowId, seller, amount);
        escrow.confirmDelivery(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.COMPLETE));
        assertEq(seller.balance, sellerBalanceBefore + amount);
        assertFalse(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testNonBuyerCannotConfirmDelivery() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(stranger);
        vm.expectRevert(EscrowContract.NotBuyer.selector);
        escrow.confirmDelivery(escrowId);
    }

    function testCannotDoubleConfirmDelivery() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        escrow.confirmDelivery(escrowId);

        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.confirmDelivery(escrowId);
    }

    // --- raiseDispute ---
    function testBuyerOrSellerCanRaiseDisputeEmitsEvent() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.DisputeRaised(escrowId, buyer);
        escrow.raiseDispute(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.DISPUTED));
    }

    function testStrangerCannotRaiseDispute() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(stranger);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.raiseDispute(escrowId);
    }

    // --- resolveDispute ---
    function testArbiterCanResolveDisputeToSellerEmitsEvents() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        escrow.raiseDispute(escrowId);

        uint256 sellerBalanceBefore = seller.balance;
        vm.prank(arbiter);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.DisputeResolved(escrowId, arbiter);
        vm.expectEmit(true, true, false, true);
        emit EscrowContract.FundsReleased(escrowId, seller, amount);
        escrow.resolveDispute(escrowId, true);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.COMPLETE));
        assertEq(seller.balance, sellerBalanceBefore + amount);
        assertFalse(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testArbiterCanResolveDisputeToBuyerEmitsEvents() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        escrow.raiseDispute(escrowId);

        uint256 buyerBalanceBefore = buyer.balance;
        vm.prank(arbiter);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.DisputeResolved(escrowId, arbiter);
        vm.expectEmit(true, true, false, true);
        emit EscrowContract.Refunded(escrowId, buyer, amount);
        escrow.resolveDispute(escrowId, false);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.REFUNDED));
        assertEq(buyer.balance, buyerBalanceBefore + amount);
        assertFalse(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testNonArbiterCannotResolveDispute() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        escrow.raiseDispute(escrowId);

        vm.prank(stranger);
        vm.expectRevert(EscrowContract.NotArbiter.selector);
        escrow.resolveDispute(escrowId, true);
    }

    function testCannotDoubleResolveDispute() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        escrow.raiseDispute(escrowId);

        vm.prank(arbiter);
        escrow.resolveDispute(escrowId, true);

        vm.prank(arbiter);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.resolveDispute(escrowId, false);
    }

    // --- cancelEscrow ---
    function testBuyerCanCancelUnfundedEscrowEmitsEvent() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.prank(buyer);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.EscrowCancelled(escrowId, buyer);
        escrow.cancelEscrow(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.CANCELLED));
        assertFalse(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testSellerCanCancelUnfundedEscrowEmitsEvent() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.prank(seller);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.EscrowCancelled(escrowId, seller);
        escrow.cancelEscrow(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.CANCELLED));
        assertFalse(escrow.alreadyActiveEscrow(buyer, seller));
    }

    function testCannotCancelAfterFunding() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.cancelEscrow(escrowId);
    }

    // --- releaseItem ---
    function testSellerCanReleaseItem() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(seller);
        vm.expectEmit(true, false, false, true);
        emit EscrowContract.ItemReleased(escrowId, seller);
        escrow.releaseItem(escrowId);

        (, , , , , EscrowContract.EscrowState state) = escrow.escrows(escrowId);
        assertEq(uint(state), uint(EscrowContract.EscrowState.ITEM_RELEASED));
    }

    function testNonSellerCannotReleaseItem() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        vm.deal(buyer, amount);
        vm.prank(buyer);
        escrow.fundEscrow{value: amount}(escrowId);

        vm.prank(buyer);
        vm.expectRevert(EscrowContract.NotSeller.selector);
        escrow.releaseItem(escrowId);

        vm.prank(stranger);
        vm.expectRevert(EscrowContract.NotSeller.selector);
        escrow.releaseItem(escrowId);
    }

    function testReleaseItemWrongStateReverts() public {
        vm.prank(buyer);
        uint256 escrowId = escrow.createEscrow(seller, amount, deadline);

        // Not funded yet, so state is AWAITING_PAYMENT
        vm.prank(seller);
        vm.expectRevert(EscrowContract.InvalidState.selector);
        escrow.releaseItem(escrowId);
    }
}