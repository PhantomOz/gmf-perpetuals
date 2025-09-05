// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "forge-std/console.sol";
import "../src/core/PositionManager.sol";
import "../src/interfaces/IPositionManager.sol";
import "../src/interfaces/IVault.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockVault is IVault {
    mapping(address => uint256) public tokenBalances;
    mapping(address => bool) public whitelistedTokens;
    mapping(address => uint256) public userGLPBalances;
    uint256 public totalValueLocked;
    
    constructor() {
        // Whitelist common tokens for testing
        whitelistedTokens[address(0x3)] = true; // USDC
        whitelistedTokens[address(0x2)] = true; // WETH
    }
    
    function depositLiquidity(address _token, uint256 _amount) external {
        if (!whitelistedTokens[_token]) revert TokenNotWhitelisted(_token);
        if (_amount == 0) revert InvalidAmount();
        
        tokenBalances[_token] += _amount;
        userGLPBalances[msg.sender] += _amount; // Simplified 1:1 ratio
        totalValueLocked += _amount;
        
        emit LiquidityDeposited(msg.sender, _token, _amount, _amount, _amount);
    }
    
    function withdrawLiquidity(address _token, uint256 _glpAmount) external {
        if (!whitelistedTokens[_token]) revert TokenNotWhitelisted(_token);
        if (_glpAmount == 0) revert InvalidGLPAmount();
        if (userGLPBalances[msg.sender] < _glpAmount) 
            revert InsufficientBalance(_glpAmount, userGLPBalances[msg.sender]);
        if (tokenBalances[_token] < _glpAmount)
            revert InsufficientBalance(_glpAmount, tokenBalances[_token]);
        
        tokenBalances[_token] -= _glpAmount;
        userGLPBalances[msg.sender] -= _glpAmount;
        totalValueLocked -= _glpAmount;
        
        emit LiquidityWithdrawn(msg.sender, _token, _glpAmount, _glpAmount, _glpAmount);
    }
    
    function increasePosition(
        address _token,
        address _router,
        uint256 _collateralAmount
    ) external {
        tokenBalances[_token] += _collateralAmount;
        totalValueLocked += _collateralAmount;
    }
    
    function decreasePosition(
        address _token,
        address _router,
        uint256 _collateralAmount
    ) external {
        if (tokenBalances[_token] >= _collateralAmount) {
            tokenBalances[_token] -= _collateralAmount;
            totalValueLocked -= _collateralAmount;
        }
    }
    
    function getTokenBalance(address _token) external view returns (uint256 balance) {
        return tokenBalances[_token];
    }
    
    function getTotalValueLocked() external view returns (uint256 totalValue) {
        return totalValueLocked;
    }
    
    function getIsWhitelistedToken(address _token) external view returns (bool isWhitelisted) {
        return whitelistedTokens[_token];
    }
    
    // Helper functions for testing
    function setWhitelistedToken(address _token, bool _whitelisted) external {
        whitelistedTokens[_token] = _whitelisted;
    }
    
    function getUserGLPBalance(address _user) external view returns (uint256) {
        return userGLPBalances[_user];
    }
}

contract MockPriceFeed is AggregatorV3Interface {
    int256 public price;
    uint8 public decimals;
    
    constructor(int256 _price, uint8 _decimals) {
        price = _price;
        decimals = _decimals;
    }
    
    function latestRoundData() external view returns (
        uint80 roundId,
        int256 answer,
        uint256 startedAt,
        uint256 updatedAt,
        uint80 answeredInRound
    ) {
        return (1, price, block.timestamp, block.timestamp, 1);
    }
    
    function setPrice(int256 _price) external {
        price = _price;
    }
    
    function description() external pure returns (string memory) {
        return "Mock Price Feed";
    }
    
    function version() external pure returns (uint256) {
        return 1;
    }
    
    function getRoundData(uint80) external view returns (
        uint80 roundId,
        int256 answer,
        uint256 startedAt,
        uint256 updatedAt,
        uint80 answeredInRound
    ) {
        return (1, price, block.timestamp, block.timestamp, 1);
    }
}

