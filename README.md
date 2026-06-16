# DeflationaryRebaseToken — 通缩型 Rebase Token

> 基于 Shares（份额）模型的通缩 ERC20 代币，用于理解 Rebase Token 的实现原理。

---

## 📋 项目概述

| 特性 | 说明 |
|------|------|
| **初始发行量** | 1 亿 (100,000,000 tokens) |
| **通缩率** | 每年 1%（复利） |
| **Rebase 机制** | 减少 `totalSupply`，不改 `shares` → 所有余额等比减少 |
| **Gas 效率** | Rebase O(1)，无需遍历用户 |
| **ERC20** | 兼容标准 ERC20，继承 OpenZeppelin v5 |

---

## 🔬 Rebase 机制原理

### 传统 ERC20 vs Rebase Token

```
传统 ERC20:
  balances[alice] = 50
  transfer(bob, 10) → balances[alice] = 40, balances[bob] = 10

Rebase Token:
  shares[alice] = 50（内部记账单位，不变）
  balanceOf(alice) = shares[alice] × totalSupply / totalShares
  rebase() → totalSupply 减少→ 所有余额自动等比减少
```

### 核心公式

```
balanceOf(user) = shares[user] × currentTotalSupply / totalShares
```

### Rebase 时的变化（第 1 年为例）

| 变量 | Rebase 前 | Rebase 后 | 变化 |
|------|----------|----------|------|
| `totalSupply` | 100,000,000 | 99,000,000 | ↓ 1% |
| `totalShares` | 100,000,000 | 100,000,000 | **不变** |
| `shares[alice]` | 50,000,000 | 50,000,000 | **不变** |
| `balanceOf(alice)` | 50,000,000 | 49,500,000 | ↓ 1% |

### 数学推导

```
rebase 前:  balanceOf(u) = s × S / T
rebase 后:  S' = S × 0.99, T 不变, s 不变
            balanceOf(u) = s × S' / T = (s × S / T) × 0.99  ✓
```

---

## 🚀 快速开始

```bash
forge build
forge test -vvv
```

```
✅ 25 tests passed, 0 failed
```

---

## 📊 测试覆盖

| 分类 | 数量 | 覆盖内容 |
|------|------|---------|
| 部署 | 4 | 初始供应、余额、shares、计数器 |
| 转账 | 3 | rebase 前/后转账、余额不足 |
| Rebase | 5 | 供应量减少、事件、过早回滚、间隔 |
| 余额验证 | 4 | 等比通缩、余额和一致、shares 不变 |
| 多次 Rebase | 3 | 复利、余额累减 |
| 边界 | 6 | 精度、零余额、时间查询 |

---

## ⚠️ 注意事项

1. **精度**：rebase 后 shares ↔ tokens 转换有整数除法，极端小额转账可能损失 1-2 wei
2. **时间**：rebase 使用 `block.timestamp`，矿工可微小操纵（≤ 几秒，对年级间隔无影响）
3. **通缩不可逆**：`totalSupply` 一旦减少不可恢复
