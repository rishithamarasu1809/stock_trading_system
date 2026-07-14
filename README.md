# Stock Trading System — TradeLedger

A full-stack online stock exchange simulation built on PostgreSQL, Flask, and Vanilla JavaScript. Features a real limit-order book matching engine written entirely in PL/pgSQL, role-based access control enforced at the database level, and a single-page trading dashboard for Traders, Analysts, and Admins.

**Course:** Database Management Systems (DS3020)  
**Institute:** Indian Institute of Technology Palakkad  
**Instructor:** Koninika Pal

**Team Members**

- 142401038 — Jahnavi  
- 142401040 — Joshitha  
- 142401024 — Greeshma  
- 142401022 — Rishitha  

---

## What This Project Does

Users can register as a **Trader** or **Analyst**. Traders deposit funds into a wallet, browse live stock prices, place BUY or SELL limit orders, track their portfolio with unrealised P&L, and cancel open orders with automatic refunds. Analysts get read-only access to market analytics — top traded stocks, exchange stats, and gainers/losers. Admins manage the entire system through a separate dashboard.

At the database level, every operation — order placement, matching, wallet deduction, refund, portfolio update — is handled by PL/pgSQL functions. No business logic lives in the backend; Flask only routes HTTP requests to the database and returns the results as JSON.

---



## Project Structure

```
stock-trading-system/
│
├── sql/
│   ├── 01_tables.sql            Schema — all 10 tables and constraints
│   ├── 02_roles_indices.sql     3 roles and 20+ custom indices
│   ├── 03_views.sql             6 database views
│   ├── 04_functions_fixed.sql   17 PL/pgSQL functions
│   ├── 05_triggers.sql          5 triggers
│   └── 06_seed_data.sql         Sample exchanges, stocks, and price history
│
├── backend/
│   └── app.py                   Flask REST API — 20+ endpoints
│
├── frontend/
│   └── trading_dashboard.html   Single-page trading dashboard
│
├── report/
│   └── final_report.pdf        
```

---

## How to Run

### Step 1 — Database Setup

Open pgAdmin, connect to your PostgreSQL server, and run the SQL files in order using the Query Tool:

```
 sql/01_tables.sql
 sql/02_roles_indices.sql
 sql/03_views.sql
 sql/04_functions.sql
 sql/05_triggers.sql
 sql/06_seed_data.sql
```

Or open each file in pgAdmin and press F5 to execute, one at a time in the same order.

### Step 2 — Backend Setup

Open a terminal, navigate to the backend folder, and install the dependencies:

```
pip install flask flask-cors psycopg2-binary pyjwt
```

Open `backend/app.py` and update the database connection string at the top of the file to match your PostgreSQL username, password, and database name.

Then run the server:

```
python backend/app.py
```

The server starts at `http://localhost:5000`. Keep this terminal open.

### Step 3 — Frontend

Open `frontend/trading_dashboard.html` in any modern browser (Chrome, Firefox, Edge). Make sure the backend server is running first.

### Default Login

The admin account is configured directly in `app.py`. The default credentials are:

```
Email:    admin@gmail.com
Password: admin@1234
```

Trader and Analyst accounts are created through the Sign Up page on the dashboard.

---

## Database Design

The database has 10 tables.

`users` stores all registered accounts with their role and a bcrypt-hashed password. `wallet` gives each trader one wallet with a running balance. `exchange` lists the stock exchanges. `stocks` tracks each listed stock with its total share count and available shares. `orders` is the central table — it stores every limit order with its current fill status. `trades` records every matched BUY–SELL pair with the traded quantity and price. `transaction` is a full audit log of every wallet debit, credit, and refund. `portfolio` tracks each user's current holdings with a weighted average buy price. `watchlist` stores the stocks each user is watching. `daily_prices` stores OHLCV (open, high, low, close, volume) price history per stock per day.

---

## Functions

The system has 17 PL/pgSQL functions organised into four groups.

**Auth**

`register_user` — creates a new trader or analyst account, hashes the password with bcrypt, and automatically creates a wallet for traders.

`login_user` — verifies the password using bcrypt and returns the user's role for JWT generation.

**Order Engine**

`place_order` is the main entry point for submitting a limit order. It delegates to six helper functions:

`validate_order_inputs` — rejects invalid order type, negative quantity, or zero price before touching any database row.

`reserve_buy_funds` — for BUY orders, checks that the stock has enough available shares and the wallet has sufficient balance, then debits the full order amount upfront as a reservation.

`check_sell_shares` — for SELL orders, verifies the user holds enough shares in their portfolio.

`insert_pending_order` — inserts the order row as PENDING and links the upfront reservation transaction to this specific order.

`match_buy_order` — iterates eligible SELL orders sorted by price ascending then time ascending, executes trades, updates portfolios, credits the seller's wallet, and issues price-difference refunds to the buyer when the trade price is lower than the limit price.

`match_sell_order` — mirrors the above for SELL orders, iterating BUY orders sorted by price descending then time ascending.

