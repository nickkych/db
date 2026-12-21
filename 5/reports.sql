SET search_path TO kuban_sales, public;

-- 1
WITH sold AS ( -- Проданные товары по артикулам. Считает количество и выручку по завершённым продажам.
    SELECT p.article,
           SUM(oi.quantity) AS sold_quantity,
           SUM(oi.quantity * oi.sale_price) AS sales_revenue
    FROM product AS p
    JOIN order_item AS oi ON oi.article = p.article
    JOIN sales_order AS so ON so.id_order = oi.id_order
    WHERE so.status = 'released'
    GROUP BY p.article
), purchased AS ( -- Закупочная стоимость по артикулам для расчёта прибыли.
    SELECT article, SUM(quantity * purchase_price) AS purchase_cost
    FROM goods_receipt_item
    GROUP BY article
), price_range AS ( -- Минимальная и максимальная цена товара.
    SELECT article, MIN(price_value) AS min_price, MAX(price_value) AS max_price
    FROM product_price
    GROUP BY article
)
SELECT p.product_name, p.line_name AS product_group, p.article,
       p.brand_name AS manufacturer, p.stock_quantity,
       COALESCE(s.sold_quantity, 0) AS sold_quantity,
       COALESCE(s.sales_revenue, 0) AS sales_revenue,
       COALESCE(pc.purchase_cost, 0) AS purchase_cost,
       COALESCE(s.sales_revenue, 0) - COALESCE(pc.purchase_cost, 0) AS profit,
       pr.min_price, pr.max_price
FROM product AS p
LEFT JOIN sold AS s ON s.article = p.article
LEFT JOIN purchased AS pc ON pc.article = p.article
LEFT JOIN price_range AS pr ON pr.article = p.article
ORDER BY p.article;

-- 2
WITH order_value AS ( -- Стоимость каждого заказа
    SELECT oi.id_order, SUM(oi.quantity * oi.sale_price) AS amount
    FROM order_item AS oi
    GROUP BY oi.id_order
), order_stats AS ( -- Сводка заказов, сумм, дат и возвратов по клиенту.
    SELECT so.id_customer, COUNT(so.id_order) AS order_count,
           COALESCE(SUM(ov.amount), 0) AS order_amount,
           MIN(so.order_date) AS first_order_date,
           MAX(so.order_date) AS last_order_date,
           COUNT(*) FILTER (WHERE so.status IN ('refused')) AS return_count,
           COALESCE(SUM(ov.amount) FILTER
               (WHERE so.status IN ('refused')), 0) AS returned_amount
    FROM sales_order AS so
    LEFT JOIN order_value AS ov ON ov.id_order = so.id_order
    GROUP BY so.id_customer
), payment_stats AS ( -- Сумма перечислений по платёжным документам.
    SELECT so.id_customer, SUM(pd.amount) AS paid_amount
    FROM payment_document AS pd
    JOIN sales_order AS so ON so.id_order = pd.id_order
    GROUP BY so.id_customer

), last_order_ranked AS ( --Сортируем и выдаем ранги по последним заказам
    SELECT so.id_customer, so.order_date,
           COALESCE(ov.amount, 0) AS amount,
           ROW_NUMBER() OVER (
               PARTITION BY so.id_customer
               ORDER BY so.order_date DESC, so.id_order DESC
           ) AS row_num
    FROM sales_order AS so
    LEFT JOIN order_value AS ov ON ov.id_order = so.id_order
),
last_order AS ( --Берем именно последний заказ
    SELECT id_customer, order_date, amount
    FROM last_order_ranked
    WHERE row_num = 1
)
SELECT le.company_name, le.legal_address, le.phone,
       COALESCE(os.order_count, 0) AS order_count,
       COALESCE(os.order_amount, 0) AS order_amount,
       COALESCE(ps.paid_amount, 0) AS paid_amount,
       CASE WHEN os.order_count IS NULL THEN 0
            ELSE ROUND(os.order_count::numeric /
                 ((EXTRACT(YEAR FROM os.last_order_date)::int -
                   EXTRACT(YEAR FROM os.first_order_date)::int) * 12 +
                   EXTRACT(MONTH FROM os.last_order_date)::int -
                   EXTRACT(MONTH FROM os.first_order_date)::int + 1), 2)
       END AS orders_per_month,
       last_order.order_date AS last_order_date,
       last_order.amount AS last_order_amount,
       COALESCE(os.return_count, 0) AS return_count,
       COALESCE(os.returned_amount, 0) AS returned_amount
