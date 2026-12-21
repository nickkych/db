
from datetime import datetime, timedelta
from pathlib import Path


ORDER_COUNT = 15_000
CUSTOMER_COUNT = 600
UNORDERED_CUSTOMER_COUNT = 60
ACTIVE_CUSTOMER_COUNT = CUSTOMER_COUNT + 2 - UNORDERED_CUSTOMER_COUNT
PRODUCT_COUNT = 120
SOLD_PRODUCT_COUNT = 108  # The remaining products demonstrate LEFT JOIN ... IS NULL.
PRICE_DATES = [
    datetime(2025, 12, 1),
    datetime(2026, 2, 1),
    datetime(2026, 4, 1),
    datetime(2026, 6, 1),
    datetime(2026, 8, 1),
    datetime(2026, 10, 1),
]


def timestamp(value):
    return f"TIMESTAMP '{value:%Y-%m-%d %H:%M:%S}'"


def price(product_number, moment):
    period = max(i for i, start in enumerate(PRICE_DATES) if start <= moment)
    value = 100 + (product_number % 24) * 11 + period * (3 + product_number % 4)
    return value - (8 if (product_number + period) % 5 == 0 else 0)


def insert_rows(output, table, columns, rows):
    """Keep each INSERT small enough to open the result comfortably in pgAdmin."""
    for start in range(0, len(rows), 400):
        chunk = rows[start:start + 400]
        output.append(f"INSERT INTO {table} ({columns}) VALUES\n" + ",\n".join(chunk) + ";")


def employee_key(role, number):
    if number == 0:
        return ("0101", {"consultant": "000001", "seller": "000002", "cashier": "000003"}[role])
    offset = {"consultant": 0, "seller": 100, "cashier": 200}[role]
    return "0303", f"{offset + number:06d}"


def customer_kind(customer_id):
    return "legal" if customer_id == 2 or customer_id % 4 == 0 else "private"


def test_tax_id(customer_id):
    base = f"{customer_id:09d}"
    weights = (2, 4, 10, 3, 5, 9, 4, 6, 8)
    check_digit = sum(int(digit) * weight for digit, weight in zip(base, weights)) % 11 % 10
    return f"{base}{check_digit}"


orders, items, payments = [], [], []
sold_quantities = [0] * (PRODUCT_COUNT + 1)
start_date = datetime(2026, 1, 1, 9)

