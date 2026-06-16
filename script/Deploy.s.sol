// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {DeflationaryRebaseToken} from "../src/DeflationaryRebaseToken.sol";

/**
 * @title Deploy DeflationaryRebaseToken
 *
 * 使用方法：
 *   forge script script/Deploy.s.sol --rpc-url http://localhost:8545 --broadcast
 */
contract DeployScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);

        DeflationaryRebaseToken token = new DeflationaryRebaseToken(
            "Deflationary Token",
            "DEF"
        );

        vm.stopBroadcast();

        console.log("\n=== Deployment Summary ===");
        console.log("Token:      ", address(token));
        console.log("Init Supply:", token.INITIAL_SUPPLY() / 1e18, "tokens");
        console.log("Deflation:  ", token.DEFLATION_BPS(), "bps =", token.DEFLATION_BPS() * 100 / token.BPS_DENOMINATOR(), "%/year");
        console.log("Rebase Int: ", token.REBASE_INTERVAL(), "seconds (365 days)");
    }
}