contract PositionManagerTest is Test {
    PositionManager public positionManager;
    MockVault public vault;
    MockPriceFeed public wethPriceFeed;
    MockPriceFeed public usdcPriceFeed;
    
    address public router = address(0x1);
    address public weth = address(0x2);
    address public usdc = address(0x3);
    address public user = address(0x4);
    address public notRouter = address(0x5);
    
    // Price constants (with 8 decimals for Chainlink feeds)
    int256 constant WETH_PRICE = 2000e8; // $2000
    int256 constant USDC_PRICE = 1e8; // $1
    
    // Position constants
    uint256 constant COLLATERAL_AMOUNT = 1000e18; // $1000
    uint256 constant LEVERAGE = 2e18; // 2x leverage
    uint256 constant EXPECTED_SIZE = 2000e18; // $2000
    
    event PositionCreated(bytes32 key, PositionManager.Position position);
    event PositionClosed(bytes32 key, int256 pnl);
    
    function setUp() public {
        // Deploy mocks
        vault = new MockVault();
        wethPriceFeed = new MockPriceFeed(WETH_PRICE, 8);
        usdcPriceFeed = new MockPriceFeed(USDC_PRICE, 8);
        
        // Deploy PositionManager
        positionManager = new PositionManager(
            address(vault),
            router,
            weth,
            usdc,
            address(wethPriceFeed),
            address(usdcPriceFeed)
        );
    }
    
    function testConstructor() public {
        assertEq(address(positionManager.vault()), address(vault));
        assertEq(positionManager.router(), router);
        assertEq(positionManager.weth(), weth);
        assertEq(positionManager.usdc(), usdc);
        assertEq(positionManager.priceFeeds(weth), address(wethPriceFeed));
        assertEq(positionManager.priceFeeds(usdc), address(usdcPriceFeed));
    }
    
    function testCreatePositionLong() public {
        vm.startPrank(router);
        
        // Expect PositionCreated event
        bytes32 expectedKey = keccak256(abi.encodePacked(user, weth, true));
        
        vm.expectEmit(true, false, false, true);
        emit PositionCreated(expectedKey, PositionManager.Position({
            indexToken: weth,
            size: EXPECTED_SIZE,
            collateral: COLLATERAL_AMOUNT,
            averagePrice: uint256(WETH_PRICE),
            entryFundingRate: 0,
            reserveAmount: 0,
            pnl: 0,
            lastUpdatedAt: block.timestamp,
            isLong: true
        }));
        
        positionManager.createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        // Verify position was created correctly
        PositionManager.Position memory position = positionManager.getPosition(user, weth, true);
        assertEq(position.indexToken, weth);
        assertEq(position.size, EXPECTED_SIZE);
        assertEq(position.collateral, COLLATERAL_AMOUNT);
        assertEq(position.averagePrice, uint256(WETH_PRICE));
        assertEq(position.entryFundingRate, 0);
        assertEq(position.reserveAmount, 0);
        assertEq(position.pnl, 0);
        assertEq(position.lastUpdatedAt, block.timestamp);
        assertTrue(position.isLong);
        
        // Verify vault interaction
        assertEq(vault.getTokenBalance(usdc), COLLATERAL_AMOUNT);
        assertEq(vault.getTotalValueLocked(), COLLATERAL_AMOUNT);
        
        vm.stopPrank();
    }
    
    function testCreatePositionShort() public {
        vm.startPrank(router);
        
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, false);
        
        PositionManager.Position memory position = positionManager.getPosition(user, weth, false);
        assertEq(position.indexToken, weth);
        assertEq(position.size, EXPECTED_SIZE);
        assertEq(position.collateral, COLLATERAL_AMOUNT);
        assertEq(position.averagePrice, uint256(WETH_PRICE));
        assertFalse(position.isLong);
        
        vm.stopPrank();
    }
    
    function testCreatePositionRevertNotRouter() public {
        vm.startPrank(notRouter);
        
        vm.expectRevert("PositionManager: Forbidden");
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        vm.stopPrank();
    }
    
    function testCreatePositionRevertUnsupportedAsset() public {
        vm.startPrank(router);
        
        address unsupportedToken = address(0x999);
        vm.expectRevert("PositionManager: Unsupported asset");
        IPositionManager(positionManager).createPosition(user, unsupportedToken, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        vm.stopPrank();
    }
    
    function testCreatePositionRevertZeroCollateral() public {
        vm.startPrank(router);
        
        vm.expectRevert("PositionManager: Collateral cannot be zero");
        IPositionManager(positionManager).createPosition(user, weth, 0, LEVERAGE, true);
        
        vm.stopPrank();
    }
    
    function testCreatePositionRevertAlreadyExists() public {
        vm.startPrank(router);
        
        // Create first position
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        // Try to create same position again
        vm.expectRevert("PositionManager: Position already exists");
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        vm.stopPrank();
    }
    
    function testClosePositionProfitLong() public {
        vm.startPrank(router);
        
        // Create position at $2000
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        
        // Price increases to $2200 (+10%)
        wethPriceFeed.setPrice(2200e8);
        
        // Expected PnL calculation:
        // pnl = (size * price_diff) / entry_price
        // pnl = (2000e18 * 200e8) / 2000e8 = 200e18
        int256 expectedPnl = 200e18;
        
        vm.expectEmit(true, false, false, true);
        emit PositionClosed(key, expectedPnl);
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        assertEq(actualPnl, expectedPnl);
        
        // Verify position was deleted
        PositionManager.Position memory position = positionManager.getPosition(user, weth, true);
        assertEq(position.size, 0);
        
        vm.stopPrank();
    }
    
    function testClosePositionLossLong() public {
        vm.startPrank(router);
        
        // Create position at $2000
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        
        // Price decreases to $1800 (-10%)
        wethPriceFeed.setPrice(1800e8);
        
        // Expected PnL calculation:
        // pnl = (size * price_diff) / entry_price
        // pnl = (2000e18 * (-200e8)) / 2000e8 = -200e18
        int256 expectedPnl = -200e18;
        
        vm.expectEmit(true, false, false, true);
        emit PositionClosed(key, expectedPnl);
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        assertEq(actualPnl, expectedPnl);
        
        vm.stopPrank();
    }
    
    function testClosePositionProfitShort() public {
        vm.startPrank(router);
        
        // Create short position at $2000
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, false);
        bytes32 key = keccak256(abi.encodePacked(user, weth, false));
        
        // Price decreases to $1800 (-10%) - profitable for short
        wethPriceFeed.setPrice(1800e8);
        
        // Expected PnL for short (inverted price diff):
        // pnl = (size * (-price_diff)) / entry_price
        // pnl = (2000e18 * (-(1800e8 - 2000e8))) / 2000e8 = 200e18
        int256 expectedPnl = 200e18;
        
        vm.expectEmit(true, false, false, true);
        emit PositionClosed(key, expectedPnl);
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        assertEq(actualPnl, expectedPnl);
        
        vm.stopPrank();
    }
    
    function testClosePositionLossShort() public {
        vm.startPrank(router);
        
        // Create short position at $2000
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, false);
        bytes32 key = keccak256(abi.encodePacked(user, weth, false));
        
        // Price increases to $2200 (+10%) - loss for short
        wethPriceFeed.setPrice(2200e8);
        
        // Expected PnL for short (inverted price diff):
        // pnl = (size * (-price_diff)) / entry_price
        // pnl = (2000e18 * (-(2200e8 - 2000e8))) / 2000e8 = -200e18
        int256 expectedPnl = -200e18;
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        assertEq(actualPnl, expectedPnl);
        
        vm.stopPrank();
    }
    
    function testClosePositionFullLiquidation() public {
        vm.startPrank(router);
        
        // Create position with $1000 collateral
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        
        // Price drops by 50% - creates loss >= collateral
        wethPriceFeed.setPrice(1000e8);
        
        // Expected PnL: -1000e18 (loss equals collateral)
        int256 expectedPnl = -1000e18;
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        assertEq(actualPnl, expectedPnl);
        
        vm.stopPrank();
    }
    
    function testClosePositionRevertNotRouter() public {
        vm.startPrank(router);
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        vm.stopPrank();
        
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        
        vm.startPrank(notRouter);
        vm.expectRevert("PositionManager: Forbidden");
        IPositionManager(positionManager).closePosition(user, key);
        vm.stopPrank();
    }
    
    function testClosePositionRevertNonExistent() public {
        vm.startPrank(router);
        
        bytes32 fakeKey = keccak256(abi.encodePacked(user, weth, true));
        vm.expectRevert("PositionManager: Position does not exist");
        IPositionManager(positionManager).closePosition(user, fakeKey);
        
        vm.stopPrank();
    }
    
    function testGetPosition() public {
        vm.startPrank(router);
        
        // Create position
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        // Test getPosition function
        PositionManager.Position memory position = positionManager.getPosition(user, weth, true);
        assertEq(position.indexToken, weth);
        assertEq(position.size, EXPECTED_SIZE);
        assertEq(position.collateral, COLLATERAL_AMOUNT);
        assertEq(position.averagePrice, uint256(WETH_PRICE));
        assertTrue(position.isLong);
        
        // Test non-existent position
        PositionManager.Position memory nonExistent = positionManager.getPosition(user, weth, false);
        assertEq(nonExistent.size, 0);
        
        vm.stopPrank();
    }
    
    function testUpdateFunding() public {
        // This is a placeholder function, so just test it doesn't revert
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        IPositionManager(positionManager).updateFunding(key);
        // Function should complete without reverting
    }
    
    function testMultiplePositions() public {
        vm.startPrank(router);
        
        address user2 = address(0x6);
        
        // Create multiple positions
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, false);
        IPositionManager(positionManager).createPosition(user2, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        
        // Verify all positions exist and are different
        PositionManager.Position memory longPos = positionManager.getPosition(user, weth, true);
        PositionManager.Position memory shortPos = positionManager.getPosition(user, weth, false);
        PositionManager.Position memory user2Pos = positionManager.getPosition(user2, weth, true);
        
        assertTrue(longPos.isLong);
        assertFalse(shortPos.isLong);
        assertTrue(user2Pos.isLong);
        
        assertEq(longPos.size, EXPECTED_SIZE);
        assertEq(shortPos.size, EXPECTED_SIZE);
        assertEq(user2Pos.size, EXPECTED_SIZE);
        
        vm.stopPrank();
    }
    
    function testFuzzCreatePosition(uint256 collateral, uint256 leverage) public {
        // Bound inputs to reasonable ranges
        collateral = bound(collateral, 1e18, 1000000e18); // $1 to $1M
        leverage = bound(leverage, 1e18, 100e18); // 1x to 100x
        
        vm.startPrank(router);
        
        IPositionManager(positionManager).createPosition(user, weth, collateral, leverage, true);
        
        PositionManager.Position memory position = positionManager.getPosition(user, weth, true);
        assertEq(position.size, (collateral * leverage) / 1e18);
        assertEq(position.collateral, collateral);
        
        vm.stopPrank();
    }
    
    function testFuzzPnLCalculation(int256 priceChange) public {
        // Bound price change to reasonable range (-90% to +1000%)
        priceChange = bound(priceChange, -1800e8, 20000e8);
        
        vm.startPrank(router);
        
        // Create position
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        
        // Change price
        int256 newPrice = WETH_PRICE + priceChange;
        if (newPrice <= 0) return; // Skip invalid prices
        
        wethPriceFeed.setPrice(newPrice);
        
        int256 actualPnl = IPositionManager(positionManager).closePosition(user, key);
        
        // Calculate expected PnL manually
        int256 expectedPnl = (int256(EXPECTED_SIZE) * priceChange) / WETH_PRICE;
        assertEq(actualPnl, expectedPnl);
        
        vm.stopPrank();
    }
    
    function testReentrancyProtection() public {
        // Note: This is a basic test. A more comprehensive reentrancy test
        // would require a malicious contract that attempts reentrancy
        vm.startPrank(router);
        
        // These calls should work normally (no reentrancy)
        IPositionManager(positionManager).createPosition(user, weth, COLLATERAL_AMOUNT, LEVERAGE, true);
        bytes32 key = keccak256(abi.encodePacked(user, weth, true));
        IPositionManager(positionManager).closePosition(user, key);
        
        vm.stopPrank();
    }
    
    function testVaultErrorHandling() public {
        // Test vault custom errors (though PositionManager doesn't directly call deposit/withdraw)
        vm.expectRevert(abi.encodeWithSelector(IVault.InvalidAmount.selector));
        vault.depositLiquidity(usdc, 0);
        
        // Test non-whitelisted token
        address invalidToken = address(0x999);
        vm.expectRevert(abi.encodeWithSelector(IVault.TokenNotWhitelisted.selector, invalidToken));
        vault.depositLiquidity(invalidToken, 1000e18);
        
        // Test insufficient balance withdrawal
        vm.expectRevert(abi.encodeWithSelector(IVault.InvalidGLPAmount.selector));
        vault.withdrawLiquidity(usdc, 0);
    }
    
    function testVaultLiquidityOperations() public {
        // Test basic vault operations to ensure mock works correctly
        
        // Deposit liquidity
        vault.depositLiquidity(usdc, 1000e18);
        assertEq(vault.getTokenBalance(usdc), 1000e18);
        assertEq(vault.getTotalValueLocked(), 1000e18);
        assertEq(vault.getUserGLPBalance(address(this)), 1000e18);
        
        // Withdraw liquidity
        vault.withdrawLiquidity(usdc, 500e18);
        assertEq(vault.getTokenBalance(usdc), 500e18);
        assertEq(vault.getTotalValueLocked(), 500e18);
        assertEq(vault.getUserGLPBalance(address(this)), 500e18);
    }
}