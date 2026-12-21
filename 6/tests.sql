-- Проверяем бренд и линию

-- 1.1 Линия подходит, товар добавится.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
INSERT INTO product (article, brand_name, line_name, product_name)
VALUES ('MAN-1', 'RuBrick', 'Basic', 'Кирпич')
RETURNING article, brand_name, line_name;

ROLLBACK;

-- 1.2 Линия чужая, ждём ошибку.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
INSERT INTO brand (short_name) VALUES ('MAN-Brand');
INSERT INTO product (article, brand_name, line_name, product_name)
VALUES ('MAN-2', 'MAN-Brand', 'Basic', 'Кирпич');

ROLLBACK;

-- 1.3 Добавляем сразу два товара.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
INSERT INTO product (article, brand_name, line_name, product_name)
VALUES ('MAN-3', 'RuBrick', 'Basic', 'Белый кирпич'),
       ('MAN-4', 'RuBrick', 'Basic', 'Красный кирпич')
RETURNING article, product_name;

ROLLBACK;

-- Проверяем списание со склада

-- 2.1 Было 5, после отпуска останется 2.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 5 WHERE article = 'RB-002';

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-101, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-101, 'RB-002', 3, 210);

UPDATE sales_order SET status = 'released' WHERE id_order = -101;

SELECT status, release_date, 5 AS было, stock_quantity AS осталось
FROM sales_order JOIN order_item USING (id_order) JOIN product USING (article)
WHERE id_order = -101;

ROLLBACK;

-- 2.2 Товара не хватает, ждём ошибку.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 2 WHERE article = 'RB-002';

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-101, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-101, 'RB-002', 3, 210);

UPDATE sales_order SET status = 'released' WHERE id_order = -101;

ROLLBACK;

-- 2.3 Списываем весь остаток до нуля.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 3 WHERE article = 'RB-002';

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-101, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-101, 'RB-002', 3, 210);

UPDATE sales_order SET release_date = LOCALTIMESTAMP WHERE id_order = -101;

SELECT status, release_date, 3 AS было, stock_quantity AS осталось
FROM sales_order JOIN order_item USING (id_order) JOIN product USING (article)
WHERE id_order = -101;

ROLLBACK;

-- Проверяем регистрацию клиента

-- 3.1 Добавляем физлицо и смотрим его ID.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
CALL register_customer('private', NULL, '9876', '654321', 'Иван Петров', DATE '2000-01-01');

SELECT id_customer, full_name FROM individual_customer
WHERE passport_series = '9876' AND passport_number = '654321';

ROLLBACK;

-- 3.2 Короткая серия паспорта, ждём ошибку.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
CALL register_customer('private', NULL, '123', '654321', 'Иван Петров', DATE '2000-01-01');

ROLLBACK;

-- 3.3 Повторяем ИНН, обновится та же организация.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
CALL register_customer('legal', NULL, p_tax_id => '9876543210',
    p_company_name => 'Тест', p_legal_address => 'Краснодар',
    p_license_number => 'MAN-LIC-1');
CALL register_customer('legal', NULL, p_tax_id => '9876543210',
    p_company_name => 'Новое название', p_legal_address => 'Краснодар',
    p_license_number => 'MAN-LIC-1');

SELECT id_customer, company_name, tax_id FROM legal_entity WHERE tax_id = '9876543210';

ROLLBACK;

-- Проверяем отпуск товара

-- 4.1 Отпускаем 2 из 5.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 5 WHERE article IN ('RB-001');

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-102, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-102, 'RB-001', 2, 125);

CALL release_goods(-102, '0101', '000001', NULL);

SELECT id_order, status, article, quantity, sale_price, 5 AS было, stock_quantity AS осталось
FROM sales_order JOIN order_item USING (id_order) JOIN product USING (article)
WHERE id_order = -102
ORDER BY article;

ROLLBACK;

-- 4.2 Просим больше, чем есть на складе.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 5 WHERE article IN ('RB-001');

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-103, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-103, 'RB-001', 6, 125);

CALL release_goods(-103, '0101', '000001', NULL);

ROLLBACK;

-- 4.3 Отпускаем сразу два товара.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
UPDATE product SET stock_quantity = 5 WHERE article IN ('RB-001', 'RB-002');

INSERT INTO sales_order (id_order, id_customer, consultant_passport_series,
                         consultant_passport_number, redemption_deadline)
VALUES (-104, 1, '0101', '000001', LOCALTIMESTAMP + INTERVAL '1 day');

INSERT INTO order_item (id_order, article, quantity, sale_price)
VALUES (-104, 'RB-001', 2, 125),
       (-104, 'RB-002', 5, 210);

CALL release_goods(-104, '0101', '000001', NULL);

SELECT id_order, status, article, quantity, sale_price, 5 AS было, stock_quantity AS осталось
FROM sales_order JOIN order_item USING (id_order) JOIN product USING (article)
WHERE id_order = -104
ORDER BY article;

ROLLBACK;
