// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {RewardToken} from "../src/RewardToken.sol";
import {TokenA} from "../src/TokenA.sol";
import {TokenB} from "../src/TokenB.sol";
import {PaymentToken} from "../src/PaymentToken.sol";

contract DeployTokens is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // 部署 4 个代币合约
        RewardToken rewardToken = new RewardToken();
        TokenA tokenA = new TokenA();
        TokenB tokenB = new TokenB();
        PaymentToken paymentToken = new PaymentToken();

        vm.stopBroadcast();

        // 输出部署地址
        console.log("=== Token Deployment Complete ===");
        console.log("RewardToken (DRT) deployed to:", address(rewardToken));
        console.log("TokenA (TKA) deployed to:", address(tokenA));
        console.log("TokenB (TKB) deployed to:", address(tokenB));
        console.log("PaymentToken (USDC) deployed to:", address(paymentToken));
    }
}
