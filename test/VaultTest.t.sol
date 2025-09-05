// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {Vault} from "../src/core/Vault.sol";
import {Router} from "../src/core/Router.sol";
import {IGLPToken} from "../src/interfaces/IGLPToken.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {GLPToken} from "../src/tokens/GLPToken.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name, string memory symbol) ERC20(name, symbol) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract VaultTest is Test {
    Vault public vault;
    address public owner = makeAddr("owner");
    IERC20 public usdc;
    IERC20 public weth;
    GLPToken public glpToken;
    address public positionManager = makeAddr("positionManager");
    Router public router;
    address public alice = makeAddr("alice");
    address public bob = makeAddr("bob");

    function setUp() public {
        usdc = IERC20(address(new MockERC20("USD Coin", "USDC")));
        weth = IERC20(address(new MockERC20("Wrapped Ether", "WETH")));

        vm.startPrank(owner);
        glpToken = new GLPToken(owner);
        vault = new Vault(
            address(usdc), // usdc
            address(weth), // weth
            address(glpToken), // glpToken
            positionManager // positionManager
        );

        glpToken.transferOwnership(address(vault));

        router = new Router(address(vault), positionManager, address(usdc));
        vm.stopPrank();

        // deal some usdc to router & positionManager for testing
        deal(address(usdc), address(router), 1000 * 1e6);
        deal(address(usdc), positionManager, 1000 * 1e6);

        console.log("router usdc balance:", usdc.balanceOf(address(router)));
        console.log("positionManager usdc balance:", usdc.balanceOf(positionManager));

        // deal some usdc to alice & bob for testing

        deal(address(usdc), alice, 1000 * 1e6);
        deal(address(usdc), bob, 1000 * 1e6);

        console.log("alice usdc balance:", usdc.balanceOf(alice));
        console.log("bob usdc balance:", usdc.balanceOf(bob));
    }

    function test_correctInitialization() public view {
        // check correct initialization
        assertEq(vault.USDC(), address(usdc));
        assertEq(vault.WETH(), address(weth));
        assertEq(vault.glpToken(), address(glpToken));
        assertEq(vault.positionManager(), positionManager);
        assertTrue(vault.isWhitelistedToken(address(usdc)));
        assertTrue(vault.isWhitelistedToken(address(weth)));
    }

    function test_onlyOwnerCanSetPositionManager() public {
        // should revert if not owner
        vm.prank(address(0x4));
        vm.expectRevert();
        vault.setPositionManager(address(0x6));

        // should succeed if owner
        vm.prank(owner);
        vault.setPositionManager(address(0x4));
        assertEq(vault.positionManager(), address(0x4));
    }

    function test_increasePosition() public {
        uint256 amount = 10 * 1e6;
        // check revert if not position manager
        vm.prank(address(0x5));
        vm.expectRevert();
        vault.increasePosition(address(usdc), address(router), amount);

        // should succeed if position manager
        vm.prank(address(router));
        usdc.approve(address(vault), amount);
        vm.prank(positionManager);
        vault.increasePosition(address(usdc), address(router), amount);

        // check vault usdc balance increased
        assertGe(usdc.balanceOf(address(vault)), amount);
        assertGe(vault.tokenBalances(address(usdc)), amount);
    }

    function test_decreasePosition() public {
        uint256 amount = 10 * 1e6;
        // first increase position
        vm.prank(address(router));
        usdc.approve(address(vault), amount);
        vm.prank(positionManager);
        vault.increasePosition(address(usdc), address(router), amount);

        // check revert if not position manager
        vm.prank(address(0x5));
        vm.expectRevert();
        vault.decreasePosition(address(usdc), address(router), amount);

        // should succeed if position manager
        vm.prank(positionManager);
        vault.decreasePosition(address(usdc), address(router), amount);

        // check vault usdc balance decreased
        assertLe(usdc.balanceOf(address(vault)), 0);
        assertLe(vault.tokenBalances(address(usdc)), 0);
    }

    function test_depositLiquidity() public {
        uint256 amount = 10 * 1e6;
        uint256 expectedGlpToMint = (amount * 1e18) / 1e6; // since token is usdc

        console.log("alice usdc balance before deposit:", usdc.balanceOf(alice));
        console.log("alice glp balance before deposit:", glpToken.balanceOf(alice));

        console.log("vault usdc balance before deposit:", usdc.balanceOf(address(vault)));

        // should revert if not whitelisted token
        vm.prank(alice);
        vm.expectRevert();
        vault.depositLiquidity(address(0x4), amount);

        // should succeed if whitelisted token
        vm.prank(alice);
        usdc.approve(address(vault), amount);
        vm.prank(alice);
        vault.depositLiquidity(address(usdc), amount);

        console.log("alice usdc balance after deposit:", usdc.balanceOf(alice));
        console.log("alice glp balance after deposit:", glpToken.balanceOf(alice));

        console.log("vault usdc balance after deposit:", usdc.balanceOf(address(vault)));

        // check alice usdc balance decreased
        assertLe(usdc.balanceOf(alice), 1000 * 1e6 - amount);
        // check alice glp balance increased
        assertEq(glpToken.balanceOf(alice), expectedGlpToMint);
        // check vault usdc balance increased
        assertGe(usdc.balanceOf(address(vault)), amount);
        assertGe(vault.tokenBalances(address(usdc)), amount);
    }

    function test_withdrawLiquidity() public {
        uint256 depositAmount = 10 * 1e6;
        uint256 withdrawAmount = 10 * 1e6;
        uint256 expectedGlpToMint = (depositAmount * 1e18) / 1e6; // since token is usdc
        uint256 expectedTokenAmountToGet = (expectedGlpToMint * 1e6) / 1e18; // since token is usdc

        console.log("expectedGlpToMint:", expectedGlpToMint);
        console.log("expectedGlpToBurn:", expectedTokenAmountToGet);

        // first deposit liquidity
        vm.prank(alice);
        usdc.approve(address(vault), depositAmount);
        vm.prank(alice);
        vault.depositLiquidity(address(usdc), depositAmount);

        console.log("alice usdc balance before withdraw:", usdc.balanceOf(alice));
        console.log("alice glp balance before withdraw:", glpToken.balanceOf(alice));

        console.log("vault usdc balance before withdraw:", usdc.balanceOf(address(vault)));

        // should revert if not whitelisted token
        vm.prank(alice);
        vm.expectRevert();
        vault.withdrawLiquidity(address(0x6), withdrawAmount);

        // should revert if trying to withdraw more than deposited
        vm.prank(alice);
        vm.expectRevert();
        vault.withdrawLiquidity(address(usdc), expectedGlpToMint + 1);

        // should succeed if whitelisted token and amount is valid
        vm.prank(alice);
        vault.withdrawLiquidity(address(usdc), expectedGlpToMint); 

        console.log("alice usdc balance after withdraw:", usdc.balanceOf(alice));
        console.log("alice glp balance after withdraw:", glpToken.balanceOf(alice));

        console.log("vault usdc balance after withdraw:", usdc.balanceOf(address(vault)));

        // check alice usdc balance increased
        assertGe(usdc.balanceOf(alice), 1000 * 1e6 - depositAmount + withdrawAmount);
        // check alice glp balance decreased
        assertEq(glpToken.balanceOf(alice), 0);
        // check vault usdc balance decreased
        assertLe(usdc.balanceOf(address(vault)), depositAmount - withdrawAmount);
        assertLe(vault.tokenBalances(address(usdc)), depositAmount - withdrawAmount);
    }

    
}
