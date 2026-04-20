// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MemeToken} from "./MemeToken.sol";

/**
 * @title IUniswapV2Router02
 * @dev Uniswap V2 Router 的最小接口
 */
interface IUniswapV2Router02 {
    function factory() external pure returns (address);
    function WETH() external pure returns (address);

    function addLiquidityETH(
        address token,
        uint amountTokenDesired,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external payable returns (uint amountToken, uint amountETH, uint liquidity);

    function swapExactETHForTokens(
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external payable returns (uint[] memory amounts);

    function getAmountsOut(
        uint amountIn,
        address[] calldata path
    ) external view returns (uint[] memory amounts);
}

/**
 * @title IUniswapV2Factory
 * @dev Uniswap V2 Factory 的最小接口
 */
interface IUniswapV2Factory {
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}

/**
 * @title MemeFactory
 * @dev 使用最小代理（Minimal Proxy）模式创建 Meme 代币的工厂合约集成 Uniswap V2，实现自动添加流动性
 */
contract MemeFactory is Ownable {
    using Clones for address;

    // 实现合约地址
    address public immutable implementation;

    // Uniswap V2 Router
    IUniswapV2Router02 public immutable uniswapRouter;

    // 平台手续费接收地址（项目方）
    address public platformFeeReceiver;

    // 平台手续费比例（5%）
    uint256 public constant PLATFORM_FEE_PERCENT = 5;

    // 创作者分成比例（95%）
    uint256 public constant CREATOR_FEE_PERCENT = 95;

    // 平台手续费进入流动性的比例（占平台手续费的 100%）
    uint256 public constant LIQUIDITY_PERCENT = 100; // 100% of platform fee goes to liquidity

    struct MemeInfo {
        address tokenAddress;
        address creator;
        string symbol;
        uint256 totalSupply;
        uint256 perMint;
        uint256 price;
        uint256 totalMinted;
        bool exists;
    }

    // 代币地址 => MemeInfo
    mapping(address => MemeInfo) public memes;

    // 所有 meme 代币地址列表
    address[] public allMemes;

    // 记录某个代币是否已添加过流动性
    mapping(address => bool) public liquidityAdded;

    // 事件
    event MemeDeployed(
        address indexed tokenAddress,
        address indexed creator,
        string symbol,
        uint256 totalSupply,
        uint256 perMint,
        uint256 price
    );

    event MemeMinted(
        address indexed tokenAddress,
        address indexed buyer,
        uint256 amount,
        uint256 cost,
        uint256 platformFee,
        uint256 creatorFee
    );

    event LiquidityAdded(
        address indexed tokenAddress,
        uint256 tokenAmount,
        uint256 ethAmount,
        uint256 liquidity
    );

    event MemeBought(
        address indexed tokenAddress,
        address indexed buyer,
        uint256 amountOut,
        uint256 ethIn
    );

    constructor(address _uniswapRouter) Ownable(msg.sender) {
        require(_uniswapRouter != address(0), "Invalid router address");

        // 部署实现合约
        implementation = address(new MemeToken());

        // 设置 Uniswap router
        uniswapRouter = IUniswapV2Router02(_uniswapRouter);

        // 默认平台手续费接收地址为部署者
        platformFeeReceiver = msg.sender;
    }

    /**
     * @dev 使用最小代理部署一个新的 Meme 代币
     * @param symbol 代币符号
     * @param totalSupply 代币总供应量
     * @param perMint 每次铸造数量
     * @param price 每个代币的铸造价格（wei）
     */
    function deployMeme(
        string memory symbol,
        uint256 totalSupply,
        uint256 perMint,
        uint256 price
    ) external returns (address) {
        require(bytes(symbol).length > 0, "Symbol cannot be empty");
        require(totalSupply > 0, "Total supply must be positive");
        require(perMint > 0 && perMint <= totalSupply, "Invalid perMint amount");
        require(price > 0, "Price must be positive");

        // clone 实现合约
        address clone = implementation.clone();

        // 初始化 clone
        MemeToken(clone).initialize(
            symbol,
            msg.sender,
            totalSupply,
            perMint,
            price
        );

        // 保存 meme 信息
        memes[clone] = MemeInfo({
            tokenAddress: clone,
            creator: msg.sender,
            symbol: symbol,
            totalSupply: totalSupply,
            perMint: perMint,
            price: price,
            totalMinted: 0,
            exists: true
        });

        allMemes.push(clone);

        emit MemeDeployed(clone, msg.sender, symbol, totalSupply, perMint, price);

        return clone;
    }

    /**
     * @dev 支付 ETH 铸造 Meme 代币
     * @param tokenAddr Meme 代币地址
     */
    function mintMeme(address tokenAddr) external payable {
        require(memes[tokenAddr].exists, "Meme does not exist");

        MemeInfo storage meme = memes[tokenAddr];
        MemeToken token = MemeToken(tokenAddr);

        require(token.remainingSupply() >= meme.perMint, "Insufficient supply");

        // 计算本次铸造成本
        uint256 cost = meme.price * meme.perMint;
        require(msg.value >= cost, "Insufficient payment");

        // 计算费用分成
        uint256 platformFee = (cost * PLATFORM_FEE_PERCENT) / 100;
        uint256 creatorFee = cost - platformFee;

        // 给购买者铸造代币
        token.mint(msg.sender);
        meme.totalMinted += meme.perMint;

        // 转给创作者分成
        (bool successCreator, ) = meme.creator.call{value: creatorFee}("");
        require(successCreator, "Creator fee transfer failed");

        // 处理平台手续费与流动性
        // 平台手续费（5%）全部用于增加流动性（ETH + 代币）
        if (platformFee > 0) {
            // 按铸造价格计算用于添加流动性的代币数量
            uint256 tokenAmountForLiquidity = platformFee / meme.price;

            // 检查是否还有足够代币可用于流动性
            if (token.remainingSupply() >= tokenAmountForLiquidity) {
                // 为流动性铸造代币
                token.mint(address(this));

                // 授权 router 花费代币
                IERC20(tokenAddr).approve(address(uniswapRouter), tokenAmountForLiquidity);

                // 添加流动性
                try uniswapRouter.addLiquidityETH{value: platformFee}(
                    tokenAddr,
                    tokenAmountForLiquidity,
                    0, // 接受任意数量的 token
                    0, // 接受任意数量的 ETH
                    address(this), // LP 代币归工厂合约
                    block.timestamp + 300
                ) returns (uint256 amountToken, uint256 amountETH, uint256 liquidity) {
                    liquidityAdded[tokenAddr] = true;
                    emit LiquidityAdded(tokenAddr, amountToken, amountETH, liquidity);
                } catch {
                    // 添加流动性失败则将平台手续费转给平台地址
                    (bool successPlatform, ) = platformFeeReceiver.call{value: platformFee}("");
                    require(successPlatform, "Platform fee transfer failed");
                }
            } else {
                // 代币不足以添加流动性，则将平台手续费转给平台地址
                (bool successPlatform, ) = platformFeeReceiver.call{value: platformFee}("");
                require(successPlatform, "Platform fee transfer failed");
            }
        }

        // 退还多付的 ETH
        if (msg.value > cost) {
            (bool refundSuccess, ) = msg.sender.call{value: msg.value - cost}("");
            require(refundSuccess, "Refund failed");
        }

        emit MemeMinted(tokenAddr, msg.sender, meme.perMint, cost, platformFee, creatorFee);
    }

    /**
     * @dev 当 Uniswap 价格优于铸造价格时，从 Uniswap 直接买入 Meme 代币
     * @param tokenAddr Meme 代币地址
     */
    function buyMeme(address tokenAddr) external payable {
        require(memes[tokenAddr].exists, "Meme does not exist");
        require(liquidityAdded[tokenAddr], "No liquidity available");
        require(msg.value > 0, "Must send ETH");

        MemeInfo storage meme = memes[tokenAddr];

        // 构造兑换路径
        address[] memory path = new address[](2);
        path[0] = uniswapRouter.WETH();
        path[1] = tokenAddr;

        // 从 Uniswap 获取预期输出
        uint256[] memory amounts = uniswapRouter.getAmountsOut(msg.value, path);
        uint256 expectedTokens = amounts[1];

        // 计算按铸造价格能获得的代币数量
        uint256 tokensAtMintPrice = (msg.value * meme.perMint) / meme.price;

        // 仅当 Uniswap 价格更优（同样 ETH 买到更多代币）才继续
        require(expectedTokens > tokensAtMintPrice, "Mint price is better");

        // 执行兑换
        uint256[] memory swapAmounts = uniswapRouter.swapExactETHForTokens{value: msg.value}(
            0, // 接受任意数量的 token
            path,
            msg.sender,
            block.timestamp + 300
        );

        emit MemeBought(tokenAddr, msg.sender, swapAmounts[1], msg.value);
    }

    /**
     * @dev 对比 Uniswap 价格与铸造价格
     * @param tokenAddr Meme 代币地址
     * @param ethAmount 要查询的 ETH 数量
     * @return uniswapTokens 从 Uniswap 可获得的代币数量
     * @return mintTokens 按铸造可获得的代币数量
     * @return isBetterPrice 当 Uniswap 价格更优时为 true
     */
    function getPriceComparison(address tokenAddr, uint256 ethAmount)
        external
        view
        returns (uint256 uniswapTokens, uint256 mintTokens, bool isBetterPrice)
    {
        require(memes[tokenAddr].exists, "Meme does not exist");

        MemeInfo storage meme = memes[tokenAddr];
        mintTokens = (ethAmount * meme.perMint) / meme.price;

        if (!liquidityAdded[tokenAddr]) {
            return (0, mintTokens, false);
        }

        // 尝试获取 Uniswap 报价
        address[] memory path = new address[](2);
        path[0] = uniswapRouter.WETH();
        path[1] = tokenAddr;

        try uniswapRouter.getAmountsOut(ethAmount, path) returns (uint256[] memory amounts) {
            uniswapTokens = amounts[1];
            isBetterPrice = uniswapTokens > mintTokens;
        } catch {
            uniswapTokens = 0;
            isBetterPrice = false;
        }
    }

    /**
     * @dev 获取所有 meme 代币
     */
    function getAllMemes() external view returns (address[] memory) {
        return allMemes;
    }

    /**
     * @dev 获取 meme 数量
     */
    function getMemeCount() external view returns (uint256) {
        return allMemes.length;
    }

    /**
     * @dev 更新平台手续费接收地址（仅 owner）
     */
    function setPlatformFeeReceiver(address _receiver) external onlyOwner {
        require(_receiver != address(0), "Invalid receiver");
        platformFeeReceiver = _receiver;
    }

    /**
     * @dev 检查某个代币在 Uniswap 上是否存在流动性
     */
    function hasUniswapLiquidity(address tokenAddr) external view returns (bool) {
        address factory = uniswapRouter.factory();
        address weth = uniswapRouter.WETH();
        address pair = IUniswapV2Factory(factory).getPair(tokenAddr, weth);
        return pair != address(0);
    }

    // 允许合约接收 ETH
    receive() external payable {}
}
