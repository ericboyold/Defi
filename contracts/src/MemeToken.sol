// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/**
 * @title MemeToken
 * @dev 通过最小代理（Minimal Proxy）创建的 Meme 代币 ERC20 模板
 */
contract MemeToken is ERC20 {
    address public factory;
    address public creator;
    uint256 public totalSupplyAmount;
    uint256 public perMintAmount;
    uint256 public mintPrice;
    uint256 public minted;

    bool private initialized;

    constructor() ERC20("", "") {
        // 实现合约的空构造函数
    }

    /**
     * @dev 初始化代币（工厂在 clone 后调用）
     */
    function initialize(
        string memory _symbol,
        address _creator,
        uint256 _totalSupply,
        uint256 _perMint,
        uint256 _price
    ) external {
        require(!initialized, "Already initialized");
        require(_totalSupply > 0, "Invalid total supply");
        require(_perMint > 0 && _perMint <= _totalSupply, "Invalid per mint amount");
        require(_price > 0, "Invalid price");

        initialized = true;
        factory = msg.sender;
        creator = _creator;
        totalSupplyAmount = _totalSupply;
        perMintAmount = _perMint;
        mintPrice = _price;
        minted = 0;

        // 覆盖 ERC20 的 name/symbol 存储槽位
        // 由于 clone 场景无法调用构造函数，这里使用绕过方案进行初始化
        _name = string(abi.encodePacked("Meme ", _symbol));
        _symbol = _symbol;
    }

    /**
     * @dev 给用户铸造代币（仅工厂可调用）
     */
    function mint(address to) external returns (uint256) {
        require(msg.sender == factory, "Only factory can mint");
        require(minted + perMintAmount <= totalSupplyAmount, "Exceeds total supply");

        _mint(to, perMintAmount);
        minted += perMintAmount;

        return perMintAmount;
    }

    /**
     * @dev 获取剩余可铸造数量
     */
    function remainingSupply() external view returns (uint256) {
        return totalSupplyAmount - minted;
    }

    // name/symbol 的存储槽位（用于支持初始化）
    string private _name;
    string private _symbol;

    function name() public view virtual override returns (string memory) {
        return _name;
    }

    function symbol() public view virtual override returns (string memory) {
        return _symbol;
    }
}