FROM legal_entity AS le
LEFT JOIN order_stats AS os ON os.id_customer = le.id_customer
LEFT JOIN payment_stats AS ps ON ps.id_customer = le.id_customer
LEFT JOIN last_order ON last_order.id_customer = le.id_customer
ORDER BY le.company_name, le.id_customer;

-- 3
WITH receipt_stats AS (
    -- Кол-во накладных, в которых упоминается товар
    SELECT gri.article,
           COUNT(DISTINCT gri.id_receipt) AS receipt_count
    FROM goods_receipt_item AS gri
    GROUP BY gri.article
),
sales_stats AS (
    -- Общие продажи released: кол-во, доход, первая и последняя продажа
    SELECT oi.article,
           SUM(oi.quantity) AS total_qty_sold,
           SUM(oi.quantity * oi.sale_price) AS total_revenue,
           MIN(so.order_date) AS first_sale_date,
           MAX(so.order_date) AS last_sale_date
    FROM order_item AS oi
    JOIN sales_order AS so ON so.id_order = oi.id_order
    WHERE so.status = 'released'
    GROUP BY oi.article
)
SELECT p.product_name AS article_name,
       p.line_name AS group_name,
       p.brand_name AS manufacturer_name,
       COALESCE(rs.receipt_count, 0) AS receipt_count,
       COALESCE(ss.total_qty_sold, 0) AS total_qty_sold,
       COALESCE(ss.total_revenue, 0) AS total_revenue,
       p.stock_quantity AS stock_qty,
       COALESCE(ROUND(
           ss.total_qty_sold::numeric
             / NULLIF(ss.last_sale_date::date - ss.first_sale_date::date, 0), 2
       ), 0) AS sales_rate,
       COALESCE(
           p.stock_quantity::numeric
             / NULLIF(
                 ss.total_qty_sold::numeric
                   / NULLIF(ss.last_sale_date::date - ss.first_sale_date::date, 0),
                 0
             ),
           0
       ) AS estimated_days_to_sell
FROM product AS p
LEFT JOIN receipt_stats rs ON rs.article = p.article
LEFT JOIN sales_stats   ss ON ss.article = p.article
WHERE ss.first_sale_date IS NOT NULL
  AND ss.last_sale_date >= ss.first_sale_date
  AND ss.total_qty_sold > 0
ORDER BY estimated_days_to_sell DESC
LIMIT 10;

