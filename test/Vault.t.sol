// // SPDX-License-Identifier: MIT
// pragma solidity ^0.8.20;

// import "forge-std/Test.sol";
// import "../src/core/Vault.sol";

// // Mock GLP Token for testing
// contract MockGLP is IGLPToken {
//     mapping(address => uint256) public balanceOf;
//     uint256 public totalSupply;

//     function mint(address to, uint256 amount) external override {
//         totalSupply += amount;
//         balanceOf[to] += amount;
//     }

//     function burn(address from, uint256 amount) external override {
//         require(balanceOf[from] >= amount, "Insufficient balance");
//         totalSupply -= amount;
//         balanceOf[from] -= amount;
//     }
// }

// // Concrete implementation of Vault for testing
// contract TestVault is Vault {
//     constructor(
//         address _usdc,
//         address _weth,
//         address _glpToken
//     ) Vault(_usdc, _weth, _glpToken) {}
    
//     // Override abstract functions with simple implementations
//     function increasePosition(
//         address _token,
//         address _router,
//         uint256 _collateralAmount
//     ) external override {}
    
//     function decreasePosition(
//         address _token,
//         address _router,
//         uint256 _collateralAmount
//     ) external override {}
// }

// // Main Test Contract
// contract VaultTest is Test {
//     TestVault public vault;
//     MockGLP public glpToken;

//     // Test addresses and values
//     address public constant USDC = address(0x1);
//     address public constant WETH = address(0x2);
//     address public constant RANDOM_TOKEN = address(0x3);

//     address public user = makeAddr("user");
//     address public alice = makeAddr("alice");
//     address public bob = makeAddr("bob");

//     // Setup function runs before each test
//     function setUp() public {
//         // Deploy mock GLP token
//         glpToken = new MockGLP();

//         // Deploy the concrete TestVault contract
//         vault = new TestVault(
//             USDC,       // _usdc
//             WETH,       // _weth
//             address(glpToken) // _glpToken
//         );

//         // Label addresses for better error traces
//         vm.label(USDC, "USDC");
//         vm.label(WETH, "WETH");
//         vm.label(RANDOM_TOKEN, "RANDOM_TOKEN");
//         vm.label(address(vault), "Vault");
//         vm.label(address(glpToken), "GLP Token");
//     }

//     /*//////////////////////////////////////////////////////////////
//                         TEST 1: INITIALIZATION
//     //////////////////////////////////////////////////////////////*/

//     function test_Initialization_SetsStateVariablesCorrectly() public {
//         assertEq(vault.USDC(), USDC, "USDC address not set correctly");
//         assertEq(vault.WETH(), WETH, "WETH address not set correctly");
//         assertEq(vault.glpToken(), address(glpToken), "GLP token address not set correctly");

//         // Check whitelisting
//         assertTrue(vault.getIsWhitelistedToken(USDC), "USDC should be whitelisted");
//         assertTrue(vault.getIsWhitelistedToken(WETH), "WETH should be whitelisted");
//         assertFalse(vault.getIsWhitelistedToken(RANDOM_TOKEN), "Random token should not be whitelisted");

//         // Check initial balances are zero
//         assertEq(vault.getTokenBalance(USDC), 0, "Initial USDC balance should be 0");
//         assertEq(vault.getTokenBalance(WETH), 0, "Initial WETH balance should be 0");
//     }

//     /*//////////////////////////////////////////////////////////////
//                     TEST 2: ASSET WHITELISTING
//     //////////////////////////////////////////////////////////////*/

//     function test_deposit_whitelistedAsset() public {
//         uint256 depositAmount = 1000e6; // 1000 USDC (6 decimals)

//         // Mock the token transfer
//         deal(USDC, user, depositAmount);
//         vm.prank(user);
//         IERC20(USDC).approve(address(vault), depositAmount);

//         // Expect the deposit to succeed and emit an event
//         vm.expectEmit(true, true, true, true, address(vault));
//         emit LiquidityDeposited(user, USDC, depositAmount, 1000e18, 1000e18);

//         vm.prank(user);
//         vault.depositLiquidity(USDC, depositAmount);

//         // Check vault balance increased
//         assertEq(vault.getTokenBalance(USDC), depositAmount, "Vault USDC balance should increase");
//         // Check user received GLP
//         assertEq(glpToken.balanceOf(user), 1000e18, "User should receive 1000e18 GLP tokens");
//     }

//     function test_deposit_nonWhitelistedAsset_shouldRevert() public {
//         uint256 depositAmount = 1000e18;

//         deal(RANDOM_TOKEN, user, depositAmount);
//         vm.prank(user);
//         IERC20(RANDOM_TOKEN).approve(address(vault), depositAmount);

