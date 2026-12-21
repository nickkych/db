BEGIN;

SET LOCAL search_path TO kuban_sales, public;

-- Триггер 1. Проверяет пару «линия, бренд» до проверки внешнего ключа.
CREATE OR REPLACE FUNCTION check_product_line_brand()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO kuban_sales, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM brand_line AS bl
        WHERE bl.line_name = NEW.line_name AND bl.brand_name = NEW.brand_name
    ) THEN
        RAISE EXCEPTION 'Линия "%" не принадлежит бренду "%" (артикул "%").',
            NEW.line_name, NEW.brand_name, NEW.article
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER product_line_brand
BEFORE INSERT OR UPDATE OF line_name, brand_name ON product
FOR EACH ROW
EXECUTE FUNCTION check_product_line_brand();

-- Списание товара при отпуске заказа.
CREATE OR REPLACE FUNCTION deduct_stock(p_article text, p_quantity bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path TO kuban_sales, pg_temp
AS $$
DECLARE
    v_available integer;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть положительным.';
    END IF;

    SELECT p.stock_quantity INTO v_available
    FROM product AS p
    WHERE p.article = p_article
    FOR NO KEY UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Товар с артикулом "%" не найден.', p_article;
    END IF;

    IF v_available < p_quantity THEN
        RAISE EXCEPTION 'Недостаточно товара "%": на складе %, запрошено %.',
            p_article, v_available, p_quantity;
    END IF;

    UPDATE product
    SET stock_quantity = stock_quantity - p_quantity
    WHERE article = p_article;
END;
$$;

-- Триггер 2. Списывает товар при первом проставлении отметки об отпуске.
CREATE OR REPLACE FUNCTION release_order_stock()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO kuban_sales, pg_temp
AS $$
DECLARE
    v_item record;
BEGIN
    FOR v_item IN
        SELECT oi.article, oi.quantity
        FROM order_item AS oi
        WHERE oi.id_order = OLD.id_order
        ORDER BY oi.article
    LOOP
        PERFORM deduct_stock(v_item.article, v_item.quantity);
    END LOOP;

    NEW.status := 'released';
    NEW.release_date := COALESCE(NEW.release_date, LOCALTIMESTAMP);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER sales_order_release
BEFORE UPDATE OF status, release_date ON sales_order
FOR EACH ROW
WHEN (
    OLD.status <> 'released' AND OLD.release_date IS NULL
    AND (NEW.status = 'released' OR NEW.release_date IS NOT NULL)
)
EXECUTE FUNCTION release_order_stock();

-- Процедура 1. Регистрация клиента или обновление его данных.
CREATE OR REPLACE PROCEDURE register_customer(
    IN p_customer_type customer_type,
    OUT p_id_customer integer,
    IN p_passport_series text DEFAULT NULL,
    IN p_passport_number text DEFAULT NULL,
    IN p_full_name text DEFAULT NULL,
    IN p_birth_date date DEFAULT NULL,
    IN p_address text DEFAULT NULL,
    IN p_tax_id text DEFAULT NULL,
    IN p_license_number text DEFAULT NULL,
    IN p_company_name text DEFAULT NULL,
    IN p_legal_address text DEFAULT NULL,
    IN p_phone text DEFAULT NULL,
    IN p_bank_details text DEFAULT NULL,
    IN p_company_category text DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path TO kuban_sales, pg_temp
AS $$
BEGIN
    IF p_customer_type = 'private' THEN
        IF p_passport_series IS NULL OR p_passport_series !~ '^[0-9]{4}$'
           OR p_passport_number IS NULL OR p_passport_number !~ '^[0-9]{6}$' THEN
            RAISE EXCEPTION 'Укажите серию паспорта из 4 цифр и номер из 6 цифр.';
        END IF;
        IF p_full_name IS NULL OR p_birth_date IS NULL THEN
            RAISE EXCEPTION 'Укажите ФИО и дату рождения физического лица.';
        END IF;

        UPDATE individual_customer AS ic
        SET full_name = p_full_name, birth_date = p_birth_date,
            address = p_address, phone = p_phone
        WHERE ic.passport_series = p_passport_series::char(4)
          AND ic.passport_number = p_passport_number::char(6)
        RETURNING ic.id_customer INTO p_id_customer;

        IF NOT FOUND THEN
            INSERT INTO customer (customer_type, registration_date)
            VALUES ('private', CURRENT_DATE)
            RETURNING id_customer INTO p_id_customer;

            INSERT INTO individual_customer
                (id_customer, passport_series, passport_number, full_name, birth_date, address, phone)
            VALUES
                (p_id_customer, p_passport_series, p_passport_number, p_full_name, p_birth_date, p_address, p_phone);
        END IF;
    ELSIF p_customer_type = 'legal' THEN
        IF p_tax_id IS NULL OR p_tax_id !~ '^[0-9]{10}$' THEN
            RAISE EXCEPTION 'Укажите ИНН юридического лица из 10 цифр.';
        END IF;
        IF p_company_name IS NULL OR p_legal_address IS NULL THEN
            RAISE EXCEPTION 'Укажите наименование и юридический адрес организации.';
        END IF;

        UPDATE legal_entity AS le
        SET company_name = p_company_name, legal_address = p_legal_address,
            phone = p_phone, bank_details = p_bank_details, company_category = p_company_category,
            license_number = COALESCE(p_license_number, le.license_number)
        WHERE le.tax_id = p_tax_id
        RETURNING le.id_customer INTO p_id_customer;

        IF NOT FOUND THEN
            IF p_license_number IS NULL THEN
                RAISE EXCEPTION 'Для новой организации укажите номер лицензии.';
            END IF;

            INSERT INTO customer (customer_type, registration_date)
            VALUES ('legal', CURRENT_DATE)
            RETURNING id_customer INTO p_id_customer;

            INSERT INTO legal_entity
                (id_customer, tax_id, license_number, company_name, legal_address, phone, bank_details, company_category)
            VALUES
                (p_id_customer, p_tax_id, p_license_number, p_company_name, p_legal_address,
                 p_phone, p_bank_details, p_company_category);
        END IF;
    ELSE
        RAISE EXCEPTION 'Укажите тип клиента: private или legal.';
    END IF;
END;
$$;

-- Процедура 2. Отпуск заказа с указанием ответственного консультанта.
CREATE OR REPLACE PROCEDURE release_goods(
    IN p_id_order bigint,
    IN p_consultant_passport_series text,
    IN p_consultant_passport_number text,
    OUT p_released_order_id bigint
)
LANGUAGE plpgsql
SET search_path TO kuban_sales, pg_temp
AS $$
DECLARE
    v_status order_status;
    v_release_date timestamp;
BEGIN
    SELECT so.status, so.release_date
    INTO v_status, v_release_date
    FROM sales_order AS so
    WHERE so.id_order = p_id_order
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ % не найден.', p_id_order;
    END IF;

    IF v_status = 'released' OR v_release_date IS NOT NULL THEN
        RAISE EXCEPTION 'Заказ % уже был отпущен.', p_id_order;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM order_item AS oi
        WHERE oi.id_order = p_id_order
    ) THEN
        RAISE EXCEPTION 'В заказе % нет товаров для отпуска.', p_id_order;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM employee AS e
        JOIN job_position AS jp ON jp.id_position = e.id_position
        WHERE e.passport_series::text = p_consultant_passport_series
          AND e.passport_number::text = p_consultant_passport_number
          AND jp.name = 'Consultant'
    ) THEN
        RAISE EXCEPTION 'Консультант с указанными паспортными данными не найден.';
    END IF;

    -- Триггер sales_order_release спишет товары из order_item.
    UPDATE sales_order
    SET consultant_passport_series = p_consultant_passport_series,
        consultant_passport_number = p_consultant_passport_number,
        status = 'released',
        release_date = LOCALTIMESTAMP
    WHERE id_order = p_id_order
    RETURNING id_order INTO p_released_order_id;
END;
$$;

COMMIT;
