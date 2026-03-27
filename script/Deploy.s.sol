// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {DongChainDepository}     from "../src/core/DongChainDepository.sol";
import {DongChainAccountFactory} from "../src/accounts/DongChainAccountFactory.sol";
import {DongChainPaymaster}      from "../src/accounts/DongChainPaymaster.sol";
import {DongToken}               from "../src/tokens/DongToken.sol";
import {WrappedOmniAsset}        from "../src/tokens/WrappedOmniAsset.sol";
import {GameCharacter}           from "../src/tokens/GameCharacter.sol";
import {GameItems}               from "../src/tokens/GameItems.sol";
import {RWAToken}                from "../src/tokens/RWAToken.sol";

/// @notice Full deployment script for all Dong Chain contracts
///
/// Required environment variables:
///   DEPLOYER_PK      — private key of the deploying EOA
///   MPC_ALLOCATOR    — address of the MPC bridge signer
///   ENTRY_POINT      — ERC-4337 EntryPoint address (use canonical 0x5FF...7148 on mainnet)
///   COMPLIANCE_ADDR  — address of the RWA compliance officer
///
/// Usage:
///   forge script script/Deploy.s.sol:DeployScript \
///     --rpc-url $RPC_URL --broadcast --verify
contract DeployScript is Script {

    function run() external {
        uint256 deployerPk    = vm.envUint("DEPLOYER_PK");
        address mpcAllocator  = vm.envAddress("MPC_ALLOCATOR");
        address entryPoint    = vm.envAddress("ENTRY_POINT");
        address compliance    = vm.envAddress("COMPLIANCE_ADDR");
        address deployer      = vm.addr(deployerPk);

        console.log("=== Dong Chain Deployment ===");
        console.log("Deployer:       ", deployer);
        console.log("MPC Allocator:  ", mpcAllocator);
        console.log("EntryPoint:     ", entryPoint);
        console.log("Compliance:     ", compliance);
        console.log("Chain ID:       ", block.chainid);

        vm.startBroadcast(deployerPk);

        // ── 1. Depository ──────────────────────────────────────────────────

        DongChainDepository depository = new DongChainDepository(mpcAllocator);
        console.log("Depository:     ", address(depository));

        // ── 2. Account Factory + Paymaster ─────────────────────────────────

        DongChainAccountFactory factory = new DongChainAccountFactory(entryPoint);
        console.log("AccountFactory: ", address(factory));

        DongChainPaymaster paymaster = new DongChainPaymaster(entryPoint);
        console.log("Paymaster:      ", address(paymaster));

        // ── 3. DONG Token ─────────────────────────────────────────────────

        DongToken dong = new DongToken(deployer);
        console.log("DongToken:      ", address(dong));

        // Mint initial supply to deployer (10% of cap)
        dong.mint(deployer, 100_000_000 * 1e18);

        // ── 4. Wrapped OmniCore Assets ────────────────────────────────────

        // Wrapped BTC (OmniCore property 1 = Mastercoin/OMNI; BTC-pegged demo = property 1)
        WrappedOmniAsset wBTC = new WrappedOmniAsset(
            "Wrapped Bitcoin (OmniCore)",
            "wBTC",
            8,
            1,
            mpcAllocator
        );
        console.log("WrappedBTC:     ", address(wBTC));

        // Wrapped USDT (OmniCore property 31)
        WrappedOmniAsset wUSDT = new WrappedOmniAsset(
            "Wrapped USDT (OmniCore)",
            "wUSDT",
            6,
            31,
            mpcAllocator
        );
        console.log("WrappedUSDT:    ", address(wUSDT));

        // ── 5. Game NFTs ──────────────────────────────────────────────────

        GameCharacter characters = new GameCharacter(deployer);
        console.log("GameCharacter:  ", address(characters));

        GameItems items = new GameItems(
            deployer,
            "https://api.dongchain.io/items/{id}.json"
        );
        console.log("GameItems:      ", address(items));

        // Define starter items
        items.defineItem(1,  "Health Potion",   0, 10000, true);
        items.defineItem(2,  "Mana Potion",     0, 10000, true);
        items.defineItem(3,  "Revive Scroll",   0, 5000,  true);
        items.defineItem(4,  "Speed Boost",     0, 8000,  true);
        items.defineItem(5,  "Shield Potion",   0, 7000,  true);

        // ── 6. RWA Token (demo: Manhattan Office) ─────────────────────────

        RWAToken rwaToken = new RWAToken(
            "Dong RWA Tower A",
            "DRWA-A",
            "Manhattan Office Building A - 123 Wall Street, New York",
            50_000_000_00, // $500M USD in cents
            9999,          // demo OmniCore property ID
            deployer,
            compliance
        );
        console.log("RWAToken:       ", address(rwaToken));

        vm.stopBroadcast();

        // ── Summary ───────────────────────────────────────────────────────

        console.log("\n=== Deployment Complete ===");
        console.log("{");
        console.log("  \"depository\":     \"", address(depository),   "\",");
        console.log("  \"accountFactory\": \"", address(factory),      "\",");
        console.log("  \"paymaster\":      \"", address(paymaster),    "\",");
        console.log("  \"dongToken\":      \"", address(dong),         "\",");
        console.log("  \"wBTC\":           \"", address(wBTC),         "\",");
        console.log("  \"wUSDT\":          \"", address(wUSDT),        "\",");
        console.log("  \"gameCharacter\":  \"", address(characters),   "\",");
        console.log("  \"gameItems\":      \"", address(items),        "\",");
        console.log("  \"rwaToken\":       \"", address(rwaToken),     "\"");
        console.log("}");
    }
}