-- 4
WITH order_value AS ( -- Стоимость заказа
    SELECT id_order, SUM(quantity * sale_price) AS amount
    FROM order_item
    GROUP BY id_order
), company_stats AS ( -- Сводка заказов, возвратов и средней суммы заказа.
    SELECT so.id_customer, COUNT(so.id_order) AS order_count,
           COALESCE(SUM(ov.amount), 0) AS order_amount,
           COALESCE(SUM(ov.amount) FILTER
               (WHERE so.status IN ('refused')), 0) AS returned_amount,
           AVG(COALESCE(ov.amount, 0)) AS average_order_amount
    FROM sales_order AS so
    LEFT JOIN order_value AS ov ON ov.id_order = so.id_order
    GROUP BY so.id_customer
), payment_stats AS ( -- Сумма оплат по платёжным документам.
    SELECT so.id_customer, SUM(pd.amount) AS paid_amount
    FROM sales_order AS so
    JOIN payment_document AS pd ON pd.id_order = so.id_order
    GROUP BY so.id_customer
), product_stats AS ( -- Количество и сумма товаров клиента без возвратных заказов.
    SELECT so.id_customer, oi.article,
           SUM(oi.quantity) AS product_quantity,
           SUM(oi.quantity * oi.sale_price) AS product_amount
    FROM sales_order AS so
    JOIN order_item AS oi ON oi.id_order = so.id_order
    WHERE so.status NOT IN ('refused')
    GROUP BY so.id_customer, oi.article
), ranked_products AS ( -- Выбор самого популярного товара и расчёт общих итогов.
    SELECT product_stats.*,
           ROW_NUMBER() OVER (PARTITION BY id_customer
                              ORDER BY product_quantity DESC, article) AS place,
           SUM(product_quantity) OVER (PARTITION BY id_customer) AS total_quantity,
           SUM(product_amount) OVER (PARTITION BY id_customer) AS total_amount
    FROM product_stats
), report AS ( -- Финальная сводка по компании и расчёт чистого дохода.
    SELECT le.id_customer, le.company_name, le.legal_address, le.phone,
           cs.order_count, cs.order_amount, cs.returned_amount,
           cs.order_amount - cs.returned_amount AS net_income,
           ps.paid_amount, cs.average_order_amount,
           p.product_name AS most_popular_product,
           ROUND(100 * rp.product_quantity::numeric /
                 NULLIF(rp.total_quantity, 0), 2) AS popular_share_quantity_pct,
           ROUND(100 * rp.product_amount /
                 NULLIF(rp.total_amount, 0), 2) AS popular_share_amount_pct
    FROM legal_entity AS le
    JOIN company_stats AS cs ON cs.id_customer = le.id_customer
    LEFT JOIN payment_stats AS ps ON ps.id_customer = le.id_customer
    LEFT JOIN ranked_products AS rp ON rp.id_customer = le.id_customer AND rp.place = 1
    LEFT JOIN product AS p ON p.article = rp.article
)
SELECT company_name, legal_address, phone, order_count, order_amount,
       COALESCE(paid_amount, 0) AS paid_amount,
       ROUND(average_order_amount, 2) AS average_order_amount,
       most_popular_product, popular_share_quantity_pct,
       popular_share_amount_pct
FROM report
ORDER BY company_name, id_customer
LIMIT 10;

-- 5
DO $report_5$
DECLARE
    report_year integer := 2026;  -- Change this year as needed.
    last_month integer;
    month_columns text;
    statement text;
BEGIN
    IF report_year = EXTRACT(YEAR FROM CURRENT_DATE)::integer THEN
        last_month := EXTRACT(MONTH FROM CURRENT_DATE)::integer;
    ELSIF report_year < EXTRACT(YEAR FROM CURRENT_DATE)::integer THEN
        last_month := 12;
    ELSE
        last_month := 0;
    END IF;

    SELECT string_agg(
        format(', COALESCE(SUM(ov.quantity) FILTER (WHERE so.status = ''released'' AND EXTRACT(MONTH FROM so.order_date) = %s), 0) AS month_%s_quantity'
               || ', COALESCE(SUM(ov.amount) FILTER (WHERE so.status = ''released'' AND EXTRACT(MONTH FROM so.order_date) = %s), 0) AS month_%s_amount',
               m, lpad(m::text, 2, '0'), m, lpad(m::text, 2, '0')),
        '' ORDER BY m
    ) INTO month_columns
    FROM generate_series(1, last_month) AS m;

    DROP TABLE IF EXISTS pg_temp.report_5;
    statement := format($sql$
        CREATE TEMP TABLE report_5 AS
        WITH order_value AS ( -- Агрегаты заказа для годовых и месячных колонок.
            SELECT id_order, SUM(quantity) AS quantity,
                   SUM(quantity * sale_price) AS amount
            FROM kuban_sales.order_item
            GROUP BY id_order
        )
        SELECT le.company_name, le.legal_address, le.phone,
               COUNT(so.id_order) AS orders_year,
               COALESCE(SUM(ov.amount), 0) AS order_amount_year,
               COALESCE(SUM(ov.quantity), 0) AS ordered_quantity_year%s
        FROM kuban_sales.legal_entity AS le
        LEFT JOIN kuban_sales.sales_order AS so
          ON so.id_customer = le.id_customer
         AND so.order_date >= make_date(%s, 1, 1)
         AND so.order_date < make_date(%s + 1, 1, 1)
        LEFT JOIN order_value AS ov ON ov.id_order = so.id_order
        GROUP BY le.id_customer, le.company_name, le.legal_address, le.phone
        ORDER BY le.company_name, le.id_customer
    $sql$, COALESCE(month_columns, ''), report_year, report_year);
    EXECUTE statement;
END
$report_5$;

SELECT * FROM pg_temp.report_5;
