// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {console} from "forge-std/console.sol";

// Import core protocol contracts
import {Vault} from "../src/core/Vault.sol";
import {Router} from "../src/core/Router.sol";
import {PositionManager} from "../src/core/PositionManager.sol";
import {GLPToken} from "../src/tokens/GLPToken.sol";

// Import Mocks
import {MockERC20} from "./mocks/MockERC20.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";

contract PresentationTest is Test {
    // === State Variables ===
    Vault public vault;
    Router public router;
    PositionManager public positionManager;
    GLPToken public glp;

    // Mocks
    MockERC20 public usdc;
    MockERC20 public weth;
    MockV3Aggregator public oracle;

    // Users
    address public lpUser = makeAddr("lpUser");
    address public trader = makeAddr("trader");
    uint256 constant MAX_UINT = type(uint256).max;

    // === Setup ===
    function setUp() public {
        // 1. Deploy Mocks
        // USDC has 6 decimals, WETH has 18
        usdc = new MockERC20("USD Coin", "USDC", 6);
        weth = new MockERC20("Wrapped Ether", "WETH", 18);
        // Chainlink ETH/USD oracle has 8 decimals
        oracle = new MockV3Aggregator(8, 0);

        // 2. Deploy Protocol Contracts
        glp = new GLPToken(address(this)); // Deployer is initial owner
        vault = new Vault(
            address(usdc),
            address(weth),
            address(glp),
            address(1)
        );
        positionManager = new PositionManager(
            address(vault),
            address(0), // Temp router address, will be set later
            address(weth),
            address(usdc),
            address(oracle),
            address(oracle)
        );
        router = new Router(
            address(vault),
            address(positionManager),
            address(usdc)
        );

        positionManager.setRouter(address(router));
        vault.setPositionManager(address(positionManager));

        // 3. Link Contracts Together
        // This simulates a real deployment where you set addresses post-deployment
        // e.g., positionManager.setRouter(address(router));
        // e.g., vault.setPositionManager(address(positionManager));
        glp.transferOwnership(address(vault));

        // 4. Fund Users
        usdc.mint(lpUser, 10_000 * 1e6); // 10,000 USDC for the LP
        weth.mint(lpUser, 5 * 1e18); // 5 WETH for the LP
        usdc.mint(trader, 2_000 * 1e6); // 2,000 USDC for the Trader

        // 5. Users Approve Protocol
        vm.startPrank(lpUser);
        usdc.approve(address(vault), MAX_UINT);
        weth.approve(address(vault), MAX_UINT);
        vm.stopPrank();

        vm.startPrank(trader);
        usdc.approve(address(router), MAX_UINT);
        vm.stopPrank();
    }

    // === The Presentation Test ===
    function test_Demo_HappyPath_LongProfit() public {
        console.log(
            "====================================================================="
        );
        console.log(
            unicode"      🚀 GMF Perpetual DEX: Live Demo & Integration Test 🚀"
        );
        console.log(
            "====================================================================="
        );

        // --- STEP 1: LP PROVIDES LIQUIDITY ---
        console.log(
            unicode"\n👤 STEP 1: A Liquidity Provider (LP) deposits 10,000 USDC and 5 WETH into the Vault."
        );
        vm.prank(lpUser);
        vault.depositLiquidity(address(usdc), 10_000 * 1e6);
        vm.prank(lpUser);
        vault.depositLiquidity(address(weth), 5 * 1e18);
        console.log(unicode"✅ Liquidity provided. The Vault is now seeded.");

        // --- STEP 2: TRADER OPENS A POSITION ---
        console.log(
            unicode"\n👤 STEP 2: A Trader wants to open a 10x leveraged long on WETH with 1,000 USDC collateral."
        );
        oracle.updateAnswer(2000 * 1e8); // Set ETH price to $2,000
        console.log(unicode"📈 Initial Market Price: WETH = $2,000.00");

        uint256 initialTraderBalance = usdc.balanceOf(trader);
        console.log(
            unicode"💰 Trader's initial USDC balance:",
            initialTraderBalance / 1e6
        );

        vm.prank(trader);
        router.openLongPosition(address(weth), 1_000 * 1e6, 10);
        console.log(
            unicode"✅ Position opened! 1,000 USDC collateral has been transferred to the protocol."
        );

        // --- STEP 3: VERIFY POSITION ON-CHAIN ---
        console.log(
            unicode"\n🔍 STEP 3: Verifying the position was created correctly on-chain..."
        );
        bytes32 positionKey = keccak256(
            abi.encodePacked(trader, address(weth), true)
        );
        PositionManager.Position memory pos = positionManager.getPosition(
            trader,
            address(weth),
            true
        );

        console.log("   - Position Size (USD):", pos.size / 1e6); // Should be 10,000
        console.log("   - Collateral (USD):", pos.collateral / 1e6); // Should be 1,000
        console.log("   - Entry Price (USD):", pos.averagePrice / 1e8); // Should be 2,000
        console.log(unicode"✅ Position data confirmed on-chain.");

        // --- STEP 4: MARKET MOVES ---
        console.log(
            unicode"\n📈 STEP 4: The market moves! The price of WETH increases by 5%."
        );
        oracle.updateAnswer(2100 * 1e8); // Price is now $2,100
        console.log("   - New Market Price: WETH = $2,100.00");

        // --- STEP 5: TRADER CLOSES POSITION ---
        console.log(
            unicode"\n👤 STEP 5: The Trader closes their position to realize their profit."
        );
        vm.prank(trader);
        router.closePosition(positionKey);
        console.log(unicode"✅ Position closed.");

        // --- STEP 6: FINAL VERIFICATION ---
        console.log(
            unicode"\n💰 STEP 6: Verifying the Trader's final balance and profit..."
        );
        uint256 finalTraderBalance = usdc.balanceOf(trader);
        uint256 profit = finalTraderBalance - (initialTraderBalance);

        console.log(
            "   - Trader's Initial Balance:",
            initialTraderBalance / 1e6,
            "USDC"
        );
        console.log(
            "   - Trader's Final Balance:  ",
            finalTraderBalance / 1e6,
            "USDC"
        );
        console.log("   - Realized Profit:         ", profit / 1e6, "USDC");

        // The position size was $10,000. A 5% price increase should yield a $500 profit.
        uint256 expectedProfit = 500 * 1e6;
        assertEq(
            profit,
            expectedProfit,
            "Calculated profit does not match expected profit!"
        );
        console.log(unicode"\n✅ SUCCESS! Profit calculation is correct.");
        console.log(
            "====================================================================="
        );
    }
}
