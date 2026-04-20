// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {LaunchPadV2} from "../src/LaunchPadV2.sol";

contract DeployLaunchPadV2 is Script {
    function run() external {
        // 从环境变量读取私钥
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address tokenFactory = 0x27345a45c0cbd8e780650ae59DF8f18eb5aB376D;

        vm.startBroadcast(deployerPrivateKey);

        // 部署 LaunchPadV2
        LaunchPadV2 launchpad = new LaunchPadV2(tokenFactory);
        console.log("LaunchPadV2 deployed at:", address(launchpad));
        console.log("TokenFactory address:", tokenFactory);

        vm.stopBroadcast();
    }
}
