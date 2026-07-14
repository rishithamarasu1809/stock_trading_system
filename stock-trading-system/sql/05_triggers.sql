
-- ══════════════════════════════════════════════════════════════
--  TRG-1 — Prevent negative wallet balance (UNCHANGED)
-- ══════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION trg_prevent_negative_balance()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.balance < 0 THEN
        RAISE EXCEPTION
            'Wallet balance cannot go negative. Current: %, Attempted: %',
            OLD.balance, NEW.balance;
    END IF;
    RETURN NEW;
END; $$;

CREATE TRIGGER trg_wallet_balance_check
BEFORE UPDATE ON wallet
FOR EACH ROW EXECUTE FUNCTION trg_prevent_negative_balance();


-- ══════════════════════════════════════════════════════════════
--  TRG-2 — Prevent available_shares going negative (UNCHANGED)
-- ══════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION trg_check_available_shares()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.available_shares < 0 THEN
        RAISE EXCEPTION
            'Not enough shares available. Stock: %, Tried to reduce by too much.',
            NEW.stock_id;
    END IF;
    RETURN NEW;
END; $$;

CREATE TRIGGER trg_stock_shares_check
BEFORE UPDATE ON stocks
FOR EACH ROW EXECUTE FUNCTION trg_check_available_shares();


-- ══════════════════════════════════════════════════════════════
--  TRG-3 — Auto-update daily_prices when a trade executes (FIXED)
-- ══════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION trg_update_daily_volume()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_stock_id INT;
BEGIN
    SELECT stock_id INTO v_stock_id
    FROM orders WHERE order_id = NEW.buy_order_id;

    IF v_stock_id IS NULL THEN
        RAISE WARNING 'trg_update_daily_volume: could not find stock_id for buy_order_id=%', NEW.buy_order_id;
        RETURN NEW;
    END IF;

    INSERT INTO daily_prices(date, stock_id, open_price, close_price,
                             high_price, low_price, volume)
    VALUES (
        NEW.t_date,
        v_stock_id,
        NEW.traded_price,   
        NEW.traded_price,   
        NEW.traded_price,  
        NEW.traded_price,   
        NEW.traded_qty
    )
    ON CONFLICT (date, stock_id) DO UPDATE
    SET
        
        close_price = NEW.traded_price,
        high_price  = GREATEST(daily_prices.high_price,  NEW.traded_price),
        low_price   = LEAST  (daily_prices.low_price,    NEW.traded_price),
        volume      = daily_prices.volume + NEW.traded_qty;

    RETURN NEW;
END; $$;

CREATE TRIGGER  trg_trade_updates_price
AFTER INSERT ON trades
FOR EACH ROW EXECUTE FUNCTION trg_update_daily_volume();


-- ══════════════════════════════════════════════════════════════
--  TRG-4 — Refund on cancel — SAFETY NET for direct admin UPDATE (FIXED)
-- ══════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION trg_cancel_order_refund()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    v_wallet_id       INT;
    v_unfilled        INT;
    v_refund          NUMERIC;
    v_already_refunded BOOLEAN;
BEGIN
   
    IF NEW.status_name <> 'CANCELLED'
       OR OLD.status_name NOT IN ('PENDING', 'PARTIAL') THEN
        RETURN NEW;
    END IF;

    IF OLD.order_type <> 'BUY' THEN
        RETURN NEW;
    END IF;

    v_unfilled := OLD.quantity - OLD.filled_qty;

    IF v_unfilled <= 0 THEN
        RETURN NEW;
    END IF;

        SELECT EXISTS(
        SELECT 1 FROM transaction
        WHERE order_id = OLD.order_id
          AND transaction_status = 'REFUNDED'
    ) INTO v_already_refunded;

    IF v_already_refunded THEN
        RETURN NEW;
    END IF;

    SELECT wallet_id INTO v_wallet_id
    FROM wallet WHERE user_id = OLD.user_id;

    IF v_wallet_id IS NULL THEN
        RAISE WARNING 'trg_cancel_order_refund: no wallet for user_id=%', OLD.user_id;
        RETURN NEW;
    END IF;

    v_refund := v_unfilled * OLD.price;

    UPDATE wallet
    SET balance      = balance + v_refund,
        last_updated = NOW()
    WHERE wallet_id = v_wallet_id;

    INSERT INTO transaction(wallet_id, order_id, amount, transaction_status)
    VALUES (v_wallet_id, OLD.order_id, v_refund, 'REFUNDED');

    RETURN NEW;
