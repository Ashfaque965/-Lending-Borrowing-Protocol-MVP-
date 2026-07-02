# Lending & Borrowing Protocol (MVP)

This MVP implements collateral deposits, borrows, and repayments with a simple price oracle and collateral ratio checks. It is intentionally minimal and excludes interest rate accrual and liquidation flows.

## Contracts

- `LendingPool`: core deposit/withdraw/borrow/repay logic with collateral checks.
- `PriceOracleMock`: admin-set prices in 1e18 units for testing.

## Default Risk Parameters

- Collateral factor (LTV): 75%
- Liquidation threshold: 85% (stored but not used until liquidation is added)

## Notes

- Assumes 18-decimal tokens and oracle prices in 1e18.
- No interest accrual, reserve factors, or liquidation logic yet.
- This is a learning-oriented scaffold and not production-ready.
