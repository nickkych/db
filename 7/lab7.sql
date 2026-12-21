-- Индексы создаются только на время эксперимента.
BEGIN;
SET LOCAL search_path TO kuban_sales, public;
ANALYZE;
SELECT (SELECT COUNT(*) FROM sales_order) AS orders,
       (SELECT COUNT(*) FROM order_item) AS items,
       (SELECT COUNT(*) FROM product) AS products;

-- 1. Продажи по товарам за день. До оптимизации.
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.article, p.product_name, SUM(oi.quantity) AS sold_quantity,
       SUM(oi.quantity * oi.sale_price) AS revenue
FROM sales_order AS so
JOIN order_item AS oi ON oi.id_order = so.id_order
JOIN product AS p ON p.article = oi.article
WHERE so.status = 'released'
  AND so.order_date::date = DATE '2026-06-01'
GROUP BY p.article, p.product_name
ORDER BY revenue DESC, p.article;

-- 2. Последние пять заказов клиента. До оптимизации.
EXPLAIN (ANALYZE, BUFFERS)
SELECT so.id_order, so.order_date, so.status,
       SUM(oi.quantity) AS total_quantity,
       SUM(oi.quantity * oi.sale_price) AS amount
FROM sales_order AS so
LEFT JOIN order_item AS oi ON oi.id_order = so.id_order
WHERE so.id_customer = 2
GROUP BY so.id_order, so.order_date, so.status
ORDER BY so.order_date DESC, so.id_order DESC
LIMIT 5;

-- В индекс входят только отпущенные заказы. Для связи с позициями нужен id_order.
CREATE INDEX lab7_released_date ON sales_order (order_date)
    INCLUDE (id_order) WHERE status = 'released';

-- Сначала выбираем клиента, затем читаем его заказы от новых к старым.
CREATE INDEX lab7_customer_recent ON sales_order (id_customer, order_date DESC, id_order DESC);
ANALYZE;

-- 1. После оптимизации.
EXPLAIN (ANALYZE, BUFFERS)
SELECT p.article, p.product_name, SUM(oi.quantity) AS sold_quantity,
       SUM(oi.quantity * oi.sale_price) AS revenue
FROM sales_order AS so
JOIN order_item AS oi ON oi.id_order = so.id_order
JOIN product AS p ON p.article = oi.article
WHERE so.status = 'released'
  AND so.order_date >= TIMESTAMP '2026-06-01'
  AND so.order_date < TIMESTAMP '2026-06-02'
GROUP BY p.article, p.product_name
ORDER BY revenue DESC, p.article;

-- 2. После оптимизации.
EXPLAIN (ANALYZE, BUFFERS)
WITH recent AS (
    SELECT id_order, order_date, status
    FROM sales_order
    WHERE id_customer = 2
    ORDER BY order_date DESC, id_order DESC
    LIMIT 5
)
SELECT so.id_order, so.order_date, so.status,
       SUM(oi.quantity) AS total_quantity,
       SUM(oi.quantity * oi.sale_price) AS amount
FROM recent AS so
LEFT JOIN order_item AS oi ON oi.id_order = so.id_order
GROUP BY so.id_order, so.order_date, so.status
ORDER BY so.order_date DESC, so.id_order DESC;

-- Обе проверки должны вернуть 0. EXCEPT ALL учитывает повторы.
WITH old_result AS (
SELECT p.article, p.product_name, SUM(oi.quantity) AS sold_quantity,
       SUM(oi.quantity * oi.sale_price) AS revenue
FROM sales_order AS so
JOIN order_item AS oi ON oi.id_order = so.id_order
JOIN product AS p ON p.article = oi.article
WHERE so.status = 'released'
  AND so.order_date::date = DATE '2026-06-01'
GROUP BY p.article, p.product_name
ORDER BY revenue DESC, p.article
), new_result AS (
SELECT p.article, p.product_name, SUM(oi.quantity) AS sold_quantity,
       SUM(oi.quantity * oi.sale_price) AS revenue
FROM sales_order AS so
JOIN order_item AS oi ON oi.id_order = so.id_order
JOIN product AS p ON p.article = oi.article
WHERE so.status = 'released'
  AND so.order_date >= TIMESTAMP '2026-06-01'
  AND so.order_date < TIMESTAMP '2026-06-02'
GROUP BY p.article, p.product_name
ORDER BY revenue DESC, p.article
)
SELECT COUNT(*) AS differences
FROM (
    (TABLE old_result EXCEPT ALL TABLE new_result)
    UNION ALL
    (TABLE new_result EXCEPT ALL TABLE old_result)
) AS diff;

WITH old_result AS (
SELECT so.id_order, so.order_date, so.status,
       SUM(oi.quantity) AS total_quantity,
       SUM(oi.quantity * oi.sale_price) AS amount
FROM sales_order AS so
LEFT JOIN order_item AS oi ON oi.id_order = so.id_order
WHERE so.id_customer = 2
GROUP BY so.id_order, so.order_date, so.status
ORDER BY so.order_date DESC, so.id_order DESC
LIMIT 5
), new_result AS (
WITH recent AS (
    SELECT id_order, order_date, status
    FROM sales_order
    WHERE id_customer = 2
    ORDER BY order_date DESC, id_order DESC
    LIMIT 5
)
SELECT so.id_order, so.order_date, so.status,
       SUM(oi.quantity) AS total_quantity,
       SUM(oi.quantity * oi.sale_price) AS amount
FROM recent AS so
LEFT JOIN order_item AS oi ON oi.id_order = so.id_order
GROUP BY so.id_order, so.order_date, so.status
ORDER BY so.order_date DESC, so.id_order DESC
)
SELECT COUNT(*) AS differences
FROM (
    (TABLE old_result EXCEPT ALL TABLE new_result)
    UNION ALL
    (TABLE new_result EXCEPT ALL TABLE old_result)
) AS diff;

ROLLBACK;
