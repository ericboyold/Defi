// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title LaunchPad
 * @dev 新代币发售平台
 */
contract LaunchPad is Ownable {
    using SafeERC20 for IERC20;

    struct SaleInfo {
        IERC20 saleToken; // 出售的代币
        IERC20 paymentToken; // 支付代币（例如 USDC）
        uint256 price; // 单价（以支付代币计价，按 1e18 缩放）
        uint256 totalAmount; // 本次出售总量
        uint256 soldAmount; // 已售数量
        uint256 startTime; // 开始时间
        uint256 endTime; // 结束时间
        uint256 minPurchase; // 单次最小购买量
        uint256 maxPurchase; // 每个用户最大购买量
        bool finalized; // 是否已结算
    }

    SaleInfo public saleInfo;
    mapping(address => uint256) public purchased; // 用户已购买数量
    mapping(address => uint256) public claimed; // 用户已领取数量

    event SaleCreated(address indexed saleToken, address indexed paymentToken, uint256 totalAmount);
    event TokensPurchased(address indexed buyer, uint256 amount, uint256 cost);
    event TokensClaimed(address indexed buyer, uint256 amount);
    event SaleFinalized(uint256 totalSold, uint256 totalRaised);

    constructor() Ownable(msg.sender) {}

    /**
     * @dev 创建新的代币 sale（仅 owner）
     */
    function createSale(
        address _saleToken,
        address _paymentToken,
        uint256 _price,
        uint256 _totalAmount,
        uint256 _startTime,
        uint256 _endTime,
        uint256 _minPurchase,
        uint256 _maxPurchase
    ) external onlyOwner {
        require(_saleToken != address(0), "Invalid sale token");
        require(_paymentToken != address(0), "Invalid payment token");
        require(_price > 0, "Invalid price");
        require(_totalAmount > 0, "Invalid total amount");
        require(_startTime < _endTime, "Invalid time range");
        require(_minPurchase <= _maxPurchase, "Invalid purchase limits");
        require(!_saleExists(), "Sale already exists");

        saleInfo = SaleInfo({
            saleToken: IERC20(_saleToken),
            paymentToken: IERC20(_paymentToken),
            price: _price,
            totalAmount: _totalAmount,
            soldAmount: 0,
            startTime: _startTime,
            endTime: _endTime,
            minPurchase: _minPurchase,
            maxPurchase: _maxPurchase,
            finalized: false
        });

        // 将出售代币转入合约
        IERC20(_saleToken).safeTransferFrom(msg.sender, address(this), _totalAmount);

        emit SaleCreated(_saleToken, _paymentToken, _totalAmount);
    }

    /**
     * @dev 在 sale 期间购买代币
     */
    function buy(uint256 amount) external {
        SaleInfo storage sale = saleInfo;

        require(_saleExists(), "No active sale");
        require(block.timestamp >= sale.startTime, "Sale not started");
        require(block.timestamp <= sale.endTime, "Sale ended");
        require(!sale.finalized, "Sale finalized");
        require(amount >= sale.minPurchase, "Below minimum purchase");
        require(purchased[msg.sender] + amount <= sale.maxPurchase, "Exceeds maximum purchase");
        require(sale.soldAmount + amount <= sale.totalAmount, "Insufficient tokens available");

        uint256 cost = (amount * sale.price) / 1e18;

        // 从购买者转入支付代币
        sale.paymentToken.safeTransferFrom(msg.sender, address(this), cost);

        // 更新购买记录
        purchased[msg.sender] += amount;
        sale.soldAmount += amount;

        emit TokensPurchased(msg.sender, amount, cost);
    }

    /**
     * @dev 在 sale 结束后领取已购买的代币
     */
    function claim() external {
        SaleInfo storage sale = saleInfo;

        require(_saleExists(), "No sale");
        require(block.timestamp > sale.endTime || sale.finalized, "Sale not ended");

        uint256 claimable = purchased[msg.sender] - claimed[msg.sender];
        require(claimable > 0, "Nothing to claim");

        claimed[msg.sender] += claimable;

        // 将出售代币转给购买者
        sale.saleToken.safeTransfer(msg.sender, claimable);

        emit TokensClaimed(msg.sender, claimable);
    }

    /**
     * @dev 结算 sale 并提取资金（仅 owner）
     */
    function finalize() external onlyOwner {
        SaleInfo storage sale = saleInfo;

        require(_saleExists(), "No sale");
        require(!sale.finalized, "Already finalized");
        require(block.timestamp > sale.endTime || sale.soldAmount == sale.totalAmount, "Sale not ended");

        sale.finalized = true;

        // 计算募集总额
        uint256 totalRaised = (sale.soldAmount * sale.price) / 1e18;

        // 将支付代币转给 owner
        if (totalRaised > 0) {
            sale.paymentToken.safeTransfer(owner(), totalRaised);
        }

        // 将未售出的代币退回 owner
        uint256 unsold = sale.totalAmount - sale.soldAmount;
        if (unsold > 0) {
            sale.saleToken.safeTransfer(owner(), unsold);
        }

        emit SaleFinalized(sale.soldAmount, totalRaised);
    }

    /**
     * @dev 获取用户购买信息
     */
    function getUserInfo(address user)
        external
        view
        returns (
            uint256 purchasedAmount,
            uint256 claimedAmount,
            uint256 claimableAmount
        )
    {
        purchasedAmount = purchased[user];
        claimedAmount = claimed[user];
        claimableAmount = purchasedAmount - claimedAmount;
    }

    /**
     * @dev 获取当前 sale 信息
     */
    function getSaleInfo()
        external
        view
        returns (
            address saleToken,
            address paymentToken,
            uint256 price,
            uint256 totalAmount,
            uint256 soldAmount,
            uint256 startTime,
            uint256 endTime,
            uint256 minPurchase,
            uint256 maxPurchase,
            bool finalized
        )
    {
        SaleInfo storage sale = saleInfo;
        return (
            address(sale.saleToken),
            address(sale.paymentToken),
            sale.price,
            sale.totalAmount,
            sale.soldAmount,
            sale.startTime,
            sale.endTime,
            sale.minPurchase,
            sale.maxPurchase,
            sale.finalized
        );
    }

    /**
     * @dev 检查 sale 是否存在
     */
    function _saleExists() private view returns (bool) {
        return address(saleInfo.saleToken) != address(0);
    }
}