END; $$;

CREATE TRIGGER trg_order_status_cancel
AFTER UPDATE OF status_name ON orders
FOR EACH ROW EXECUTE FUNCTION trg_cancel_order_refund();


-- ══════════════════════════════════════════════════════════════
--  TRG-5 — Order status state-machine guard  (NEW)
-- ══════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION trg_guard_order_status()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    -- No change — always fine
    IF NEW.status_name = OLD.status_name THEN
        RETURN NEW;
    END IF;

    -- Terminal states cannot be changed
    IF OLD.status_name IN ('COMPLETED', 'CANCELLED') THEN
        RAISE EXCEPTION
            'Order % is % and cannot be moved to %. Terminal states are immutable.',
            OLD.order_id, OLD.status_name, NEW.status_name;
    END IF;

    -- PENDING may only advance to PARTIAL, COMPLETED, or CANCELLED
    IF OLD.status_name = 'PENDING'
       AND NEW.status_name NOT IN ('PARTIAL', 'COMPLETED', 'CANCELLED') THEN
        RAISE EXCEPTION
            'Invalid order status transition: % → % for order %',
            OLD.status_name, NEW.status_name, OLD.order_id;
    END IF;

    -- PARTIAL may only advance to COMPLETED or CANCELLED
    IF OLD.status_name = 'PARTIAL'
       AND NEW.status_name NOT IN ('COMPLETED', 'CANCELLED') THEN
        RAISE EXCEPTION
            'Invalid order status transition: % → % for order %',
            OLD.status_name, NEW.status_name, OLD.order_id;
    END IF;

    RETURN NEW;
END; $$;

CREATE  TRIGGER trg_order_status_guard
BEFORE UPDATE OF status_name ON orders
FOR EACH ROW EXECUTE FUNCTION trg_guard_order_status();

CREATE OR REPLACE FUNCTION handle_transactions()
RETURNS TRIGGER AS $$
DECLARE
    reserved_amount NUMERIC;
    executed_amount NUMERIC;
    refund_amount NUMERIC;
    buyer_wallet_id INT;
BEGIN

    -- BUY ORDER PLACED
    IF TG_OP = 'INSERT'
       AND NEW.order_type = 'BUY'
    THEN

        reserved_amount := NEW.quantity * NEW.price;

        SELECT wallet_id
        INTO buyer_wallet_id
        FROM wallet
        WHERE user_id = NEW.user_id;

        INSERT INTO transaction
        (
            wallet_id,
            order_id,
            amount,
            transaction_date,
            transaction_status
        )
        VALUES
        (
            buyer_wallet_id,
            NEW.order_id,
            -reserved_amount,
            NOW(),
            'SUCCESS'
        );

    END IF;

    -- ORDER COMPLETED
    IF TG_OP = 'UPDATE'
       AND NEW.status_name = 'COMPLETED'
       AND OLD.status_name IS DISTINCT FROM 'COMPLETED'
    THEN

        executed_amount := NEW.filled_qty * NEW.price;

        reserved_amount := NEW.quantity * NEW.price;

        refund_amount := reserved_amount - executed_amount;

        SELECT wallet_id
        INTO buyer_wallet_id
        FROM wallet
        WHERE user_id = NEW.user_id;

        -- refund transaction
        IF refund_amount > 0 THEN

            INSERT INTO transaction
            (
                wallet_id,
                order_id,
                amount,
                transaction_date,
                transaction_status
            )
            VALUES
            (
                buyer_wallet_id,
                NEW.order_id,
                refund_amount,
                NOW(),
                'REFUND'
            );

        END IF;

    END IF;

    RETURN NEW;

END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS trg_handle_transactions ON orders;

CREATE TRIGGER trg_handle_transactions
AFTER INSERT OR UPDATE ON orders
FOR EACH ROW
EXECUTE FUNCTION handle_transactions();
