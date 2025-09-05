// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../interfaces/IPositionManager.sol";
import "../interfaces/IVault.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/**
 * @title PositionManager
 * @notice Manages perpetual trading positions for the GMF Perpetuals protocol
 * @dev Handles position creation, closing, and PnL calculations with Chainlink price feeds
 * @author GMF Perpetuals Team
 */
contract PositionManager is IPositionManager, Ownable, ReentrancyGuard {
    /// @notice The Vault contract that manages collateral and reserves
    IVault public vault;

    /// @notice The Router contract that can call position management functions
    address public router;

    /// @notice WETH token address for supported trading pairs
    address public weth;

    /// @notice USDC token address used as collateral
    address public usdc;

    /// @notice Mapping of position keys to Position structs
    mapping(bytes32 => Position) public positions;

    /// @notice Mapping of token addresses to their Chainlink price feed addresses
    mapping(address => address) public priceFeeds;

    /**
     * @notice Position struct containing all relevant position data
     * @param indexToken The token being traded (e.g., WETH)
     * @param size The size of the position in USD (collateral * leverage)
     * @param collateral The amount of collateral in USD backing the position
     * @param averagePrice The entry price of the position (with price feed decimals)
     * @param entryFundingRate Placeholder for future funding rate mechanics
     * @param reserveAmount The amount of the asset reserved in the Vault for this position
     * @param pnl Realized PnL, can be negative
     * @param lastUpdatedAt Timestamp of the last update
     * @param isLong Direction of the position (true for long, false for short)
     */
    struct Position {
        address indexToken;
        uint256 size; // The size of the position in USD (collateral * leverage)
        uint256 collateral; // The amount of collateral in USD backing the position
        uint256 averagePrice; // The entry price of the position (with price feed decimals)
        uint256 entryFundingRate; // Placeholder for future funding rate mechanics
        uint256 reserveAmount; // The amount of the asset reserved in the Vault for this position
        int256 pnl; // Realized PnL, can be negative
        uint256 lastUpdatedAt; // Timestamp of the last update
        bool isLong; // Direction of the position
    }

    /**
     * @notice Emitted when a new position is created
     * @param key The unique position key
     * @param position The created position data
     */
    event PositionCreated(bytes32 key, Position position);

    /**
     * @notice Emitted when a position is closed
     * @param key The unique position key
     * @param pnl The final PnL of the closed position
     */
    event PositionClosed(bytes32 key, int256 pnl);

    /**
     * @notice Constructor to initialize the PositionManager
     * @param _vault The address of the Vault contract
     * @param _router The address of the Router contract
     * @param _weth The address of the WETH token
     * @param _usdc The address of the USDC token
     * @param _wethPriceFeed The address of the WETH Chainlink price feed
     * @param _usdcPriceFeed The address of the USDC Chainlink price feed
     */
    constructor(
        address _vault,
        address _router,
        address _weth,
        address _usdc,
        address _wethPriceFeed,
        address _usdcPriceFeed
    ) Ownable(msg.sender) {
        vault = IVault(_vault);
        router = _router;
        weth = _weth;
        usdc = _usdc;
        priceFeeds[weth] = _wethPriceFeed;
        priceFeeds[usdc] = _usdcPriceFeed;
    }

    /**
     * @notice Creates a new trading position
     * @dev Only callable by the router contract. Currently only supports WETH trading.
     * @param _account The address of the position owner
     * @param _collateralAmount The amount of collateral in USD (with 18 decimals)
     * @param _leverage The leverage multiplier (with 18 decimals)
     * @param _isLong True for long position, false for short position
     * @param _indexToken The token to trade (must be WETH)
     */
    function createPosition(
        address _account,
        address _indexToken,
        uint256 _collateralAmount,
        uint256 _leverage,
        bool _isLong
    ) external nonReentrant {
        require(msg.sender == router, "PositionManager: Forbidden");
        require(_indexToken == weth, "PositionManager: Unsupported asset");
        require(
            _collateralAmount > 0,
            "PositionManager: Collateral cannot be zero"
        );

        bytes32 key = _getPositionKey(_account, _indexToken, _isLong);
        require(
            positions[key].size == 0,
            "PositionManager: Position already exists"
        );

        uint256 price = _getPrice(_indexToken);

        uint256 size = (_collateralAmount * _leverage);

        vault.increasePosition(usdc, router, _collateralAmount);

        positions[key] = Position({
            indexToken: _indexToken,
            size: size,
            collateral: _collateralAmount,
            averagePrice: price,
            entryFundingRate: 0,
            reserveAmount: 0,
            pnl: 0,
            lastUpdatedAt: block.timestamp,
            isLong: _isLong
        });

        emit PositionCreated(key, positions[key]);
    }

    /**
     * @notice Closes an existing trading position and calculates PnL
     * @dev Only callable by the router contract. Handles both profitable and loss scenarios.
     * @param _account The address of the position owner
     * @param _positionKey The unique key identifying the position to close
     * @return pnl The final PnL of the closed position (can be negative)
     */
    function closePosition(
        address _account,
        bytes32 _positionKey
    ) external nonReentrant returns (int256) {
        require(msg.sender == router, "PositionManager: Forbidden");
        Position storage position = positions[_positionKey];
        require(position.size > 0, "PositionManager: Position does not exist");

        uint256 currentPrice = _getPrice(position.indexToken);

        int256 priceDiff = int256(currentPrice) - int256(position.averagePrice);
        if (!position.isLong) {
            priceDiff = -priceDiff; // Invert for shorts
        }

        // Calculate PnL with 18 decimals of precision
        int256 pnl = (int256(position.size) * priceDiff) /
            int256(position.averagePrice);

        uint256 collateral = position.collateral;
        if (pnl > 0) {
            vault.decreasePosition(usdc, _account, collateral + uint256(pnl));
        } else {
            uint256 loss = uint256(-pnl);
            if (loss >= collateral) {
                // Full liquidation scenario (though we don't have liquidators)
                // The Vault keeps the entire collateral. User gets 0 back.
            } else {
                vault.decreasePosition(usdc, _account, collateral - loss);
            }
        }

        delete positions[_positionKey];

        emit PositionClosed(_positionKey, pnl);

        return pnl;
    }

    /**
     * @notice Updates funding rates for a position (placeholder for future implementation)
     * @dev This function will be called by the FundingRateManager in future versions
     * @param _positionKey The unique key identifying the position to update
     */
    function updateFunding(bytes32 _positionKey) external {
        // TODO: Implement funding rate application logic in V2
    }

    function setRouter(address _router) external onlyOwner {
        router = _router;
    }

    /**
     * @notice A view function to allow users and UIs to easily query an open position.
     * @dev It reconstructs the position key on-chain and returns the corresponding struct.
     * @param _account The user's account.
     * @param _indexToken The asset of the position (e.g., WETH).
     * @param _isLong The direction of the position.
     * @return A Position struct containing all data for the open position.
     */
    function getPosition(
        address _account,
        address _indexToken,
        bool _isLong
    ) external view returns (Position memory) {
        bytes32 key = _getPositionKey(_account, _indexToken, _isLong);
        return positions[key];
    }

    /**
     * @notice Generates a unique key for a position based on account, token, and direction
     * @param _account The address of the position owner
     * @param _indexToken The token being traded
     * @param _isLong True for long position, false for short position
     * @return A unique bytes32 key for the position
     */
    function _getPositionKey(
        address _account,
        address _indexToken,
        bool _isLong
    ) private pure returns (bytes32) {
        return keccak256(abi.encodePacked(_account, _indexToken, _isLong));
    }

    /**
     * @notice Retrieves the current price of a token from its Chainlink price feed
     * @param _token The address of the token to get the price for
     * @return The current price of the token from the price feed
     */
    function _getPrice(address _token) internal view returns (uint256) {
        AggregatorV3Interface _priceFeed = AggregatorV3Interface(
            priceFeeds[_token]
        );
        (, int256 _price, , , ) = _priceFeed.latestRoundData();
        return uint256(_price);
    }
}
