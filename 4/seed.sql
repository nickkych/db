SET search_path TO kuban_sales, public;

INSERT INTO job_position (id_position, name) VALUES
    (1, 'Consultant'),
    (2, 'Seller'),
    (3, 'Cashier'),
    (4, 'Manager');

INSERT INTO employee
    (passport_series, passport_number, full_name, tax_id, birth_date, gender, phone, login, password_hash, id_position)
VALUES
    ('0101', '000001', 'Ivanov Ivan Ivanovich', '100000000001', DATE '1985-04-12', 'male', '+7-900-000-0001', 'consultant1', 'demo-hash-1', 1),
    ('0101', '000002', 'Petrov Petr Petrovich', '100000000002', DATE '1980-09-23', 'male', '+7-900-000-0002', 'seller1', 'demo-hash-2', 2),
    ('0101', '000003', 'Sidorova Anna Sergeevna', '100000000003', DATE '1990-02-16', 'female', '+7-900-000-0003', 'cashier1', 'demo-hash-3', 3),
    ('0101', '000004', 'Kuznetsov Alexey Andreevich', '100000000004', DATE '1975-11-02', 'male', '+7-900-000-0004', 'manager1', 'demo-hash-4', 4);

UPDATE employee
SET supervisor_passport_series = '0101', supervisor_passport_number = '000004'
WHERE passport_number IN ('000001', '000002', '000003');

INSERT INTO customer (id_customer, customer_type, registration_date) VALUES
    (1, 'private', DATE '2026-09-01'),
    (2, 'legal', DATE '2026-09-02');

INSERT INTO individual_customer
    (id_customer, passport_series, passport_number, full_name, birth_date, address, phone)
VALUES (1, '0202', '123456', 'Smirnova Maria Olegovna', DATE '1998-06-15', 'Krasnodar, test address 1', '+7-900-100-0001');

INSERT INTO legal_entity
    (id_customer, tax_id, license_number, company_name, legal_address, phone, bank_details, company_category)
VALUES (2, '0000000025', 'TEST-LICENSE-0001', 'Test Kuban LLC', 'Krasnodar, test address 2', '+7-900-100-0002', 'Test bank details', 'wholesaler');

INSERT INTO brand (short_name, creation_year, owner_country, description) VALUES
    ('RuBrick', 2010, 'Russia', 'Test brand');

INSERT INTO brand_line (line_name, brand_name, slogan, description) VALUES
    ('Basic', 'RuBrick', 'Test slogan', 'Test brand line');

INSERT INTO product
    (article, brand_name, line_name, product_name, certificate_number, packaging, stock_quantity)
VALUES
    ('RB-001', 'RuBrick', 'Basic', 'Test product 1', 'CERT-001', 'box', 98),
    ('RB-002', 'RuBrick', 'Basic', 'Test product 2', 'CERT-002', 'bag', 79);

INSERT INTO product_price (article, price_date, price_value) VALUES
    ('RB-001', TIMESTAMP '2026-09-01 09:00:00', 120.00),
    ('RB-001', TIMESTAMP '2026-10-01 09:00:00', 125.00),
    ('RB-002', TIMESTAMP '2026-10-01 09:00:00', 210.00);

INSERT INTO goods_receipt (id_receipt, seller_passport_series, seller_passport_number, test, receipt_date) VALUES
    (1, '0101', '000002', '1', TIMESTAMP '2026-10-01 10:00:00');

INSERT INTO goods_receipt_item (id_receipt, article, quantity, purchase_price) VALUES
    (1, 'RB-001', 100, 80.00),
    (1, 'RB-002', 80, 150.00);

INSERT INTO sales_order
    (id_order, id_customer, consultant_passport_series, consultant_passport_number, order_date, redemption_deadline, payment_date, release_date, status)
VALUES
    (1, 1, '0101', '000001', TIMESTAMP '2026-10-10 11:00:00', TIMESTAMP '2026-10-12 18:00:00', TIMESTAMP '2026-10-10 12:00:00', TIMESTAMP '2026-10-10 12:10:00', 'released'),
    (2, 2, '0101', '000001', TIMESTAMP '2026-10-15 13:00:00', TIMESTAMP '2026-10-17 18:00:00', NULL, NULL, 'created');

INSERT INTO order_item (id_order, article, quantity, sale_price) VALUES
    (1, 'RB-001', 2, 125.00),
    (1, 'RB-002', 1, 210.00),
    (2, 'RB-002', 3, 210.00);

INSERT INTO payment_document
    (id_order, cashier_passport_series, cashier_passport_number, document_type, payment_date, amount)
VALUES
    (1, '0101', '000003', 'cash_receipt', TIMESTAMP '2026-10-10 12:00:00', 460.00);

SELECT setval(pg_get_serial_sequence('kuban_sales.job_position', 'id_position'), (SELECT max(id_position) FROM job_position));
SELECT setval(pg_get_serial_sequence('kuban_sales.customer', 'id_customer'), (SELECT max(id_customer) FROM customer));
SELECT setval(pg_get_serial_sequence('kuban_sales.goods_receipt', 'id_receipt'), (SELECT max(id_receipt) FROM goods_receipt));
SELECT setval(pg_get_serial_sequence('kuban_sales.sales_order', 'id_order'), (SELECT max(id_order) FROM sales_order));
