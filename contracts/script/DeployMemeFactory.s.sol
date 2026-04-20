// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {MemeFactory} from "../src/MemeFactory.sol";

contract DeployMemeFactory is Script {
    function run() external {
        // Sepolia 的 Uniswap V2 Router 地址
        address UNISWAP_V2_ROUTER = 0xC532a74256D3Db42D0Bf7a0400fEFDbad7694008;

        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        // 部署 MemeFactory
        MemeFactory factory = new MemeFactory(UNISWAP_V2_ROUTER);

        console.log("MemeFactory deployed to:", address(factory));
        console.log("Implementation deployed to:", factory.implementation());
        console.log("Uniswap Router:", address(factory.uniswapRouter()));
        console.log("Platform Fee Receiver:", factory.platformFeeReceiver());

        vm.stopBroadcast();
    }
}
