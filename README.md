# Retail Multinational SQL Project

A comprehensive SQL Server portfolio project simulating a medium-size multinational retail company, built to demonstrate core SQL fundamentals commonly tested in data engineering and analyst interviews: schema design, realistic data generation, complex queries, stored procedures, triggers, functions, and query optimization.

**Tool:** SQL Server Express + SSMS
**Database:** `RetailMultinationalDB`
**Domain:** Retail company operating across 8 countries (US, Canada, UK, Germany, France, India, Australia, Japan)

---

## Project Structure

retail-sql-project/
├── schema/
│   └── 01_schema_and_data.sql       # Table definitions + data generation
├── queries/
│   └── 02_core_queries.sql          # 15 queries: joins, CTEs, window functions
├── procedures/
│   └── 03_procedures_triggers_functions.sql
├── optimization/
│   ├── 04_indexing_optimization.sql
│   └── screenshots/                 # Before/after execution plans
└── README.md

---

 ---

## Database Schema

13 tables across three categories, with realistic foreign key relationships and two self-referencing hierarchies (Categories → parent/child, Employees → manager/staff):

**Reference tables:** Countries, Categories, Suppliers, Stores, Employees, Products, Customers
**Transactional tables:** Orders, OrderDetails, Payments, Returns
**Supporting tables:** Inventory, Promotions

A 14th table, `OrderStatusAudit`, was added later to support trigger-based audit logging.

### Data Volume

| Table | Rows |
|---|---|
| Countries | 8 |
| Categories | 10 |
| Suppliers | 24 |
| Stores | 16 |
| Employees | 64 |
| Products | 120 |
| Customers | 615 (including 15 intentional "zero-order" customers for testing) |
| Orders | ~7,992 |
| OrderDetails | ~19,967 |
| Payments | ~7,992 |
| Inventory | 1,920 |
| Returns | ~1,359 |

Data was intentionally generated at realistic volume (rather than a handful of toy rows) so that indexing, execution plans, and aggregate queries would behave meaningfully — a small dataset makes most SQL optimizer decisions trivial and uninteresting.

---

## Notable Bugs Encountered and Fixed

Building this dataset surfaced a recurring, subtle SQL Server behavior worth documenting: **`SELECT TOP (expr) ... ORDER BY NEWID()` can be evaluated once for an entire query instead of per output row**, causing "random" values to collapse to a single repeated value across every row. This bit the project three separate times during data generation:

1. **OrderDetails**: every order received exactly 1 line item instead of a random 1–4.
2. **Orders**: every row was assigned the same Store and same Employee instead of varying per row.
3. **Customers**: every customer received the identical First/Last name (only the auto-incrementing ID actually varied).
4. **Returns**: a WHERE filter intended to keep ~7% of rows instead matched close to 100% of rows.

**Fix pattern used throughout:** materialize the random value inside its own `CROSS APPLY` subquery (or a CTE) *before* using it in a `WHERE`, `TOP()`, or `JOIN` condition. This forces SQL Server to re-evaluate `NEWID()` fresh for every source row rather than folding it into a single constant for the whole query. Full before/after code and explanation for each fix is documented inline in `schema/01_schema_and_data.sql`.

---

## Core Queries (`queries/02_core_queries.sql`)

15 queries covering the SQL patterns most commonly asked about in interviews:

1. Multi-table JOIN (Orders → Customers → Stores → Countries)
2. GROUP BY aggregation (revenue by country)
3. TOP N with aggregation (top 10 products by revenue)
4. Date-based GROUP BY (monthly sales trend)
5. LEFT JOIN + IS NULL anti-join pattern (customers with zero orders)
6. Subquery with aggregate in HAVING (employees above average order count)
7. Window function: `RANK() OVER (PARTITION BY ...)` (top store per country)
8. Window function: `SUM() OVER (ORDER BY ...)` (running revenue total)
9. CTE + `RANK()` for customer lifetime value ranking (both INNER JOIN and LEFT JOIN variants, to show the difference in which rows survive)
10. HAVING clause filter (frequently returned products)
11. Window function: `LAG()` for year-over-year growth comparison
12. Self-join for parent/child category rollup
13. Subquery in WHERE clause (orders above average value)
14. Self-join for employee manager/staff hierarchy
15. Window function: `ROW_NUMBER() OVER (PARTITION BY ...)` (most recent order per customer)

---

## Stored Procedures, Triggers, and Functions (`procedures/03_procedures_triggers_functions.sql`)

**Stored Procedures:**
- `sp_GetCustomerOrderHistory` — parameterized order history lookup
- `sp_ProcessReturn` — encapsulates return business logic: validates the order line exists, prevents duplicate returns, calculates refund automatically
- `sp_MonthlySalesReport` — optional parameters with sensible defaults (current month/year)

**Triggers:**
- `trg_ReduceInventoryOnOrderDetail` — AFTER INSERT trigger that automatically decrements stock when a new order line item is added
- `trg_AuditOrderStatusChange` — AFTER UPDATE trigger that logs status transitions (old value → new value) to a dedicated audit table, only firing when the Status column specifically changes

**Functions:**
- `fn_GetDiscountedPrice` — scalar function for reusable discount calculations
- `fn_TopProductsByCategory` — table-valued function returning top N products for any given category, reusable like a table in other queries

---

## Indexing and Execution Plan Analysis (`optimization/04_indexing_optimization.sql`)

Two indexes were added after identifying slow query patterns via SSMS's execution plan viewer:

**Index 1 — `IX_Orders_CustomerID`:** Filtering Orders by CustomerID initially used a Clustered Index Scan (cost: 100%). Adding a non-clustered index on CustomerID changed the plan to an Index Seek (cost: 11%).

**Index 2 — `IX_OrderDetails_ProductID`:** This one took two attempts, which is documented in full because it's a genuinely instructive case. A plain index on ProductID alone did *not* change the execution plan — it stayed at a Clustered Index Scan, because the query also needed the `Quantity` column, which wasn't part of the index, so SQL Server judged an extra Key Lookup per row to be more expensive than just scanning the table. The fix was rebuilding the index as a **covering index** using `INCLUDE (Quantity)`, which let SQL Server retrieve everything needed from the index alone — at which point the plan switched to an Index Seek.

See `optimization/screenshots/` for before/after execution plan images.

---

## Skills Demonstrated

- Relational schema design with proper normalization and referential integrity
- Self-referencing hierarchies (parent/child categories, manager/staff employees)
- Complex joins, subqueries, CTEs, and window functions
- Stored procedures with input validation and business logic
- Triggers for automated side effects and audit logging
- Scalar and table-valued functions
- Index design, including diagnosing why an index doesn't get used and fixing it with a covering index
- Debugging subtle SQL Server randomization behavior in bulk data generation

---

## Author

Built as a self-directed portfolio project while transitioning into a Data/Azure Data Engineer role, following ~4.4 years of finance experience. Companion project: [Life Insurance Batch ETL Pipeline](https://github.com/Hareesh-code-dev/Life_