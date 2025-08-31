// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../interfaces/IRouter.sol";
import "../interfaces/IPositionManager.sol";
import "../interfaces/IVault.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract Router is IRouter, ReentrancyGuard {
    IPositionManager public positionManager;
    IVault public vault;
    IERC20 public usdc;

    constructor(address _vault, address _positionManager, address _usdc) {
        vault = IVault(_vault);
        positionManager = IPositionManager(_positionManager);
        usdc = IERC20(_usdc);
    }

    function openLongPosition(
        address _indexToken,
        uint256 _collateralAmount,
        uint256 _leverage
    ) external nonReentrant {
        usdc.transferFrom(msg.sender, address(this), _collateralAmount);

        usdc.approve(address(vault), _collateralAmount);

        positionManager.createPosition(
            msg.sender,
            _indexToken,
            _collateralAmount,
            _leverage,
            true
        );
    }

    function openShortPosition(
        address _indexToken,
        uint256 _collateralAmount,
        uint256 _leverage
    ) external nonReentrant {
        usdc.transferFrom(msg.sender, address(this), _collateralAmount);

        usdc.approve(address(vault), _collateralAmount);

        positionManager.createPosition(
            msg.sender,
            _indexToken,
            _collateralAmount,
            _leverage,
            false
        );
    }

    function closePosition(bytes32 _positionKey) external {
        positionManager.closePosition(msg.sender, _positionKey);
    }
}
