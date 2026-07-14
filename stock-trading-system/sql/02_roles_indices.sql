

CREATE ROLE admin_role;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO admin_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO admin_role;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO admin_role;

CREATE ROLE trader_role;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO trader_role;
GRANT INSERT ON orders TO trader_role;

GRANT UPDATE (filled_qty, status_name) ON orders TO trader_role;

GRANT INSERT, UPDATE, DELETE ON watchlist TO trader_role;
GRANT UPDATE (balance, last_updated) ON wallet TO trader_role;
GRANT UPDATE (name, email, password, phone) ON users TO trader_role;
GRANT INSERT, UPDATE, DELETE ON portfolio TO trader_role;
GRANT INSERT ON transaction TO trader_role;

GRANT UPDATE (available_shares) ON stocks TO trader_role;

GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO trader_role;

CREATE ROLE analyst_role;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO analyst_role;

CREATE INDEX idx_orders_user_id    ON orders(user_id);
CREATE INDEX idx_orders_stock_id   ON orders(stock_id);
CREATE INDEX idx_orders_order_time ON orders(order_time DESC);
CREATE INDEX idx_orders_status     ON orders(status_name);
CREATE INDEX idx_orders_type       ON orders(order_type);

CREATE INDEX idx_orders_user_stock
    ON orders(user_id, stock_id);


CREATE INDEX idx_orders_book
    ON orders(stock_id, order_type, status_name, price, order_time)
    WHERE status_name IN ('PENDING', 'PARTIAL');

CREATE INDEX idx_orders_stock_status_time
    ON orders(stock_id, status_name, order_time ASC)
    WHERE status_name IN ('PENDING', 'PARTIAL');

CREATE INDEX idx_daily_prices_stock_date
    ON daily_prices(stock_id, date DESC);

CREATE INDEX idx_daily_prices_date
    ON daily_prices(date DESC);

CREATE INDEX idx_trades_buy_order  ON trades(buy_order_id);
CREATE INDEX idx_trades_sell_order ON trades(sell_order_id);
CREATE INDEX idx_trades_date       ON trades(t_date DESC);

CREATE INDEX idx_trades_stock_date
    ON trades(t_date DESC);

CREATE INDEX idx_transaction_wallet_id ON transaction(wallet_id);
CREATE INDEX idx_transaction_order_id  ON transaction(order_id);

CREATE INDEX idx_transaction_status
    ON transaction(transaction_status)
    WHERE transaction_status IN ('SUCCESS', 'REFUNDED', 'FAILED');

CREATE INDEX idx_portfolio_user_id ON portfolio(user_id);

CREATE UNIQUE INDEX idx_portfolio_user_stock
    ON portfolio(user_id, stock_id)
    WHERE quantity > 0;

CREATE INDEX idx_watchlist_user_id ON watchlist(user_id);

CREATE UNIQUE INDEX idx_watchlist_user_stock
    ON watchlist(user_id, stock_id);

CREATE INDEX idx_stocks_exchange ON stocks(exchange_id);

CREATE UNIQUE INDEX idx_stocks_symbol
    ON stocks(symbol);
