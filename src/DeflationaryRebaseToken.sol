// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title DeflationaryRebaseToken — 通缩型 Rebase Token
 * @notice 基于 Shares 模型的通缩 ERC20 代币
 *
 * ============================================================
 * 核心机制：Shares 模型（份额模型）
 * ============================================================
 *
 * 传统 ERC20：
 *   用户余额直接存储在 _balances[user]，转账时直接加减
 *
 * Rebase Token（本合约）：
 *   用户持有的是"份额"（shares），而非直接持有 Token。
 *   Token 数量 = 份额 × 总供应量 / 总份额
 *
 *   balanceOf(user) = shares[user] × currentTotalSupply / totalShares
 *
 *   当 rebase() 发生时，currentTotalSupply 减少 1%，但 totalShares 不变。
 *   → 每份份额对应的 Token 变少
 *   → 所有用户的余额自动按比例减少
 *
 * ============================================================
 * 通缩模型
 * ============================================================
 *
 * - 初始发行量：1 亿（100,000,000 tokens）
 * - 通缩率：每年 1%（当前总供应量的 99% 保留）
 * - 每 365 天可调用一次 rebase()
 * - 通缩是复利的：第 n 年供应量 = 1亿 × (0.99)^n
 *
 * 示例：
 *   第 0 年（初始）：100,000,000 tokens
 *   第 1 年 rebase 后：99,000,000 tokens
 *   第 2 年 rebase 后：98,010,000 tokens
 *   第 10 年 rebase 后：~90,438,000 tokens
 *
 * ============================================================
 * 为什么要用 Shares 模型？
 * ============================================================
 *
 * 如果不用 shares，通缩时需要遍历所有用户更新余额 → O(n) gas。
 * 用 shares 模型，一次 rebase 只需要 O(1) gas（只改 currentTotalSupply）。
 *
 * 这也是 Ampleforth、Lido stETH、Aave aToken 等 rebase token 的核心设计。
 *
 * ============================================================
 * 继承说明
 * ============================================================
 *
 * 本合约继承 OpenZeppelin ERC20，但重写了关键函数：
 * - totalSupply() → 返回通缩后的当前总供应量
 * - balanceOf()  → 按份额比例计算实际余额
 * - _update()    → 在内部用份额进行记账
 *
 * OZ v5 中所有代币变动（mint/burn/transfer）都通过 _update() 完成，
 * 因此只需重写 _update() 即可拦截所有余额变更。
 */