`finalize_order_status` — after matching, sets the order to COMPLETED if fully filled, PARTIAL if partly filled, or leaves it PENDING if nothing matched.

`cancel_order` — cancels a PENDING or PARTIAL order. For BUY orders, calculates the refund for the unfilled quantity and credits it back to the wallet before marking the order CANCELLED.

**Wallet and Admin**

`deposit_funds` — adds funds to a trader's wallet and logs the transaction.

`get_user_summary` — admin-only function that returns a user's wallet balance, portfolio value calculated from the latest prices, total orders placed, and completed order count.

`adjust_wallet_balance` — allows admins to manually correct a wallet balance with a logged audit entry.

**Analytics**

`get_stock_price_history` — returns OHLCV data and daily price change for a stock. Anchors the date range to the latest available date in the table rather than today's date, so seed data from 2024 still returns results.

`get_top_traded_stocks` — returns the top N stocks ranked by total traded value in USD.

`get_exchange_stats` — returns per-exchange statistics including stock count, trade count, and total value traded.

There is also `test_full_system` which runs 7 automated integrity checks on a given stock.

---

## Triggers

The system has 5 triggers that enforce data integrity automatically.

`trg_wallet_balance_check` fires before any wallet update and raises an exception if the new balance would go negative. This is a hard database-level guardrail — no application bug can overdraft a wallet.

`trg_stock_shares_check` fires before any stocks update and prevents `available_shares` from going below zero.

`trg_trade_updates_price` fires after every trade insert and automatically updates the `daily_prices` table with the new OHLCV values. On the first trade of the day it sets the open price. On subsequent trades it updates the close, high, and low correctly without overwriting the opening price.

`trg_order_status_cancel` is a safety net for admin direct cancellations. When `cancel_order()` is called normally it handles the refund itself. When an admin directly sets an order to CANCELLED via a raw SQL update, this trigger detects that no refund has been issued yet and issues it automatically, preventing a double refund either way.

`trg_order_status_guard` enforces the order status state machine at the database level. PENDING can move to PARTIAL, COMPLETED, or CANCELLED. PARTIAL can move to COMPLETED or CANCELLED. COMPLETED and CANCELLED are terminal — no further changes are allowed. This prevents any application bug or direct SQL from putting an order into an impossible state.

---

## Views

`user_portfolio_view` — shows each user's current holdings with quantity, average buy price, current market price, total market value, unrealised P&L in currency, and P&L as a percentage.

`order_summary_view` — shows all orders enriched with user name, stock symbol, exchange name, filled quantity, remaining quantity, and filled value.

`wallet_transaction_view` — shows each user's current wallet balance alongside their full transaction history including the order type and stock symbol linked to each transaction.

`stock_market_overview` — shows the latest OHLCV data for every stock with the percentage price change versus the previous close and available share supply.

`watchlist_with_prices` — shows each user's watchlist items with the latest available closing price. Uses a LEFT JOIN so stocks with no price data still appear.

`open_order_book` — shows the live bid and ask depth for all stocks, grouped by price level, showing the total open quantity and number of orders at each level.

---

## Roles

**admin\_role** has full privileges on all tables, all functions, and all sequences. Admin credentials are stored in environment variables, not in the users table.

**trader\_role** can read all tables, insert orders, update their own wallet balance, insert and update portfolio rows, insert and delete watchlist entries, insert transactions, and update order fill status. The update permission on orders is required so the matching engine can update counter-party order rows during a trade.

**analyst\_role** has read-only SELECT access to all tables and views. Analysts cannot place orders or modify any data.

---

## Indices

Beyond PostgreSQL's automatic primary key indices, 20+ custom indices are defined.

`idx_orders_book` is the most critical — a partial composite index on `(stock_id, order_type, status_name, price, order_time)` filtered to PENDING and PARTIAL orders only. This index directly powers the matching engine's inner loop on every `place_order()` call.

`idx_portfolio_user_stock` is a unique partial index on `(user_id, stock_id)` where `quantity > 0`. The matching engine's portfolio INSERT with ON CONFLICT hits this index on every trade.

`idx_stocks_symbol` is a unique index on the symbol column, used in every market overview query, watchlist lookup, and stock search.

`idx_watchlist_user_stock` is a unique composite index on `(user_id, stock_id)`, used by the ON CONFLICT handling in watchlist add/remove operations.

`idx_daily_prices_stock_date` is a composite index on `(stock_id, date DESC)` used by price history queries and the DISTINCT ON pattern in the portfolio and watchlist views.

`idx_transaction_status` is a partial index on `transaction_status` filtered to SUCCESS, REFUNDED, and FAILED, used by analytics queries that count transactions by status.

---



## Future Scope

- Market orders in addition to limit orders  
- Stop-loss and take-profit order types  
- Real-time price feed via WebSocket  
- Candlestick chart visualisation  
- Mobile-responsive layout  
- Email notifications on order fills  

---