//         vm.expectRevert(abi.encodeWithSelector(Vault.TokenNotWhitelisted.selector, RANDOM_TOKEN));
//         vm.prank(user);
//         vault.depositLiquidity(RANDOM_TOKEN, depositAmount);
//     }

//     /*//////////////////////////////////////////////////////////////
//                 TEST 3: DEPOSIT LOGIC & SHARE CALCULATION
//     //////////////////////////////////////////////////////////////*/

//     function test_deposit_mintsCorrectGLPAmount() public {
//         // Test USDC deposit (6 decimals)
//         uint256 usdcDeposit = 500e6; // 500 USDC
//         deal(USDC, user, usdcDeposit);
//         vm.prank(user);
//         IERC20(USDC).approve(address(vault), usdcDeposit);

//         vm.prank(user);
//         vault.depositLiquidity(USDC, usdcDeposit);

//         // Should mint 500e18 GLP (500 * 1e18 / 1e6 = 500e18)
//         assertEq(glpToken.balanceOf(user), 500e18, "Incorrect GLP minted for USDC");

//         // Test WETH deposit (18 decimals)
//         uint256 wethDeposit = 1e18; // 1 WETH
//         deal(WETH, user, wethDeposit);
//         vm.prank(user);
//         IERC20(WETH).approve(address(vault), wethDeposit);

//         vm.prank(user);
//         vault.depositLiquidity(WETH, wethDeposit);

//         // Should mint 2000e18 GLP (1 * 2000 = 2000e18)
//         assertEq(glpToken.balanceOf(user), 500e18 + 2000e18, "Incorrect GLP minted for WETH");
//     }

//     function test_deposit_zeroAmount_shouldRevert() public {
//         deal(USDC, user, 1000e6);
//         vm.prank(user);
//         IERC20(USDC).approve(address(vault), 1000e6);

//         vm.expectRevert(Vault.InvalidAmount.selector);
//         vm.prank(user);
//         vault.depositLiquidity(USDC, 0);
//     }

//     /*//////////////////////////////////////////////////////////////
//                 TEST 4: WITHDRAWAL LOGIC & ASSET CALCULATION
//     //////////////////////////////////////////////////////////////*/

//     function test_withdraw_burnsGLPAndReturnsCorrectAssetAmount() public {
//         // First, deposit to get some GLP
//         uint256 depositAmount = 1000e6; // 1000 USDC
//         deal(USDC, user, depositAmount);
//         vm.startPrank(user);
//         IERC20(USDC).approve(address(vault), depositAmount);
//         vault.depositLiquidity(USDC, depositAmount);
//         vm.stopPrank();

//         uint256 initialGLPBalance = glpToken.balanceOf(user);
//         uint256 initialVaultBalance = vault.getTokenBalance(USDC);

//         // Withdraw half of the GLP
//         uint256 glpToBurn = initialGLPBalance / 2; // 500e18 GLP

//         vm.expectEmit(true, true, true, true, address(vault));
//         emit LiquidityWithdrawn(user, USDC, 500e6, glpToBurn, 500e18);

//         vm.prank(user);
//         vault.withdrawLiquidity(USDC, glpToBurn);

//         // Check GLP was burned
//         assertEq(glpToken.balanceOf(user), initialGLPBalance - glpToBurn, "GLP not burned correctly");
//         // Check vault balance decreased
//         assertEq(vault.getTokenBalance(USDC), initialVaultBalance - 500e6, "Vault balance not decreased correctly");
//         // Check user received USDC back
//         assertEq(IERC20(USDC).balanceOf(user), 500e6, "User did not receive correct USDC amount");
//     }

//     function test_withdraw_insufficientGLP_shouldRevert() public {
//         // User has no GLP
//         vm.expectRevert("Insufficient balance");
//         vm.prank(user);
//         vault.withdrawLiquidity(USDC, 100e18);
//     }

//     function test_withdraw_insufficientVaultBalance_shouldRevert() public {
//         // First, user deposits
//         uint256 depositAmount = 1000e6;
//         deal(USDC, user, depositAmount);
//         vm.prank(user);
//         IERC20(USDC).approve(address(vault), depositAmount);
//         vm.prank(user);
//         vault.depositLiquidity(USDC, depositAmount);

//         // Now, maliciously reduce the vault's balance
//         vm.prank(address(vault));
//         IERC20(USDC).transfer(address(0xdead), depositAmount);

//         // Now try to withdraw - should revert
//         vm.expectRevert(
//             abi.encodeWithSelector(Vault.InsufficientBalance.selector, 500e6, 0)
//         );
//         vm.prank(user);
//         vault.withdrawLiquidity(USDC, 500e18);
//     }