contract DeflationaryRebaseToken is ERC20 {
    // ============ 常量 ============

    /// @dev 初始发行量：1 亿（带 18 位精度）
    uint256 public constant INITIAL_SUPPLY = 100_000_000 * 1e18;

    /// @dev 通缩率（基点）：100 = 1%
    uint256 public constant DEFLATION_BPS = 100;

    /// @dev 基点分母
    uint256 public constant BPS_DENOMINATOR = 10_000;

    /// @dev 两次 rebase 之间的最小时间间隔（365 天）
    uint256 public constant REBASE_INTERVAL = 365 days;

    // ============ 状态变量 ============

    /// @dev 总份额数（只在 mint/burn 时变化，rebase 不变）
    uint256 private _totalShares;

    /// @dev 每个地址持有的份额数
    mapping(address => uint256) private _shares;

    /// @dev 当前总供应量（rebase 时减少，代表通缩后的总量）
    uint256 private _currentTotalSupply;

    /// @dev 上次 rebase 的时间戳
    uint256 public lastRebaseTime;

    /// @dev 已执行的 rebase 次数
    uint256 public rebaseCount;

    // ============ 事件 ============

    event Rebase(
        uint256 indexed rebaseCount,
        uint256 previousSupply,
        uint256 newSupply,
        uint256 timestamp
    );

    // ============ 构造函数 ============

    /**
     * @param name_  代币名称
     * @param symbol_ 代币符号
     */
    constructor(string memory name_, string memory symbol_)
        ERC20(name_, symbol_)
    {
        // 初始时 totalShares = currentTotalSupply（1:1 映射）
        _currentTotalSupply = INITIAL_SUPPLY;
        _totalShares = INITIAL_SUPPLY;
        lastRebaseTime = block.timestamp;

        // 将所有初始代币 mint 给部署者
        _shares[msg.sender] = _totalShares;
        // 触发 ERC20 Transfer 事件（从 0 地址 mint）
        emit Transfer(address(0), msg.sender, _currentTotalSupply);
    }

    // ============================================================
    // 核心：rebase（通缩）
    // ============================================================

    /**
     * @dev 执行通缩：将当前总供应量减少 1%
     *
     *      任何人都可以调用，但必须距离上次 rebase 至少 365 天。
     *
     *      工作原理：
     *      1. 检查时间间隔
     *      2. 将 _currentTotalSupply 更新为原来的 99%
     *      3. _totalShares 保持不变
     *      4. → 所有用户的 balanceOf() 自动减少 1%
     *
     *      数学：
     *      _currentTotalSupply = _currentTotalSupply × (10000 - 100) / 10000
     *                          = _currentTotalSupply × 0.99
     */
    function rebase() external {
        require(
            block.timestamp >= lastRebaseTime + REBASE_INTERVAL,
            "RebaseToken: too early"
        );

        uint256 previousSupply = _currentTotalSupply;

        // 通缩 1%：newSupply = oldSupply × (10000 - 100) / 10000
        _currentTotalSupply =
            (_currentTotalSupply * (BPS_DENOMINATOR - DEFLATION_BPS)) /
            BPS_DENOMINATOR;

        lastRebaseTime = block.timestamp;
        rebaseCount += 1;

        emit Rebase(rebaseCount, previousSupply, _currentTotalSupply, block.timestamp);
    }

    // ============================================================
    // 重写 ERC20 函数：从 shares 计算实际余额
    // ============================================================

    /**
     * @dev 返回通缩后的当前总供应量
     *      覆盖 ERC20.totalSupply()
     */
    function totalSupply() public view override returns (uint256) {
        return _currentTotalSupply;
    }

    /**
     * @dev 返回用户通缩后的实际余额
     *
     *      计算公式：
     *      balance = shares[account] × currentTotalSupply / totalShares
     *
     *      这个公式确保：
     *      - rebase 前：shares 与 tokens 1:1
     *      - rebase 后：currentTotalSupply 减少 1%，但 totalShares 不变
     *        → 每个账户余额自动减少 1%
     *
     *      例如：
     *      - Alice 持有 50,000,000 shares
     *      - rebase 前：totalSupply = 100M, totalShares = 100M
     *        → balanceOf(Alice) = 50M × 100M / 100M = 50M ✓
     *      - rebase 后：totalSupply = 99M, totalShares = 100M
     *        → balanceOf(Alice) = 50M × 99M / 100M = 49.5M ✓
     *
     * @param account 要查询的地址
     * @return 该地址的当前代币余额
     */
    function balanceOf(address account) public view override returns (uint256) {
        if (_totalShares == 0) {
            return 0;
        }
        return (_shares[account] * _currentTotalSupply) / _totalShares;
    }

    // ============================================================
    // 内部：覆盖 _update，实现 Token ↔ Shares 转换
    // ============================================================

    /**
     * @dev 覆盖 OpenZeppelin ERC20 的 _update 函数
     *
     *      OZ v5 中所有代币变动（mint/burn/transfer）都通过此函数完成。
     *      参数中的 value 是代币数量（token amount），
     *      我们将其转换为份额（shares）后再进行内部记账。
     *
     *      转换公式：
     *      shares = value × totalShares / currentTotalSupply
     *
     *      rebase 前的转账：
     *      totalShares = currentTotalSupply = 100M
     *      → 1 token = 1 share（无转换损耗）
     *
     *      rebase 后的转账：
     *      totalShares = 100M, currentTotalSupply = 99M
     *      → 1 token ≈ 1.01 shares
     *      → 转账 100 token → 需要 101 shares
     *
     * @param from  发送地址（address(0) 表示 mint）
     * @param to    接收地址（address(0) 表示 burn）
     * @param value 代币数量（非份额数）
     */
    function _update(address from, address to, uint256 value) internal override {
        // ===== 特殊情况：0 值转账（某些 ERC20 实现允许） =====
        if (value == 0) {
            // 仍然需要触发 Transfer 事件以保持 ERC20 兼容
            if (from == address(0)) {
                // mint 0 → 不需要份额转换
            } else if (to == address(0)) {
                // burn 0
            } else {
                // transfer 0
            }
            emit Transfer(from, to, 0);
            return;
        }

        // ===== 将 Token 数量转换为份额数 =====
        // shares = value × totalShares / currentTotalSupply
        //
        // 为什么这个转换是正确的？
        // - 用户想转 value 个 token
        // - 目前每个 token = totalShares / currentTotalSupply 份额
        // - 所以需要转 value × totalShares / currentTotalSupply 个份额
        uint256 shareValue = (value * _totalShares) / _currentTotalSupply;

        if (from == address(0)) {
            // ===== Mint：铸造新的份额 =====
            // 总份额增加，当前总供应量也增加（保持比例不变）
            _totalShares += shareValue;
            _shares[to] += shareValue;
            _currentTotalSupply += value;
        } else if (to == address(0)) {
            // ===== Burn：销毁份额 =====
            _totalShares -= shareValue;
            _shares[from] -= shareValue;
            _currentTotalSupply -= value;
        } else {
            // ===== Transfer：转移份额 =====
            _shares[from] -= shareValue;
            _shares[to] += shareValue;
        }

        emit Transfer(from, to, value);
    }

    // ============================================================
    // 查询函数
    // ============================================================

    /**
     * @dev 返回用户持有的份额数（用于调试和透明性）
     * @param account 要查询的地址
     */
    function sharesOf(address account) external view returns (uint256) {
        return _shares[account];
    }

    /**
     * @dev 返回总份额数
     */
    function totalShares() external view returns (uint256) {
        return _totalShares;
    }

    /**
     * @dev 查询距离下次 rebase 还有多少秒
     * @return 剩余秒数（如果已过 rebase 时间，返回 0）
     */
    function timeUntilNextRebase() external view returns (uint256) {
        uint256 nextRebase = lastRebaseTime + REBASE_INTERVAL;
        if (block.timestamp >= nextRebase) {
            return 0;
        }
        return nextRebase - block.timestamp;
    }
}
