// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {Token} from "../src/Token.sol";
import {Swap} from "../src/Swap.sol";
import {StakePool} from "../src/StakePool.sol";
import {Farm} from "../src/Farm.sol";
import {LaunchPad} from "../src/LaunchPad.sol";

/**
 * @title Deploy
 * @dev 部署脚本：用于部署整个 DeFi DApp 的合约
 */
contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        // 部署 Token 合约
        console.log("Deploying Token contracts...");

        Token rewardToken = new Token(
            "DeFi Reward Token",
            "DRT",
            18,
            1000000 * 10**18 // 初始供应 100 万
        );
        console.log("RewardToken deployed at:", address(rewardToken));

        Token tokenA = new Token(
            "Token A",
            "TKA",
            18,
            1000000 * 10**18
        );
        console.log("TokenA deployed at:", address(tokenA));

        Token tokenB = new Token(
            "Token B",
            "TKB",
            18,
            1000000 * 10**18
        );
        console.log("TokenB deployed at:", address(tokenB));

        Token paymentToken = new Token(
            "USD Coin",
            "USDC",
            6,
            1000000 * 10**6 // 初始供应 100 万 USDC（6 位小数）
        );
        console.log("PaymentToken (USDC) deployed at:", address(paymentToken));

        // 部署 Swap
        console.log("\nDeploying Swap contract...");
        Swap swap = new Swap(address(tokenA), address(tokenB));
        console.log("Swap deployed at:", address(swap));

        // 部署 StakePool
        console.log("\nDeploying StakePool contract...");
        StakePool stakePool = new StakePool(
            address(tokenA), // 质押代币
            address(rewardToken), // 奖励代币
            1 * 10**18 // 奖励速率：每秒 1 个代币
        );
        console.log("StakePool deployed at:", address(stakePool));

        // 部署 Farm
        console.log("\nDeploying Farm contract...");
        Farm farm = new Farm(
            address(rewardToken),
            1 * 10**18 // 每秒 1 个代币
        );
        console.log("Farm deployed at:", address(farm));

        // 部署 LaunchPad
        console.log("\nDeploying LaunchPad contract...");
        LaunchPad launchPad = new LaunchPad();
        console.log("LaunchPad deployed at:", address(launchPad));

        vm.stopBroadcast();

        // 打印汇总信息
        console.log("\n=== Deployment Summary ===");
        console.log("RewardToken:", address(rewardToken));
        console.log("TokenA:", address(tokenA));
        console.log("TokenB:", address(tokenB));
        console.log("PaymentToken:", address(paymentToken));
        console.log("Swap:", address(swap));
        console.log("StakePool:", address(stakePool));
        console.log("Farm:", address(farm));
        console.log("LaunchPad:", address(launchPad));
        console.log("\nCopy these addresses to your .env.local file:");
        console.log("NEXT_PUBLIC_REWARD_TOKEN_ADDRESS=%s", address(rewardToken));
        console.log("NEXT_PUBLIC_TOKEN_A_ADDRESS=%s", address(tokenA));
        console.log("NEXT_PUBLIC_TOKEN_B_ADDRESS=%s", address(tokenB));
        console.log("NEXT_PUBLIC_PAYMENT_TOKEN_ADDRESS=%s", address(paymentToken));
        console.log("NEXT_PUBLIC_SWAP_ADDRESS=%s", address(swap));
        console.log("NEXT_PUBLIC_STAKE_POOL_ADDRESS=%s", address(stakePool));
        console.log("NEXT_PUBLIC_FARM_ADDRESS=%s", address(farm));
        console.log("NEXT_PUBLIC_LAUNCHPAD_ADDRESS=%s", address(launchPad));
    }
}