for n in range(ORDER_COUNT):
    order_id = n + 3  # IDs 1 and 2 belong to seed.sql.
    ordered_at = start_date + timedelta(days=n % 300, hours=(n // 300) % 9)
    deadline = ordered_at + timedelta(days=3)
    # IDs 1 and 2 come from seed.sql; the last 60 generated customers have no orders.
    customer_id = 1 + (n * 7) % ACTIVE_CUSTOMER_COUNT
    consultant = employee_key("consultant", n % 9)

    if ordered_at >= datetime(2026, 10, 25):
        status = ("created", "paid", "released")[n % 3]
    elif n % 20 == 0:
        status = "cancelled"
    elif n % 17 == 0:
        status = "refused"
    else:
        status = "released"

    paid_at = ordered_at + timedelta(hours=1) if status in ("paid", "released") else None
    released_at = ordered_at + timedelta(hours=2) if status == "released" else None
    orders.append(
        f"({order_id}, {customer_id}, '{consultant[0]}', '{consultant[1]}', "
        f"{timestamp(ordered_at)}, {timestamp(deadline)}, "
        f"{timestamp(paid_at) if paid_at else 'NULL'}, "
        f"{timestamp(released_at) if released_at else 'NULL'}, '{status}')"
    )

    first = n * 7 % SOLD_PRODUCT_COUNT
    product_numbers = [first + 1, (first + 1 + n % 17) % SOLD_PRODUCT_COUNT + 1]
    if n % 3 == 0:
        product_numbers.append((first + 49) % SOLD_PRODUCT_COUNT + 1)

    total = 0
    for product_number in product_numbers:
        quantity = 1 + (n + product_number) % 4
        sale_price = price(product_number, ordered_at)
        total += quantity * sale_price
        items.append(f"({order_id}, 'KB-{product_number:03d}', {quantity}, {sale_price:.2f})")
        if status == "released":
            sold_quantities[product_number] += quantity

    if paid_at:
        cashier = employee_key("cashier", n % 5)
        document_type = "bank_payment_order" if customer_kind(customer_id) == "legal" else "cash_receipt"
        payments.append(
            f"({order_id}, '{cashier[0]}', '{cashier[1]}', "
            f"'{document_type}', {timestamp(paid_at)}, {total:.2f})"
        )

sql = ["BEGIN;", "SET search_path TO kuban_sales, public;"]

employees = []
for role, count, position in (("consultant", 8, 1), ("seller", 4, 2), ("cashier", 4, 3)):
    for n in range(1, count + 1):
        series, number = employee_key(role, n)
        employees.append(
            f"('{series}', '{number}', '{role.title()} Test {n:03d}', "
            f"'200000{position * 100 + n:06d}', DATE '1990-01-01', "
            f"'{'female' if n % 2 else 'male'}', '+7-900-200-{position:02d}{n:02d}', "
            f"'{role}{n + 1}', 'demo-hash-{role}-{n}', {position}, '0101', '000004')"
        )
insert_rows(sql, "employee", "passport_series, passport_number, full_name, tax_id, birth_date, gender, phone, login, password_hash, id_position, supervisor_passport_series, supervisor_passport_number", employees)

customers, individuals, companies = [], [], []
for customer_id in range(3, CUSTOMER_COUNT + 3):
    kind = customer_kind(customer_id)
    customers.append(f"({customer_id}, '{kind}', DATE '2025-01-01')")
    if kind == "private":
        individuals.append(
            f"({customer_id}, '0404', '{customer_id:06d}', 'Customer Test {customer_id:04d}', "
            f"DATE '1995-01-01', 'Krasnodar, address {customer_id}', '+7-900-300-{customer_id:04d}')"
        )
    else:
        companies.append(
            f"({customer_id}, '{test_tax_id(customer_id)}', 'L-2026-{customer_id:06d}', "
            f"'Company Test {customer_id:04d}', "
            f"'Krasnodar, office {customer_id}', '+7-900-400-{customer_id:04d}', "
            f"'Bank details {customer_id}', 'retailer')"
        )
insert_rows(sql, "customer", "id_customer, customer_type, registration_date", customers)
insert_rows(sql, "individual_customer", "id_customer, passport_series, passport_number, full_name, birth_date, address, phone", individuals)
insert_rows(sql, "legal_entity", "id_customer, tax_id, license_number, company_name, legal_address, phone, bank_details, company_category", companies)

brands = ("North", "Sol", "Terra")
insert_rows(sql, "brand", "short_name, creation_year, owner_country, description", [
    f"('{brand}', {2010 + i}, 'Russia', 'Test brand {brand}')" for i, brand in enumerate(brands)
])
insert_rows(sql, "brand_line", "line_name, brand_name, slogan, description", [
    f"('{line}', '{brand}', 'Test slogan', 'Test line')"
    for brand in brands for line in ("Core", "Plus")
])

products, price_history = [], []
for product_number in range(1, PRODUCT_COUNT + 1):
    brand = brands[(product_number - 1) // 40]
    line = "Core" if (product_number - 1) % 40 < 20 else "Plus"
    reserve = 0 if product_number == 1 else 50
    stock = reserve + (20 if product_number % 2 == 0 else 0)
    products.append(
        f"('KB-{product_number:03d}', '{brand}', '{line}', 'Catalog item {product_number:03d}', "
        f"'CERT-{product_number:03d}', 'box', {stock})"
    )
    for moment in PRICE_DATES:
        price_history.append(
            f"('KB-{product_number:03d}', {timestamp(moment)}, {price(product_number, moment):.2f})"
        )
insert_rows(sql, "product", "article, brand_name, line_name, product_name, certificate_number, packaging, stock_quantity", products)
insert_rows(sql, "product_price", "article, price_date, price_value", price_history)

receipts, receipt_items = [], []
for receipt_id in range(2, 92):
    seller = employee_key("seller", receipt_id % 5)
    initial_receipt = receipt_id <= 61
    receipt_date = datetime(2025, 12, 20, 10) if initial_receipt else datetime(2026, 6, 1, 10)
    receipts.append(
        f"({receipt_id}, '{seller[0]}', '{seller[1]}', '1', {timestamp(receipt_date)})"
    )
    first_product = 2 * (receipt_id - 2) + 1 if initial_receipt else 4 * (receipt_id - 62) + 2
    product_numbers = (first_product, first_product + (1 if initial_receipt else 2))
    for product_number in product_numbers:
        quantity = (sold_quantities[product_number] + (0 if product_number == 1 else 50)) if initial_receipt else 20
        receipt_items.append(f"({receipt_id}, 'KB-{product_number:03d}', {quantity}, 70.00)")
insert_rows(sql, "goods_receipt", "id_receipt, seller_passport_series, seller_passport_number, test, receipt_date", receipts)
insert_rows(sql, "goods_receipt_item", "id_receipt, article, quantity, purchase_price", receipt_items)

insert_rows(sql, "sales_order", "id_order, id_customer, consultant_passport_series, consultant_passport_number, order_date, redemption_deadline, payment_date, release_date, status", orders)
insert_rows(sql, "order_item", "id_order, article, quantity, sale_price", items)
insert_rows(sql, "payment_document", "id_order, cashier_passport_series, cashier_passport_number, document_type, payment_date, amount", payments)

for table, column in (("customer", "id_customer"), ("goods_receipt", "id_receipt"), ("sales_order", "id_order")):
    sql.append(
        f"SELECT setval(pg_get_serial_sequence('kuban_sales.{table}', '{column}'), "
        f"(SELECT max({column}) FROM {table}));"
    )
sql.append("COMMIT;")

output_path = Path(__file__).with_name("generated_test_data.sql")
output_path.write_text("\n\n".join(sql) + "\n", encoding="utf-8")
print(f"Generated {output_path.name}: {CUSTOMER_COUNT} customers, {PRODUCT_COUNT} products, {ORDER_COUNT} orders")