//     function test_withdraw_zeroGLPAmount_shouldRevert() public {
//         vm.expectRevert(Vault.InvalidGLPAmount.selector);
//         vm.prank(user);
//         vault.withdrawLiquidity(USDC, 0);
//     }

//     /*//////////////////////////////////////////////////////////////
//                 TEST 5: MULTI-ASSET SCENARIOS (ADVANCED)
//     //////////////////////////////////////////////////////////////*/

//     function test_multipleDeposits_maintainsFairValue() public {
//         // Alice deposits $1000 worth of USDC
//         uint256 aliceDeposit = 1000e6; // 1000 USDC
//         deal(USDC, alice, aliceDeposit);
//         vm.prank(alice);
//         IERC20(USDC).approve(address(vault), aliceDeposit);

//         vm.prank(alice);
//         vault.depositLiquidity(USDC, aliceDeposit);

//         uint256 aliceGLP = glpToken.balanceOf(alice);
//         assertEq(aliceGLP, 1000e18, "Alice should have 1000e18 GLP");

//         // Bob deposits 1 ETH, mocked at $2000
//         uint256 bobDeposit = 1e18; // 1 WETH
//         deal(WETH, bob, bobDeposit);
//         vm.prank(bob);
//         IERC20(WETH).approve(address(vault), bobDeposit);

//         vm.prank(bob);
//         vault.depositLiquidity(WETH, bobDeposit);

//         uint256 bobGLP = glpToken.balanceOf(bob);
//         assertEq(bobGLP, 2000e18, "Bob should have 2000e18 GLP (1 ETH * $2000)");

//         // Total GLP supply should be 3000e18
//         assertEq(glpToken.totalSupply(), 3000e18, "Total GLP supply should be 3000e18");

//         // Total Value Locked should be $3000
//         assertEq(vault.getTotalValueLocked(), 3000e18, "TVL should be $3000");

//         // Now, if Bob withdraws, he should get 1 WETH back for his 2000e18 GLP
//         vm.prank(bob);
//         vault.withdrawLiquidity(WETH, bobGLP);

//         assertEq(IERC20(WETH).balanceOf(bob), 1e18, "Bob should get his 1 WETH back");
//         assertEq(glpToken.balanceOf(bob), 0, "Bob's GLP should be burned");
//         assertEq(vault.getTokenBalance(WETH), 0, "Vault WETH balance should be zero");
//     }

//     /*//////////////////////////////////////////////////////////////
//                     TEST 6: EDGE CASES & ADDITIONAL COVERAGE
//     //////////////////////////////////////////////////////////////*/

//     function test_deposit_then_withdraw_full_cycle() public {
//         // Test a full deposit/withdraw cycle
//         uint256 depositAmount = 1234e6; // 1234 USDC
//         deal(USDC, user, depositAmount);
        
//         vm.startPrank(user);
//         IERC20(USDC).approve(address(vault), depositAmount);
        
//         // Deposit
//         vault.depositLiquidity(USDC, depositAmount);
//         uint256 glpReceived = glpToken.balanceOf(user);
        
//         // Withdraw everything
//         vault.withdrawLiquidity(USDC, glpReceived);
//         vm.stopPrank();

//         // User should end up with the same USDC amount
//         assertEq(IERC20(USDC).balanceOf(user), depositAmount, "User should get all USDC back");
//         assertEq(glpToken.balanceOf(user), 0, "All GLP should be burned");
//         assertEq(vault.getTokenBalance(USDC), 0, "Vault should be empty");
//     }

//     function test_getTotalValueLocked() public {
//         // Initially TVL should be 0
//         assertEq(vault.getTotalValueLocked(), 0, "Initial TVL should be 0");

//         // Deposit some USDC
//         uint256 usdcDeposit = 1500e6;
//         deal(USDC, user, usdcDeposit);
//         vm.prank(user);
//         IERC20(USDC).approve(address(vault), usdcDeposit);
//         vm.prank(user);
//         vault.depositLiquidity(USDC, usdcDeposit);

//         // TVL should be $1500
//         assertEq(vault.getTotalValueLocked(), 1500e18, "TVL should be $1500 after USDC deposit");

//         // Deposit some WETH
//         uint256 wethDeposit = 2e18; // 2 WETH
//         deal(WETH, user, wethDeposit);
//         vm.prank(user);
//         IERC20(WETH).approve(address(vault), wethDeposit);
//         vm.prank(user);
//         vault.depositLiquidity(WETH, wethDeposit);

//         // TVL should be $1500 + (2 * $2000) = $5500
//         assertEq(vault.getTotalValueLocked(), 5500e18, "TVL should be $5500 after both deposits");
//     }
// }