// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// @title EscrowContract
/// @author Abdulhameed
/// @notice This contract enables secure escrow transactions between buyers and sellers with an arbiter for dispute resolution.
/// @dev Funds are held in the contract until delivery is confirmed or a dispute is resolved.

contract EscrowContract {
    /// @notice Enum to track escrow state
    enum EscrowState { AWAITING_PAYMENT, AWAITING_DELIVERY, ITEM_RELEASED, COMPLETE,  DISPUTED, REFUNDED, CANCELLED }

    /// @notice Struct to store each escrow deal
    struct EscrowDeal {
        address buyer;
        address seller;
        address arbiter;
        uint256 amount;
        uint256 deadline;
        EscrowState state;
    }

    address public owner;
    address[] public arbiters;
    mapping(uint256 => EscrowDeal) public escrows;
    uint256 public escrowCount;
    /// @notice Tracks if a buyer and seller already have an active escrow
    mapping(address => mapping(address => bool)) public alreadyActiveEscrow;

    // ---- Custom Errors ----
    error NotBuyer();
    error NotSeller();
    error InvalidState();
    error InsufficientAmount();
    error NotArbiter();
    error AlreadyInDispute();
    error DeadlinePassed();
    error NotOwner();
    error NoArbiter();
    error InvalidDuration();
    error InvalidAddress();
    error BuyerCantbeSeller();
    error EscrowAlreadyExists();
    error InvalidEscrow();
    error TransferFailed();
    error AlreadyCompleted();

    // ---- Events for off-chain tracking ----
    event EscrowCreated(uint256 escrowId, address indexed buyer, address indexed seller, uint256 amount);
    event PaymentDeposited(uint256 escrowId, uint256 amount);
    event ItemReleased(uint256 escrowId, address seller);
    event FundsReleased(uint256 escrowId, address seller, uint256 amount);
    event DisputeRaised(uint256 escrowId, address raisedBy);
    event DisputeResolved(uint256 escrowId, address resolvedBy);
    event Refunded(uint256 escrowId, address buyer, uint256 amount);
    event EscrowCancelled(uint256 escrowId, address cancelledBy);

    // ---- Modifiers ----

    modifier onlyOwner() {
        if (msg.sender != owner ) revert NotOwner();
        _;
    }
    modifier onlyBuyer(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].buyer) revert NotBuyer();
        _;
    }
    modifier onlySeller(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].seller) revert NotSeller();
        _;
    }
    modifier onlyArbiter(uint256 escrowId) {
        if (msg.sender != escrows[escrowId].arbiter) revert NotArbiter();
        _;
    }
    modifier nonZero (uint256 amount) {
        if (amount == 0) revert InsufficientAmount();
        _;
    }
    modifier inState(uint256 escrowId, EscrowState expected) {
        if (escrows[escrowId].state != expected) revert InvalidState();
        _;
    }
    modifier onlyBuyerOrSeller(uint256 escrowId) {
        address b = escrows[escrowId].buyer;
        address s = escrows[escrowId].seller;
        if (msg.sender != b && msg.sender != s) revert InvalidState();
        _;
    }

    /// @notice Sets the contract owner
    constructor() {
        owner = msg.sender;
    }

    /// @notice Adds a new arbiter to the contract
    /// @param _arbiter The address of the arbiter to add
    function addArbiter(address _arbiter) external onlyOwner {
    if (_arbiter == address(0)) revert InvalidAddress();
    arbiters.push(_arbiter);
    }

    /// @notice Creates a new escrow deal
    /// @param seller The address of the seller
    /// @param amount The amount to be held in escrow
    /// @param deadline The duration (in seconds) until the escrow expires
    /// @return escrowId The ID of the newly created escrow
    function createEscrow(address seller, uint256 amount, uint256 deadline) external nonZero(amount) returns (uint256 escrowId){
        if (arbiters.length == 0) revert NoArbiter();
        if (deadline == 0) revert InvalidDuration();
        if (seller == address(0)) revert InvalidAddress();
        if (msg.sender == seller) revert BuyerCantbeSeller();
        if (alreadyActiveEscrow[msg.sender][seller]) revert EscrowAlreadyExists();

        address chosenArbiter = arbiters[escrowCount % arbiters.length];

        escrowId = escrowCount++;

        escrows[escrowId] = EscrowDeal({
            buyer: msg.sender,
            seller: seller,
            arbiter: chosenArbiter,
            amount: amount,
            deadline: block.timestamp + deadline,
            state: EscrowState.AWAITING_PAYMENT
        });
        alreadyActiveEscrow[msg.sender][seller] = true;
        emit EscrowCreated(escrowId, msg.sender, seller, amount);
    }

    /// @notice Buyer funds the escrow
    /// @param escrowId The ID of the escrow to fund
    function fundEscrow(uint256 escrowId)
        external
        payable
        onlyBuyer(escrowId)
        inState(escrowId, EscrowState.AWAITING_PAYMENT)
    {
        if (escrowId >= escrowCount) revert InvalidEscrow();
        if (msg.value != escrows[escrowId].amount) revert InsufficientAmount();

        escrows[escrowId].state = EscrowState.AWAITING_DELIVERY;
        emit PaymentDeposited(escrowId, msg.value);
    }

    /// @notice Buyer confirms delivery and releases funds to the seller
    /// @param escrowId The ID of the escrow to confirm
    function confirmDelivery(uint256 escrowId)
        external
        onlyBuyer(escrowId)
        inState(escrowId, EscrowState.AWAITING_DELIVERY)
    {
        if (escrowId >= escrowCount) revert InvalidEscrow();
        escrows[escrowId].state = EscrowState.COMPLETE; // set state before transfer

        (bool sent, ) = escrows[escrowId].seller.call{value: escrows[escrowId].amount}("");
        if (!sent) revert TransferFailed();

        alreadyActiveEscrow[escrows[escrowId].buyer][escrows[escrowId].seller] = false;
        emit FundsReleased(escrowId, escrows[escrowId].seller, escrows[escrowId].amount);
    }
    /// @notice Seller marks the item as shipped
    /// @param escrowId The ID of the escrow
    function releaseItem(uint256 escrowId)
        external
        onlySeller(escrowId)
        inState(escrowId, EscrowState.AWAITING_DELIVERY)
    {
         escrows[escrowId].state = EscrowState.ITEM_RELEASED;
        emit ItemReleased(escrowId, msg.sender);
    }
    

    /// @notice Buyer or seller raises a dispute
    /// @param escrowId The ID of the escrow to dispute
    function raiseDispute(uint256 escrowId)
        external
        onlyBuyerOrSeller(escrowId)
        inState(escrowId, EscrowState.AWAITING_DELIVERY)
    {
        if (escrowId >= escrowCount) revert InvalidEscrow();

        escrows[escrowId].state = EscrowState.DISPUTED;
        emit DisputeRaised(escrowId, msg.sender);
    }

    /// @notice Arbiter resolves a dispute, releasing funds to buyer or seller
    /// @param escrowId The ID of the escrow to resolve
    /// @param releaseToSeller If true, funds go to seller; if false, funds go to buyer
    function resolveDispute(uint256 escrowId, bool releaseToSeller)
        public
        onlyArbiter(escrowId)
        inState(escrowId, EscrowState.DISPUTED)
    {
        if (escrowId >= escrowCount) revert InvalidEscrow();
        address recipient;
        EscrowState newState;
        if (releaseToSeller) {
            recipient = escrows[escrowId].seller;
            newState = EscrowState.COMPLETE;
        } else {
            recipient = escrows[escrowId].buyer;
            newState = EscrowState.REFUNDED;
        }
        escrows[escrowId].state = newState;

        uint256 amount = escrows[escrowId].amount;
        (bool sent, ) = recipient.call{value: amount}("");
        if (!sent) revert TransferFailed();

        alreadyActiveEscrow[escrows[escrowId].buyer][escrows[escrowId].seller] = false;
        emit DisputeResolved(escrowId, msg.sender);
        if (releaseToSeller) {
            emit FundsReleased(escrowId, recipient, amount);
        } else {
            emit Refunded(escrowId, recipient, amount);
        }
    }

    /// @notice Buyer or seller cancels an unfunded escrow
    /// @param escrowId The ID of the escrow to cancel
    function cancelEscrow(uint256 escrowId)
        external
        onlyBuyerOrSeller(escrowId)
        inState(escrowId, EscrowState.AWAITING_PAYMENT)
    {
        if (escrowId >= escrowCount) revert InvalidEscrow();

        escrows[escrowId].state = EscrowState.CANCELLED;
        alreadyActiveEscrow[escrows[escrowId].buyer][escrows[escrowId].seller] = false;
        emit EscrowCancelled(escrowId, msg.sender);
    }
}