// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {TokenFactory} from "./TokenFactory.sol";

/**
 * @title LaunchPad V2
 * @dev 支持多个项目的代币销售平台
 */
contract LaunchPadV2 is Ownable {
    using SafeERC20 for IERC20;

    TokenFactory public immutable tokenFactory;

    struct SaleInfo {
        address creator;           // 项目创建者
        IERC20 saleToken;         // 出售的代币
        IERC20 paymentToken;      // 支付代币（例如 USDC）
        uint256 price;            // 单价（以支付代币计价，按 1e18 缩放）
        uint256 totalAmount;      // 本次出售总量
        uint256 soldAmount;       // 已售数量
        uint256 startTime;        // 开始时间
        uint256 endTime;          // 结束时间
        uint256 minPurchase;      // 单次最小购买量
        uint256 maxPurchase;      // 每个用户最大购买量
        bool finalized;           // 是否已结算
        bool active;              // 是否处于激活状态
    }

    // 全部 sale 列表
    SaleInfo[] public sales;

    // saleId => user => 已购买数量
    mapping(uint256 => mapping(address => uint256)) public purchased;

    // saleId => user => 已领取数量
    mapping(uint256 => mapping(address => uint256)) public claimed;

    // 平台手续费（基点，例如 100 = 1%）
    uint256 public platformFee = 200; // 2%
    address public feeReceiver;

    event SaleCreated(
        uint256 indexed saleId,
        address indexed creator,
        address indexed saleToken,
        address paymentToken,
        uint256 totalAmount,
        uint256 price
    );
    event TokenCreatedAndSaleStarted(
        uint256 indexed saleId,
        address indexed tokenAddress,
        string name,
        string symbol
    );
    event TokensPurchased(uint256 indexed saleId, address indexed buyer, uint256 amount, uint256 cost);
    event TokensClaimed(uint256 indexed saleId, address indexed buyer, uint256 amount);
    event SaleFinalized(uint256 indexed saleId, uint256 totalSold, uint256 totalRaised);
    event SaleCancelled(uint256 indexed saleId);

    constructor(address _tokenFactory) Ownable(msg.sender) {
        require(_tokenFactory != address(0), "Invalid factory address");
        tokenFactory = TokenFactory(_tokenFactory);
        feeReceiver = msg.sender;
    }

    /**
     * @dev 使用已存在的代币创建 sale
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
    ) external returns (uint256 saleId) {
        require(_saleToken != address(0), "Invalid sale token");
        require(_paymentToken != address(0), "Invalid payment token");
        require(_price > 0, "Invalid price");
        require(_totalAmount > 0, "Invalid total amount");
        require(_startTime < _endTime, "Invalid time range");
        require(_startTime >= block.timestamp, "Start time must be in future");
        require(_minPurchase <= _maxPurchase, "Invalid purchase limits");

        saleId = sales.length;

        sales.push(SaleInfo({
            creator: msg.sender,
            saleToken: IERC20(_saleToken),
            paymentToken: IERC20(_paymentToken),
            price: _price,
            totalAmount: _totalAmount,
            soldAmount: 0,
            startTime: _startTime,
            endTime: _endTime,
            minPurchase: _minPurchase,
            maxPurchase: _maxPurchase,
            finalized: false,
            active: true
        }));

        // 将出售代币转入合约
        IERC20(_saleToken).safeTransferFrom(msg.sender, address(this), _totalAmount);

        emit SaleCreated(saleId, msg.sender, _saleToken, _paymentToken, _totalAmount, _price);
    }

    /**
     * @dev 创建新代币并开启 sale（自动部署）
     */
    function createTokenAndSale(
        string memory _name,
        string memory _symbol,
        uint8 _decimals,
        uint256 _initialSupply,
        address _paymentToken,
        uint256 _price,
        uint256 _saleAmount,
        uint256 _startTime,
        uint256 _endTime,
        uint256 _minPurchase,
        uint256 _maxPurchase
    ) external returns (uint256 saleId, address tokenAddress) {
        require(_saleAmount <= _initialSupply, "Sale amount exceeds supply");
        require(_paymentToken != address(0), "Invalid payment token");
        require(_price > 0, "Invalid price");
        require(_startTime < _endTime, "Invalid time range");
        require(_startTime >= block.timestamp, "Start time must be in future");
        require(_minPurchase <= _maxPurchase, "Invalid purchase limits");

        // 通过工厂创建代币
        tokenAddress = tokenFactory.createToken(_name, _symbol, _decimals, _initialSupply);

        saleId = sales.length;

        sales.push(SaleInfo({
            creator: msg.sender,
            saleToken: IERC20(tokenAddress),
            paymentToken: IERC20(_paymentToken),
            price: _price,
            totalAmount: _saleAmount,
            soldAmount: 0,
            startTime: _startTime,
            endTime: _endTime,
            minPurchase: _minPurchase,
            maxPurchase: _maxPurchase,
            finalized: false,
            active: true
        }));

        // TokenFactory 会把全部代币转入本合约（LaunchPadV2）
        // 将非出售部分的剩余代币转回创建者
        uint256 remaining = _initialSupply - _saleAmount;
        if (remaining > 0) {
            IERC20(tokenAddress).safeTransfer(msg.sender, remaining);
        }

        // 出售部分代币保留在本合约中

        emit TokenCreatedAndSaleStarted(saleId, tokenAddress, "", "");
        emit SaleCreated(saleId, msg.sender, tokenAddress, _paymentToken, _saleAmount, _price);
    }

    /**
     * @dev 在 sale 期间购买代币
     */
    function buy(uint256 _saleId, uint256 _amount) external {
        require(_saleId < sales.length, "Invalid sale ID");
        SaleInfo storage sale = sales[_saleId];

        require(sale.active, "Sale not active");
        require(block.timestamp >= sale.startTime, "Sale not started");
        require(block.timestamp <= sale.endTime, "Sale ended");
        require(!sale.finalized, "Sale finalized");
        require(_amount >= sale.minPurchase, "Below minimum purchase");
        require(purchased[_saleId][msg.sender] + _amount <= sale.maxPurchase, "Exceeds maximum purchase");
        require(sale.soldAmount + _amount <= sale.totalAmount, "Insufficient tokens available");

        uint256 cost = (_amount * sale.price) / 1e18;

        // 从购买者转入支付代币
        sale.paymentToken.safeTransferFrom(msg.sender, address(this), cost);

        // 更新购买记录
        purchased[_saleId][msg.sender] += _amount;
        sale.soldAmount += _amount;

        emit TokensPurchased(_saleId, msg.sender, _amount, cost);
    }

    /**
     * @dev 在 sale 结束后领取已购买的代币
     */
    function claim(uint256 _saleId) external {
        require(_saleId < sales.length, "Invalid sale ID");
        SaleInfo storage sale = sales[_saleId];

        require(block.timestamp > sale.endTime || sale.finalized, "Sale not ended");

        uint256 claimable = purchased[_saleId][msg.sender] - claimed[_saleId][msg.sender];
        require(claimable > 0, "Nothing to claim");

        claimed[_saleId][msg.sender] += claimable;

        // 将出售代币转给购买者
        sale.saleToken.safeTransfer(msg.sender, claimable);

        emit TokensClaimed(_saleId, msg.sender, claimable);
    }

    /**
     * @dev 结算 sale 并提取资金（仅创建者）
     */
    function finalize(uint256 _saleId) external {
        require(_saleId < sales.length, "Invalid sale ID");
        SaleInfo storage sale = sales[_saleId];

        require(msg.sender == sale.creator, "Only creator can finalize");
        require(sale.active, "Sale not active");
        require(!sale.finalized, "Already finalized");
        require(block.timestamp > sale.endTime || sale.soldAmount == sale.totalAmount, "Sale not ended");

        sale.finalized = true;

        // 计算募集总额与平台手续费
        uint256 totalRaised = (sale.soldAmount * sale.price) / 1e18;
        uint256 fee = (totalRaised * platformFee) / 10000;
        uint256 creatorAmount = totalRaised - fee;

        // 转移支付代币（手续费 + 创建者收益）
        if (fee > 0) {
            sale.paymentToken.safeTransfer(feeReceiver, fee);
        }
        if (creatorAmount > 0) {
            sale.paymentToken.safeTransfer(sale.creator, creatorAmount);
        }

        // 将未售出的代币退回创建者
        uint256 unsold = sale.totalAmount - sale.soldAmount;
        if (unsold > 0) {
            sale.saleToken.safeTransfer(sale.creator, unsold);
        }

        emit SaleFinalized(_saleId, sale.soldAmount, totalRaised);
    }

    /**
     * @dev 取消 sale（仅创建者，且必须在开始前）
     */
    function cancelSale(uint256 _saleId) external {
        require(_saleId < sales.length, "Invalid sale ID");
        SaleInfo storage sale = sales[_saleId];

        require(msg.sender == sale.creator, "Only creator can cancel");
        require(sale.active, "Sale not active");
        require(block.timestamp < sale.startTime, "Sale already started");
        require(sale.soldAmount == 0, "Tokens already sold");

        sale.active = false;

        // 将全部出售代币退回创建者
        sale.saleToken.safeTransfer(sale.creator, sale.totalAmount);

        emit SaleCancelled(_saleId);
    }

    /**
     * @dev 获取用户购买信息
     */
    function getUserInfo(uint256 _saleId, address _user)
        external
        view
        returns (
            uint256 purchasedAmount,
            uint256 claimedAmount,
            uint256 claimableAmount
        )
    {
        purchasedAmount = purchased[_saleId][_user];
        claimedAmount = claimed[_saleId][_user];
        claimableAmount = purchasedAmount - claimedAmount;
    }

    /**
     * @dev 获取 sale 信息
     */
    function getSaleInfo(uint256 _saleId)
        external
        view
        returns (
            address creator,
            address saleToken,
            address paymentToken,
            uint256 price,
            uint256 totalAmount,
            uint256 soldAmount,
            uint256 startTime,
            uint256 endTime,
            uint256 minPurchase,
            uint256 maxPurchase,
            bool finalized,
            bool active
        )
    {
        require(_saleId < sales.length, "Invalid sale ID");
        SaleInfo storage sale = sales[_saleId];
        return (
            sale.creator,
            address(sale.saleToken),
            address(sale.paymentToken),
            sale.price,
            sale.totalAmount,
            sale.soldAmount,
            sale.startTime,
            sale.endTime,
            sale.minPurchase,
            sale.maxPurchase,
            sale.finalized,
            sale.active
        );
    }

    /**
     * @dev 获取 sale 总数
     */
    function getSaleCount() external view returns (uint256) {
        return sales.length;
    }

    /**
     * @dev 更新平台手续费（仅 owner）
     */
    function setPlatformFee(uint256 _fee) external onlyOwner {
        require(_fee <= 1000, "Fee too high (max 10%)");
        platformFee = _fee;
    }

    /**
     * @dev 更新手续费接收地址（仅 owner）
     */
    function setFeeReceiver(address _receiver) external onlyOwner {
        require(_receiver != address(0), "Invalid address");
        feeReceiver = _receiver;
    }
}
