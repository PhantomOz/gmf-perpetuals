#### **[TEST-02] Full Test Coverage for `Vault.sol` (Liquidity Logic)**

* **Description:** The `Vault` is the treasury. Any flaw in its deposit or withdrawal logic could lead to the immediate loss of user funds. We need to test its math and access control with extreme prejudice.
* **Acceptance Criteria:**
    * [ ] **Initialization:** Test that the `Vault` deploys and correctly sets its state variables (e.g., `glpToken` address).
    * [ ] **Asset Whitelisting:**
        * [ ] `test_deposit_whitelistedAsset()`: Verify a user **can** deposit a whitelisted asset (e.g., mock `USDC`).
        * [ ] `test_deposit_nonWhitelistedAsset_shouldRevert()`: Verify that a deposit of an unapproved token **reverts**.
    * [ ] **Deposit Logic & Share Calculation:**
        * [ ] `test_deposit_mintsCorrectGLPAmount()`: Verify that a deposit of `X` assets results in the correct amount of `MLP` being minted to the user. This will require mocking the oracle price.
        * [ ] `test_deposit_zeroAmount_shouldRevert()`: Verify that depositing 0 tokens reverts or does nothing.
    * [ ] **Withdrawal Logic & Asset Calculation:**
        * [ ] `test_withdraw_burnsGLPAndReturnsCorrectAssetAmount()`: Verify that burning `Y` `MLP` tokens returns the correct amount of the underlying asset to the user.
        * [ ] `test_withdraw_insufficientGLP_shouldRevert()`: Verify a user cannot withdraw more assets than their `MLP` share represents.
    * [ ] **Multi-Asset Scenarios (Advanced):**
        * [ ] `test_multipleDeposits_maintainsFairValue()`: Test a scenario where Alice deposits $1000 of USDC, then Bob deposits 1 ETH (mocked at $2000). The amount of `MLP` minted to Bob should be twice that of Alice.


