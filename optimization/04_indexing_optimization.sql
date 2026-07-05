-- ================================================================
-- STEP 10: INDEXING + EXECUTION PLAN ANALYSIS
-- ================================================================
-- This section demonstrates identifying slow query patterns via
-- execution plans, adding indexes to fix them, and verifying the
-- improvement - including a real troubleshooting case where the
-- first indexing attempt didn't produce the expected result.
-- ================================================================

USE RetailMultinationalDB;
GO

-- ----------------------------------------------------------------
-- INDEX 1: IX_Orders_CustomerID
-- ------------------------------------------------------------
-- BEFORE: Ran this query with no index on CustomerID.
-- Execution plan showed: Clustered Index Scan, Cost: 100%
-- (SQL Server scanned the full ~8,000-row Orders table)
-- ----------------------------------------------------------------
SELECT OrderID, OrderDate, Status
FROM Orders
WHERE CustomerID = 250;

-- Created the index:
CREATE NONCLUSTERED INDEX IX_Orders_CustomerID
ON Orders (CustomerID);
GO

-- ----------------------------------------------------------------
-- AFTER: Re-ran the same query.
-- Execution plan changed to: Index Seek on IX_Orders_CustomerID,
-- Cost: 11% (down from 100%) - SQL Server now jumps directly to
-- matching rows instead of scanning the whole table.
--
-- Screenshots:
--   optimization/screenshots/before_index_scan_orders_customerid.png
--   optimization/screenshots/after_index_seek_orders_customerid.png
-- ----------------------------------------------------------------
SELECT OrderID, OrderDate, Status
FROM Orders
WHERE CustomerID = 250;


-- ----------------------------------------------------------------
-- INDEX 2: IX_OrderDetails_ProductID
-- ------------------------------------------------------------
-- BEFORE: Ran this query with no index on ProductID.
-- Execution plan showed: Clustered Index Scan, Cost: 91%
-- (scanning ~20,000 rows in OrderDetails). SQL Server's plan
-- viewer directly flagged this as a "Missing Index" opportunity,
-- suggesting an index on ProductID that also includes Quantity.
--
-- Screenshot: optimization/screenshots/before_index_scan_orderdetails_productid.png
-- ----------------------------------------------------------------
SELECT ProductID, SUM(Quantity) AS TotalSold
FROM OrderDetails
WHERE ProductID = 50
GROUP BY ProductID;

-- ----------------------------------------------------------------
-- FIRST ATTEMPT: Created a plain index on ProductID only
-- (no INCLUDE columns).
-- ----------------------------------------------------------------
CREATE NONCLUSTERED INDEX IX_OrderDetails_ProductID
ON OrderDetails (ProductID);
GO

-- Re-ran the same query to check the plan:
SELECT ProductID, SUM(Quantity) AS TotalSold
FROM OrderDetails
WHERE ProductID = 50
GROUP BY ProductID;

-- ----------------------------------------------------------------
-- RESULT OF FIRST ATTEMPT: The plan still showed a Clustered Index
-- Scan (cost: 91%), unchanged. This was not a bug - it was a
-- deliberate optimizer decision. The query also needs the Quantity
-- column, which isn't part of the index. Using the index as-is
-- would require an extra Key Lookup per matching row to fetch
-- Quantity from the base table, which the optimizer judged more
-- expensive than simply scanning the table directly.
-- ----------------------------------------------------------------

-- Verified the index actually existed (ruling out a creation
-- failure) before diagnosing the real cause:
SELECT * FROM sys.indexes WHERE name = 'IX_OrderDetails_ProductID';

-- ----------------------------------------------------------------
-- FIX: Dropped the plain index and rebuilt it as a COVERING INDEX
-- using INCLUDE to bundle the Quantity column directly into the
-- index. This lets SQL Server retrieve everything the query needs
-- from the index alone, with no lookup back to the base table.
-- ----------------------------------------------------------------
DROP INDEX IX_OrderDetails_ProductID ON OrderDetails;

CREATE NONCLUSTERED INDEX IX_OrderDetails_ProductID
ON OrderDetails (ProductID)
INCLUDE (Quantity);
GO

-- ----------------------------------------------------------------
-- AFTER (covering index): Re-ran the same query one more time.
-- Execution plan changed to: Index Seek on IX_OrderDetails_ProductID,
-- Cost: 97% of a much cheaper overall plan - confirming the covering
-- index resolved the issue.
--
-- Screenshot: optimization/screenshots/after_index_seek_orderdetails_productid.png
-- ----------------------------------------------------------------
SELECT ProductID, SUM(Quantity) AS TotalSold
FROM OrderDetails
WHERE ProductID = 50
GROUP BY ProductID;


-- ----------------------------------------------------------------
-- FINAL VERIFICATION: confirm both indexes exist with correct
-- definitions, including which columns are INCLUDE-d vs key columns
-- ----------------------------------------------------------------
SELECT 
    t.name AS TableName,
    i.name AS IndexName,
    i.type_desc AS IndexType,
    c.name AS ColumnName,
    ic.is_included_column AS IsIncludedColumn
FROM sys.indexes i
JOIN sys.tables t ON t.object_id = i.object_id
JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
WHERE i.name IN ('IX_Orders_CustomerID', 'IX_OrderDetails_ProductID')
ORDER BY i.name, ic.is_included_column;


BACKUP DATABASE RetailMultinationalDB 
TO DISK = 'C:\SQLBackups\RetailMultinationalDB.bak';
