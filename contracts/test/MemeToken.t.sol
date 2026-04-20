// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {MemeToken} from "../src/MemeToken.sol";

contract MemeTokenTest is Test {
    MemeToken internal token;

    address internal factory = address(0xFACC);
    address internal creator = address(0xC0FFEE);
    address internal user = address(0xBEEF);

    uint256 internal constant TOTAL_SUPPLY = 1_000_000 ether;
    uint256 internal constant PER_MINT = 10_000 ether;
    uint256 internal constant PRICE = 0.01 ether;

    function setUp() public {
        token = new MemeToken();

        vm.prank(factory);
        token.initialize("DOGE", creator, TOTAL_SUPPLY, PER_MINT, PRICE);
    }

    function testInitializeSetsState() public {
        assertEq(token.factory(), factory, "factory mismatch");
        assertEq(token.creator(), creator, "creator mismatch");
        assertEq(token.totalSupplyAmount(), TOTAL_SUPPLY, "totalSupply mismatch");
        assertEq(token.perMintAmount(), PER_MINT, "perMint mismatch");
        assertEq(token.mintPrice(), PRICE, "price mismatch");
        assertEq(token.minted(), 0, "minted should be zero initially");

        assertEq(token.name(), "Meme DOGE", "name mismatch");
        assertEq(token.symbol(), "DOGE", "symbol mismatch");
    }

    function testCannotInitializeTwice() public {
        vm.prank(factory);
        vm.expectRevert(bytes("Already initialized"));
        token.initialize("DOGE2", creator, TOTAL_SUPPLY, PER_MINT, PRICE);
    }

    function testMintOnlyFactory() public {
        vm.expectRevert(bytes("Only factory can mint"));
        token.mint(user);
    }

    function testMintIncreasesBalanceAndMinted() public {
        vm.prank(factory);
        uint256 amount = token.mint(user);

        assertEq(amount, PER_MINT, "returned amount mismatch");
        assertEq(token.balanceOf(user), PER_MINT, "user balance mismatch");
        assertEq(token.minted(), PER_MINT, "minted counter mismatch");
        assertEq(token.remainingSupply(), TOTAL_SUPPLY - PER_MINT, "remainingSupply mismatch");
    }

    function testMintCannotExceedTotalSupply() public {
        uint256 times = TOTAL_SUPPLY / PER_MINT;

        // 铸到刚好等于总供应
        for (uint256 i = 0; i < times; i++) {
            vm.prank(factory);
            token.mint(user);
        }

        assertEq(token.minted(), TOTAL_SUPPLY, "minted should equal total supply");

        // 再多铸一次应失败
        vm.prank(factory);
        vm.expectRevert(bytes("Exceeds total supply"));
        token.mint(user);
    }

    function testRemainingSupplyView() public {
        assertEq(token.remainingSupply(), TOTAL_SUPPLY, "initial remainingSupply mismatch");

        vm.prank(factory);
        token.mint(user);

        assertEq(token.remainingSupply(), TOTAL_SUPPLY - PER_MINT, "remainingSupply after mint mismatch");
    }
}

