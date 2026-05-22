// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title PredictChain
 * @notice Decentralized prediction market on VeChain.
 * @dev    Platform fee: 1.5% on winning payouts.
 *         Minimum stake: 1 VET per prediction.
 *         Users can predict multiple times on the same side.
 *         Users cannot switch sides once they have predicted.
 *         Admin creates and resolves markets.
 */
contract PredictChain {

    // ─── Types ───────────────────────────────────────────────
    enum MarketStatus { Active, Closed, Resolved, Cancelled }
    enum Outcome      { None, YES, NO }

    struct Market {
        uint256      id;
        string       title;
        string       category;
        uint256      closesAt;
        uint256      resolvedAt;
        MarketStatus status;
        Outcome      result;
        uint256      yesPool;
        uint256      noPool;
        uint256      participants;
        bool         featured;
    }

    struct Prediction {
        address user;
        uint256 marketId;
        Outcome side;
        uint256 stakeWei;
        uint256 payoutWei;
        bool    claimed;
    }

    // ─── State ───────────────────────────────────────────────
    address public owner;
    bool    public paused;

    uint256 public platformFeeBps = 150; // 1.5%
    uint256 public constant MIN_STAKE = 1 ether;
    uint256 public constant MAX_STAKE = 100000 ether;

    uint256 public marketCount;
    uint256 public predictionCount;
    uint256 public collectedFees;
    uint256 public totalVolumeWei;

    mapping(uint256 => Market)     public markets;
    mapping(uint256 => Prediction) public predictions;

    // marketId => user => predictionId (tracks the single aggregated position)
    mapping(uint256 => mapping(address => uint256)) public userPrediction;
    // marketId => user => side chosen (None means not predicted yet)
    mapping(uint256 => mapping(address => Outcome)) public userSide;

    // ─── Events ──────────────────────────────────────────────
    event MarketCreated(uint256 indexed id, string title, string category, uint256 closesAt);
    event PredictionPlaced(uint256 indexed predId, uint256 indexed marketId, address indexed user, Outcome side, uint256 stakeWei);
    event MarketResolved(uint256 indexed marketId, Outcome result, uint256 totalPool, uint256 feeTaken);
    event WinningsClaimed(uint256 indexed predId, address indexed user, uint256 payoutWei);
    event MarketCancelled(uint256 indexed marketId);
    event Refunded(uint256 indexed predId, address indexed user, uint256 amountWei);
    event FeesWithdrawn(address indexed to, uint256 amount);
    event Paused(bool state);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    // ─── Modifiers ───────────────────────────────────────────
    modifier onlyOwner()  { require(msg.sender == owner, "Not owner"); _; }
    modifier notPaused()  { require(!paused, "Contract is paused"); _; }
    modifier marketExists(uint256 id) { require(id > 0 && id <= marketCount, "Market not found"); _; }

    // ─── Constructor ─────────────────────────────────────────
    constructor() { owner = msg.sender; }

    // ─── Admin: Create Market ─────────────────────────────────
    function createMarket(
        string calldata title,
        string calldata category,
        uint256 closesAt,
        bool featured
    ) external onlyOwner returns (uint256) {
        require(bytes(title).length > 0,    "Title required");
        require(bytes(category).length > 0, "Category required");
        require(closesAt > block.timestamp, "Close time must be in the future");

        marketCount++;
        markets[marketCount] = Market({
            id:           marketCount,
            title:        title,
            category:     category,
            closesAt:     closesAt,
            resolvedAt:   0,
            status:       MarketStatus.Active,
            result:       Outcome.None,
            yesPool:      0,
            noPool:       0,
            participants: 0,
            featured:     featured
        });

        emit MarketCreated(marketCount, title, category, closesAt);
        return marketCount;
    }

    // ─── User: Place Prediction ───────────────────────────────
    // Users can predict multiple times on the same side.
    // They cannot switch from YES to NO or vice versa.
    function predict(uint256 marketId, bool isYes)
        external
        payable
        notPaused
        marketExists(marketId)
    {
        Market storage market = markets[marketId];
        require(market.status == MarketStatus.Active, "Market not active");
        require(block.timestamp < market.closesAt,    "Market has closed");
        require(msg.value >= MIN_STAKE,               "Below minimum stake (1 VET)");
        require(msg.value <= MAX_STAKE,               "Above maximum stake (100k VET)");

        Outcome side = isYes ? Outcome.YES : Outcome.NO;
        Outcome existingSide = userSide[marketId][msg.sender];

        // If user has predicted before, they must stick to same side
        if (existingSide != Outcome.None) {
            require(existingSide == side, "Cannot switch sides on a market");
            // Add stake to existing prediction
            uint256 predId = userPrediction[marketId][msg.sender];
            predictions[predId].stakeWei += msg.value;
        } else {
            // First prediction on this market
            predictionCount++;
            predictions[predictionCount] = Prediction({
                user:      msg.sender,
                marketId:  marketId,
                side:      side,
                stakeWei:  msg.value,
                payoutWei: 0,
                claimed:   false
            });
            userPrediction[marketId][msg.sender] = predictionCount;
            userSide[marketId][msg.sender]       = side;
            market.participants++;
        }

        if (isYes) market.yesPool += msg.value;
        else        market.noPool  += msg.value;

        totalVolumeWei += msg.value;

        uint256 predId = userPrediction[marketId][msg.sender];
        emit PredictionPlaced(predId, marketId, msg.sender, side, msg.value);
    }

    // ─── Admin: Resolve Market ────────────────────────────────
    function resolveMarket(uint256 marketId, bool yesWon)
        external
        onlyOwner
        marketExists(marketId)
    {
        Market storage market = markets[marketId];
        require(
            market.status == MarketStatus.Active ||
            market.status == MarketStatus.Closed,
            "Cannot resolve"
        );

        uint256 totalPool = market.yesPool + market.noPool;
        uint256 fee       = (totalPool * platformFeeBps) / 10000;
        collectedFees    += fee;

        market.status     = MarketStatus.Resolved;
        market.result     = yesWon ? Outcome.YES : Outcome.NO;
        market.resolvedAt = block.timestamp;

        emit MarketResolved(marketId, market.result, totalPool, fee);
    }

    // ─── User: Claim Winnings ─────────────────────────────────
    function claimWinnings(uint256 predictionId) external notPaused {
        Prediction storage pred = predictions[predictionId];
        require(pred.user == msg.sender, "Not your prediction");
        require(!pred.claimed,            "Already claimed");

        Market storage market = markets[pred.marketId];
        require(market.status == MarketStatus.Resolved, "Market not resolved");
        require(pred.side == market.result,              "Prediction did not win");

        uint256 totalPool   = market.yesPool + market.noPool;
        uint256 winningPool = market.result == Outcome.YES
            ? market.yesPool
            : market.noPool;

        require(winningPool > 0, "Empty winning pool");

        uint256 fee         = (totalPool * platformFeeBps) / 10000;
        uint256 payablePool = totalPool - fee;
        uint256 payout      = (payablePool * pred.stakeWei) / winningPool;

        require(payout > 0, "Zero payout");
        require(address(this).balance >= payout, "Insufficient contract balance");

        pred.payoutWei = payout;
        pred.claimed   = true;

        (bool sent, ) = payable(msg.sender).call{value: payout}("");
        require(sent, "Transfer failed");

        emit WinningsClaimed(predictionId, msg.sender, payout);
    }

    // ─── Admin: Cancel Market ─────────────────────────────────
    function cancelMarket(uint256 marketId)
        external
        onlyOwner
        marketExists(marketId)
    {
        Market storage market = markets[marketId];
        require(market.status == MarketStatus.Active, "Only active markets can be cancelled");
        market.status = MarketStatus.Cancelled;
        emit MarketCancelled(marketId);
    }

    // ─── User: Claim Refund (cancelled market) ────────────────
    function claimRefund(uint256 predictionId) external notPaused {
        Prediction storage pred = predictions[predictionId];
        require(pred.user == msg.sender, "Not your prediction");
        require(!pred.claimed,            "Already claimed");

        Market storage market = markets[pred.marketId];
        require(market.status == MarketStatus.Cancelled, "Market not cancelled");
        require(pred.stakeWei > 0, "Nothing to refund");

        pred.claimed = true;

        (bool sent, ) = payable(msg.sender).call{value: pred.stakeWei}("");
        require(sent, "Refund failed");

        emit Refunded(predictionId, msg.sender, pred.stakeWei);
    }

    // ─── Admin: Auto-close expired markets ───────────────────
    function closeExpiredMarket(uint256 marketId)
        external
        onlyOwner
        marketExists(marketId)
    {
        Market storage market = markets[marketId];
        require(market.status == MarketStatus.Active, "Not active");
        require(block.timestamp >= market.closesAt,   "Not yet expired");
        market.status = MarketStatus.Closed;
    }

    // ─── Admin: Withdraw Fees ─────────────────────────────────
    function withdrawFees(address payable to) external onlyOwner {
        require(to != address(0),  "Invalid address");
        require(collectedFees > 0, "No fees to withdraw");
        require(address(this).balance >= collectedFees, "Insufficient balance");

        uint256 amount = collectedFees;
        collectedFees  = 0;

        (bool sent, ) = to.call{value: amount}("");
        require(sent, "Fee withdrawal failed");

        emit FeesWithdrawn(to, amount);
    }

    // ─── Admin: Emergency Pause ───────────────────────────────
    function setPaused(bool _paused) external onlyOwner {
        paused = _paused;
        emit Paused(_paused);
    }

    // ─── Admin: Update Fee (max 5%) ───────────────────────────
    function setFee(uint256 newFeeBps) external onlyOwner {
        require(newFeeBps <= 500, "Max fee is 5%");
        platformFeeBps = newFeeBps;
    }

    // ─── Transfer Ownership ───────────────────────────────────
    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Invalid address");
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    // ─── View Functions ───────────────────────────────────────
    function getMarket(uint256 marketId)
        external view marketExists(marketId)
        returns (Market memory)
    { return markets[marketId]; }

    function getPrediction(uint256 predictionId)
        external view
        returns (Prediction memory)
    { return predictions[predictionId]; }

    function getUserPrediction(uint256 marketId, address user)
        external view
        returns (Prediction memory)
    {
        uint256 predId = userPrediction[marketId][user];
        require(predId > 0, "No prediction found");
        return predictions[predId];
    }

    function getMarketPool(uint256 marketId)
        external view marketExists(marketId)
        returns (uint256 total, uint256 yes, uint256 no)
    {
        Market storage m = markets[marketId];
        return (m.yesPool + m.noPool, m.yesPool, m.noPool);
    }

    function getPlatformStats()
        external view
        returns (
            uint256 totalMarkets,
            uint256 totalPredictions,
            uint256 totalVolume,
            uint256 pendingFees,
            uint256 contractBalance
        )
    {
        return (
            marketCount,
            predictionCount,
            totalVolumeWei,
            collectedFees,
            address(this).balance
        );
    }

    // ─── Safety ───────────────────────────────────────────────
    receive() external payable { revert("Use predict()"); }
    fallback() external payable { revert("Use predict()"); }
}
