// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console} from "forge-std/Test.sol";
import {DeflationaryRebaseToken} from "../src/DeflationaryRebaseToken.sol";

/**
 * @title DeflationaryRebaseToken 测试套件
 * @notice 测试通缩 Rebase Token 的所有核心功能
 *
 * 测试覆盖：
 * - 部署 & 初始状态
 * - 余额查询（balanceOf）
 * - 转账（transfer）
 * - Rebase 通缩
 * - Rebase 后余额正确性
 * - Rebase 后转账正确性
 * - 多次 Rebase（复利通缩）
 * - 边界条件
 */
contract DeflationaryRebaseTokenTest is Test {
    DeflationaryRebaseToken public token;

    address public deployer = address(0x999);
    address public alice = address(0x1);
    address public bob = address(0x2);
    address public charlie = address(0x3);

    uint256 public constant INITIAL_SUPPLY = 100_000_000 * 1e18; // 1 亿
    uint256 public constant YEAR = 365 days;

    event Rebase(
        uint256 indexed rebaseCount,
        uint256 previousSupply,
        uint256 newSupply,
        uint256 timestamp
    );

    // ============ Setup ============

    function setUp() public {
        vm.prank(deployer);
        token = new DeflationaryRebaseToken("Deflationary Token", "DEF");
    }

    // ============================================================
    // 测试 1：部署 & 初始状态
    // ============================================================

    function test_Deployment_InitialSupply() public view {
        assertEq(token.totalSupply(), INITIAL_SUPPLY, "initial totalSupply = 100M");
    }

    function test_Deployment_DeployerBalance() public view {
        // 部署者持有全部初始代币
        assertEq(token.balanceOf(deployer), INITIAL_SUPPLY, "deployer has all tokens");
    }

    function test_Deployment_SharesEqualSupply() public view {
        // 初始时 shares == tokens（1:1）
        assertEq(token.totalShares(), INITIAL_SUPPLY, "totalShares = initial supply");
        assertEq(token.sharesOf(deployer), INITIAL_SUPPLY, "deployer shares = balance");
    }

    function test_Deployment_RebaseCountZero() public view {
        assertEq(token.rebaseCount(), 0);
    }

    // ============================================================
    // 测试 2：转账（rebase 前）
    // ============================================================

    function test_Transfer_BeforeRebase() public {
        uint256 amount = 10_000_000 * 1e18; // 10M tokens

        vm.prank(deployer);
        token.transfer(alice, amount);

        assertEq(token.balanceOf(alice), amount, "alice received 10M");
        assertEq(token.balanceOf(deployer), INITIAL_SUPPLY - amount, "deployer deducted");

        // rebase 前 shares == tokens
        assertEq(token.sharesOf(alice), amount, "shares = tokens before rebase");
    }

    function test_Transfer_ZeroAmount() public {
        vm.prank(deployer);
        token.transfer(alice, 0);
        // 应该不报错（虽然 0 转账通常会被 revert，但这里允许作为边界情况）
    }

    function test_Transfer_InsufficientBalance() public {
        vm.prank(alice);
        vm.expectRevert(); // ERC20: insufficient balance
        token.transfer(bob, 1 ether);
    }

    // ============================================================
    // 测试 3：Rebase（通缩）
    // ============================================================

    function test_Rebase_TooEarly_Reverts() public {
        vm.expectRevert("RebaseToken: too early");
        token.rebase();
    }

    function test_Rebase_ReducesSupplyByOnePercent() public {
        // 快进一年
        vm.warp(block.timestamp + YEAR);

        uint256 supplyBefore = token.totalSupply();
        token.rebase();
        uint256 supplyAfter = token.totalSupply();

        // 预期新供应量 = 100M × 0.99
        uint256 expected = (INITIAL_SUPPLY * (10_000 - 100)) / 10_000;
        assertEq(supplyAfter, expected, "supply = 99M after 1 year");

        // 验证减少了 1%
        uint256 decrease = supplyBefore - supplyAfter;
        assertEq(decrease, INITIAL_SUPPLY / 100, "decrease = 1% of initial");
    }

    function test_Rebase_EmitsEvent() public {
        vm.warp(block.timestamp + YEAR);
        // 注意：此时 block.timestamp 已经是 warped 后的值

        uint256 supplyBefore = token.totalSupply();
        uint256 expectedNew = (INITIAL_SUPPLY * (10_000 - 100)) / 10_000;
        uint256 expectedTimestamp = block.timestamp; // warped 后的时间戳

        vm.expectEmit(true, true, true, true);
        emit Rebase(1, supplyBefore, expectedNew, expectedTimestamp);
        token.rebase();
    }

    function test_Rebase_IncrementsCounter() public {
        vm.warp(block.timestamp + YEAR);
        token.rebase();
        assertEq(token.rebaseCount(), 1);

        vm.warp(block.timestamp + YEAR * 2);
        token.rebase();
        assertEq(token.rebaseCount(), 2);
    }

    // ============================================================
    // 测试 4：Rebase 后余额正确反映通缩
    // ============================================================

    function test_BalanceAfterRebase_AllHoldersDeflated() public {
        // Alice 和 Bob 各持有一部分代币
        uint256 aliceAmount = 40_000_000 * 1e18; // 40M
        uint256 bobAmount = 30_000_000 * 1e18;   // 30M
        // deployer 保留 30M

        vm.prank(deployer);
        token.transfer(alice, aliceAmount);
        vm.prank(deployer);
        token.transfer(bob, bobAmount);

        // 验证初始余额
        assertEq(token.balanceOf(alice), aliceAmount);
        assertEq(token.balanceOf(bob), bobAmount);
        assertEq(token.balanceOf(deployer), 30_000_000 * 1e18);

        // 快进一年 → rebase
        vm.warp(block.timestamp + YEAR);
        token.rebase();

        // 新供应量 = 99M
        assertEq(token.totalSupply(), 99_000_000 * 1e18);

        // Alice 应持有 40M × 0.99 = 39.6M
        uint256 expectedAlice = (aliceAmount * 99) / 100;
        assertEq(token.balanceOf(alice), expectedAlice, "alice: 39.6M after 1yr");

        // Bob 应持有 30M × 0.99 = 29.7M
        uint256 expectedBob = (bobAmount * 99) / 100;
        assertEq(token.balanceOf(bob), expectedBob, "bob: 29.7M after 1yr");

        // Deployer 应持有 30M × 0.99 = 29.7M
        uint256 expectedDeployer = (30_000_000 * 1e18 * 99) / 100;
        assertEq(token.balanceOf(deployer), expectedDeployer, "deployer: 29.7M");
    }

    function test_BalanceAfterRebase_SumEqualsTotalSupply() public {
        // Alice, Bob, Charlie 各持有不同数量
        vm.prank(deployer);
        token.transfer(alice, 50_000_000 * 1e18);
        vm.prank(deployer);
        token.transfer(bob, 30_000_000 * 1e18);
        vm.prank(deployer);
        token.transfer(charlie, 10_000_000 * 1e18);

        vm.warp(block.timestamp + YEAR);
        token.rebase();

        // 所有余额之和 = totalSupply
        uint256 sum = token.balanceOf(deployer)
            + token.balanceOf(alice)
            + token.balanceOf(bob)
            + token.balanceOf(charlie);

        assertEq(sum, token.totalSupply(), "sum of balances = totalSupply");
    }

    function test_SharesUnchangedAfterRebase() public {
        // Alice 拿到 10M tokens
        vm.prank(deployer);
        token.transfer(alice, 10_000_000 * 1e18);

        uint256 aliceSharesBefore = token.sharesOf(alice);
        uint256 totalSharesBefore = token.totalShares();

        vm.warp(block.timestamp + YEAR);
        token.rebase();

        // Rebase 不改变 shares！
        assertEq(token.sharesOf(alice), aliceSharesBefore, "shares unchanged");
        assertEq(token.totalShares(), totalSharesBefore, "totalShares unchanged");

        // 但 balanceOf 减少了
        assertLt(token.balanceOf(alice), 10_000_000 * 1e18, "balance decreased");
    }

    // ============================================================
    // 测试 5：Rebase 后转账正确性
    // ============================================================

    function test_TransferAfterRebase_CorrectShareConversion() public {
        // Alice 持有 10M tokens
        vm.prank(deployer);
        token.transfer(alice, 10_000_000 * 1e18);

        // rebase 后 alice 实际余额 = 9.9M
        vm.warp(block.timestamp + YEAR);
        token.rebase();

        uint256 aliceBalanceBefore = token.balanceOf(alice);
        uint256 bobBalanceBefore = token.balanceOf(bob);

        // Alice 向 Bob 转 1M tokens（rebase 后的 token 数量）
        uint256 transferAmount = 1_000_000 * 1e18;
        vm.prank(alice);
        token.transfer(bob, transferAmount);

        // 验证 Alice 余额减少（允许 1 wei 的精度误差）
        assertApproxEqAbs(
            token.balanceOf(alice),
            aliceBalanceBefore - transferAmount,
            2,
            "alice deducted ~1M"
        );

        // 验证 Bob 余额增加（允许 1 wei 的精度误差）
        // 原因：share 转换有整数除法，可能损失 1 wei 精度
        assertApproxEqAbs(
            token.balanceOf(bob),
            bobBalanceBefore + transferAmount,
            2,
            "bob received ~1M"
        );
    }

    function test_TransferAfterRebase_SumPreserved() public {
        vm.prank(deployer);
        token.transfer(alice, 20_000_000 * 1e18);
        vm.prank(deployer);
        token.transfer(bob, 20_000_000 * 1e18);

        vm.warp(block.timestamp + YEAR);
        token.rebase();

        uint256 sumBefore = token.balanceOf(alice) + token.balanceOf(bob);
        uint256 totalBefore = token.totalSupply();

        // Alice 转 1000 tokens 给 Bob
        vm.prank(alice);
        token.transfer(bob, 1000 * 1e18);

        uint256 sumAfter = token.balanceOf(alice) + token.balanceOf(bob);
        uint256 totalAfter = token.totalSupply();

        // 转账后两人余额之和不变
        assertApproxEqAbs(sumAfter, sumBefore, 1, "sum unchanged after transfer");
        assertEq(totalAfter, totalBefore, "totalSupply unchanged after transfer");
    }

    // ============================================================
    // 测试 6：多次 Rebase（复利通缩）
    // ============================================================

    function test_MultipleRebases_CompoundDeflation() public {
        uint256 expectedSupply = INITIAL_SUPPLY;

        for (uint256 year = 1; year <= 5; year++) {
            vm.warp(block.timestamp + YEAR * year);
            token.rebase();

            // 每年减少 1%（复利）
            expectedSupply = (expectedSupply * 99) / 100;
            assertApproxEqAbs(
                token.totalSupply(),
                expectedSupply,
                1,
                "compound deflation"
            );
        }

        // 第 5 年后: 100M × 0.99^5 ≈ 95,099,005
        assertEq(token.rebaseCount(), 5);
    }

    function test_MultipleRebases_UserBalance() public {
        // Alice 持有 10M
        vm.prank(deployer);
        token.transfer(alice, 10_000_000 * 1e18);

        uint256 expectedBalance = 10_000_000 * 1e18;

        for (uint256 year = 1; year <= 3; year++) {
            vm.warp(block.timestamp + YEAR * year);
            token.rebase();

            expectedBalance = (expectedBalance * 99) / 100;
            assertApproxEqAbs(
                token.balanceOf(alice),
                expectedBalance,
                1,
                "alice balance compound deflated"
            );
        }
    }

    function test_Rebase_OnlyOncePerYear() public {
        vm.warp(block.timestamp + YEAR);
        token.rebase(); // 第 1 次：成功

        // 同一时间再次 rebase → 应该 revert
        vm.expectRevert("RebaseToken: too early");
        token.rebase();

        // 不到一年 → revert
        vm.warp(block.timestamp + YEAR - 1);
        vm.expectRevert("RebaseToken: too early");
        token.rebase();

        // 满一年后 → 成功
        vm.warp(block.timestamp + YEAR * 2);
        token.rebase(); // 第 2 次：成功
    }

    // ============================================================
    // 测试 7：边界条件
    // ============================================================

    function test_SmallBalance_Precision() public {
        // Alice 只有 0.000001 token (10^12 wei)
        uint256 smallAmount = 1_000_000; // 10^12 wei = 0.000001 tokens

        vm.prank(deployer);
        token.transfer(alice, smallAmount);
        assertGt(token.balanceOf(alice), 0, "has non-zero balance");

        vm.warp(block.timestamp + YEAR);
        token.rebase();

        // 小余额在 rebase 后仍然非零且比例正确
        uint256 balanceAfter = token.balanceOf(alice);
        uint256 expected = (smallAmount * 99) / 100;
        assertApproxEqAbs(balanceAfter, expected, 1, "small balance correct after rebase");
    }

    function test_ZeroBalance_AfterRebase_StaysZero() public {
        assertEq(token.balanceOf(alice), 0);

        vm.warp(block.timestamp + YEAR);
        token.rebase();

        assertEq(token.balanceOf(alice), 0, "zero stays zero");
    }

    function test_SharesNeverDecrease_OnRebase() public {
        vm.prank(deployer);
        token.transfer(alice, 10_000_000 * 1e18);

        uint256 aliceSharesBefore = token.sharesOf(alice);

        // 3 次 rebase
        for (uint256 i = 1; i <= 3; i++) {
            vm.warp(block.timestamp + YEAR * i);
            token.rebase();
            assertEq(token.sharesOf(alice), aliceSharesBefore, "shares never change on rebase");
        }
    }

    function test_TimeUntilNextRebase() public view {
        // 刚部署时，距离下次 rebase 还有约 365 天
        uint256 remaining = token.timeUntilNextRebase();
        assertApproxEqAbs(remaining, YEAR, 10, "~365 days remaining");
    }

    function test_TimeUntilNextRebase_AfterRebase() public {
        vm.warp(block.timestamp + YEAR);
        token.rebase();

        // 刚 rebase 完，距离下次还有 365 天
        uint256 remaining = token.timeUntilNextRebase();
        assertApproxEqAbs(remaining, YEAR, 10, "~365 days after rebase");
    }

    function test_Rebase_MidYear() public {
        // 1.5年后调用 rebase（应该成功，因为距上次超过 365 天）
        vm.warp(block.timestamp + YEAR + 182 days);
        token.rebase();
        assertEq(token.rebaseCount(), 1);

        // 再等 0.5 年 → 总共 2 年过去，可以再次 rebase
        vm.warp(block.timestamp + YEAR);
        token.rebase();
        assertEq(token.rebaseCount(), 2);
    }
}
