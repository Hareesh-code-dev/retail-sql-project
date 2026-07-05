SELECT TOP 20
    o.OrderID,
    c.FirstName + ' ' + c.LastName AS CustomerName,
    s.StoreName,
    co.CountryName,
    o.OrderDate,
    o.Status
FROM Orders o
JOIN Customers c ON c.CustomerID = o.CustomerID
JOIN Stores s ON s.StoreID = o.StoreID


-- Query 2: Total revenue by country
-- Demonstrates: GROUP BY, aggregate functions, multi-table joins
-- ----------------------------------------------------------------
SELECT 
    co.CountryName,
    COUNT(DISTINCT o.OrderID) AS TotalOrders,
    SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
FROM Orders o
JOIN Stores s ON s.StoreID = o.StoreID
JOIN Countries co ON co.CountryID = s.CountryID
JOIN OrderDetails od ON od.OrderID = o.OrderID
GROUP BY co.CountryName
ORDER BY TotalRevenue DESC;

JOIN Countries co ON co.CountryID = s.CountryID;


USE RetailMultinationalDB;
GO

SELECT TOP 10
    p.ProductName,
    c.CategoryName,
    SUM(od.Quantity) AS TotalUnitsSold,
    SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
FROM OrderDetails od
JOIN Products p ON p.ProductID = od.ProductID
JOIN Categories c ON c.CategoryID = p.CategoryID
GROUP BY p.ProductName, c.CategoryName
ORDER BY TotalRevenue DESC;


-- ----------------------------------------------------------------
-- Query 4: Monthly sales trend (last 12 months)
-- Demonstrates: GROUP BY on date parts, aggregate functions, 
--               date filtering
-- ----------------------------------------------------------------
SELECT 
    YEAR(o.OrderDate) AS OrderYear,
    MONTH(o.OrderDate) AS OrderMonth,
    COUNT(DISTINCT o.OrderID) AS TotalOrders,
    SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
FROM Orders o
JOIN OrderDetails od ON od.OrderID = o.OrderID
WHERE o.OrderDate >= DATEADD(MONTH, -12, GETDATE())
GROUP BY YEAR(o.OrderDate), MONTH(o.OrderDate)
ORDER BY OrderYear, OrderMonth;


-- ----------------------------------------------------------------
-- Query 5: Customers who have never placed an order
-- Demonstrates: LEFT JOIN with IS NULL pattern (anti-join)
-- ----------------------------------------------------------------
SELECT 
    c.CustomerID,
    c.FirstName + ' ' + c.LastName AS CustomerName,
    c.Email,
    c.JoinDate
FROM Customers c
LEFT JOIN Orders o ON o.CustomerID = c.CustomerID
WHERE o.OrderID IS NULL;

-- ----------------------------------------------------------------
-- Query 6: Employees who sold more than the average employee
-- Demonstrates: subquery with aggregate function in WHERE clause
-- ----------------------------------------------------------------
SELECT 
    e.EmployeeID,
    e.FirstName + ' ' + e.LastName AS EmployeeName,
    e.Role,
    s.StoreName,
    COUNT(o.OrderID) AS TotalOrdersHandled
FROM Employees e
JOIN Orders o ON o.EmployeeID = e.EmployeeID
JOIN Stores s ON s.StoreID = e.StoreID
GROUP BY e.EmployeeID, e.FirstName, e.LastName, e.Role, s.StoreName
HAVING COUNT(o.OrderID) > (
    SELECT AVG(OrderCountPerEmployee)
    FROM (
        SELECT COUNT(OrderID) AS OrderCountPerEmployee
        FROM Orders
        GROUP BY EmployeeID
    ) AS EmployeeOrderCounts
)
ORDER BY TotalOrdersHandled DESC;

-- ----------------------------------------------------------------
-- Query 7: Top-performing store per country (by revenue)
-- Demonstrates: Window function - RANK() OVER (PARTITION BY ...)
-- ----------------------------------------------------------------
WITH StoreRevenue AS (
    SELECT 
        s.StoreID,
        s.StoreName,
        co.CountryName,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
    FROM Stores s
    JOIN Countries co ON co.CountryID = s.CountryID
    JOIN Orders o ON o.StoreID = s.StoreID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY s.StoreID, s.StoreName, co.CountryName
),
RankedStores AS (
    SELECT 
        StoreName,
        CountryName,
        TotalRevenue,
        RANK() OVER (PARTITION BY CountryName ORDER BY TotalRevenue DESC) AS RevenueRank
    FROM StoreRevenue
)
SELECT StoreName, CountryName, TotalRevenue, RevenueRank
FROM RankedStores
WHERE RevenueRank = 1
ORDER BY TotalRevenue DESC;


-- ----------------------------------------------------------------
-- Query 8: Running total of revenue by month
-- Demonstrates: Window function - SUM() OVER (ORDER BY ...) 
--               for cumulative running total
-- ----------------------------------------------------------------
WITH MonthlyRevenue AS (
    SELECT 
        YEAR(o.OrderDate) AS OrderYear,
        MONTH(o.OrderDate) AS OrderMonth,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS MonthRevenue
    FROM Orders o
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY YEAR(o.OrderDate), MONTH(o.OrderDate)
)
SELECT 
    OrderYear,
    OrderMonth,
    MonthRevenue,
    SUM(MonthRevenue) OVER (ORDER BY OrderYear, OrderMonth 
                             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS RunningTotal
FROM MonthlyRevenue
ORDER BY OrderYear, OrderMonth;


-- ----------------------------------------------------------------
-- Query 9: Customer lifetime value ranking
-- Demonstrates: CTE + Window function - RANK() OVER (ORDER BY ...)
-- ----------------------------------------------------------------
WITH CustomerValue AS (
    SELECT 
        c.CustomerID,
        c.FirstName + ' ' + c.LastName AS CustomerName,
        co.CountryName,
        COUNT(DISTINCT o.OrderID) AS TotalOrders,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS LifetimeValue
    FROM Customers c
    JOIN Countries co ON co.CountryID = c.CountryID
    JOIN Orders o ON o.CustomerID = c.CustomerID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY c.CustomerID, c.FirstName, c.LastName, co.CountryName
)
SELECT 
    CustomerID,
    CustomerName,
    CountryName,
    TotalOrders,
    LifetimeValue,
    RANK() OVER (ORDER BY LifetimeValue DESC) AS ValueRank
FROM CustomerValue
ORDER BY ValueRank;


-- ----------------------------------------------------------------
-- Query 9b: Customer lifetime value ranking (INCLUDING zero-order customers)
-- Demonstrates: LEFT JOIN + COALESCE/ISNULL + RANK() OVER
-- ------------------------------------------------------------
-- Difference from Query 9: Query 9 used INNER JOIN, which silently
-- excludes the 15 "orphan" customers added earlier (no matching
-- Orders row = no output row at all). This version uses LEFT JOIN
-- so ALL customers appear, even those with zero orders - their
-- TotalOrders and LifetimeValue show as 0 instead of being dropped.
-- This is a common interview point: INNER JOIN vs LEFT JOIN changes
-- which rows survive when there's no match on the other side.
-- ----------------------------------------------------------------
WITH CustomerValue AS (
    SELECT 
        c.CustomerID,
        c.FirstName + ' ' + c.LastName AS CustomerName,
        co.CountryName,
        COUNT(DISTINCT o.OrderID) AS TotalOrders,
        -- COALESCE/ISNULL: if a customer has no OrderDetails rows at all,
        -- SUM() would return NULL instead of 0 - so we default it to 0.
        ISNULL(SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)), 0) AS LifetimeValue
    FROM Customers c
    JOIN Countries co ON co.CountryID = c.CountryID
    LEFT JOIN Orders o ON o.CustomerID = c.CustomerID
    LEFT JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY c.CustomerID, c.FirstName, c.LastName, co.CountryName
)
SELECT 
    CustomerID,
    CustomerName,
    CountryName,
    TotalOrders,
    LifetimeValue,
    RANK() OVER (ORDER BY LifetimeValue DESC) AS ValueRank
FROM CustomerValue
ORDER BY ValueRank;

-- ----------------------------------------------------------------
-- Query 10: Products frequently returned
-- Demonstrates: JOIN across 3 tables, GROUP BY, HAVING (filter 
--               on aggregate result, unlike WHERE which filters 
--               rows before aggregation)
-- ----------------------------------------------------------------
SELECT 
    p.ProductName,
    c.CategoryName,
    COUNT(r.ReturnID) AS TotalReturns,
    SUM(r.RefundAmount) AS TotalRefunded
FROM Returns r
JOIN OrderDetails od ON od.OrderDetailID = r.OrderDetailID
JOIN Products p ON p.ProductID = od.ProductID
JOIN Categories c ON c.CategoryID = p.CategoryID
GROUP BY p.ProductName, c.CategoryName
HAVING COUNT(r.ReturnID) > 5
ORDER BY TotalReturns DESC;

-- ----------------------------------------------------------------
-- Query 11: Year-over-year revenue growth by country
-- Demonstrates: Window function - LAG() to access prior row's value,
--               used for period-over-period comparison
-- ----------------------------------------------------------------
WITH YearlyRevenue AS (
    SELECT 
        co.CountryName,
        YEAR(o.OrderDate) AS OrderYear,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS YearRevenue
    FROM Orders o
    JOIN Stores s ON s.StoreID = o.StoreID
    JOIN Countries co ON co.CountryID = s.CountryID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY co.CountryName, YEAR(o.OrderDate)
)
SELECT 
    CountryName,
    OrderYear,
    YearRevenue,
    LAG(YearRevenue) OVER (PARTITION BY CountryName ORDER BY OrderYear) AS PreviousYearRevenue,
    YearRevenue - LAG(YearRevenue) OVER (PARTITION BY CountryName ORDER BY OrderYear) AS RevenueChange,
    CAST(
        100.0 * (YearRevenue - LAG(YearRevenue) OVER (PARTITION BY CountryName ORDER BY OrderYear)) 
        / NULLIF(LAG(YearRevenue) OVER (PARTITION BY CountryName ORDER BY OrderYear), 0)
    AS DECIMAL(10,2)) AS PercentGrowth
FROM YearlyRevenue
ORDER BY CountryName, OrderYear;

-- ----------------------------------------------------------------
-- Query 12: Category-wise sales with parent category rollup
-- Demonstrates: Self-join (Categories joined to itself) to resolve
--               parent/child category hierarchy, then aggregate sales
-- ----------------------------------------------------------------
SELECT 
    ParentCat.CategoryName AS ParentCategory,
    ChildCat.CategoryName AS SubCategory,
    COUNT(DISTINCT od.OrderDetailID) AS TotalLineItems,
    SUM(od.Quantity) AS TotalUnitsSold,
    SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
FROM Categories ChildCat
LEFT JOIN Categories ParentCat ON ParentCat.CategoryID = ChildCat.ParentCategoryID
JOIN Products p ON p.CategoryID = ChildCat.CategoryID
JOIN OrderDetails od ON od.ProductID = p.ProductID
GROUP BY ParentCat.CategoryName, ChildCat.CategoryName
ORDER BY ParentCat.CategoryName, TotalRevenue DESC;

-- ----------------------------------------------------------------
-- Query 13: Orders with above-average order value
-- Demonstrates: Subquery in WHERE clause comparing each row 
--               against an aggregate computed across all rows
-- ----------------------------------------------------------------
WITH OrderTotals AS (
    SELECT 
        o.OrderID,
        c.FirstName + ' ' + c.LastName AS CustomerName,
        o.OrderDate,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS OrderValue
    FROM Orders o
    JOIN Customers c ON c.CustomerID = o.CustomerID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY o.OrderID, c.FirstName, c.LastName, o.OrderDate
)
SELECT *
FROM OrderTotals
WHERE OrderValue > (SELECT AVG(OrderValue) FROM OrderTotals)
ORDER BY OrderValue DESC;

-- cross verification result 

WITH OrderTotals AS (
    SELECT 
        o.OrderID,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS OrderValue
    FROM Orders o
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    GROUP BY o.OrderID
)
SELECT 
    MIN(OrderValue) AS MinOrder,
    MAX(OrderValue) AS MaxOrder,
    AVG(OrderValue) AS AvgOrder,
    (SELECT OrderValue FROM OrderTotals ORDER BY OrderValue OFFSET (SELECT COUNT(*)/2 FROM OrderTotals) ROWS FETCH NEXT 1 ROWS ONLY) AS MedianApprox
FROM OrderTotals;

-- ----------------------------------------------------------------
-- Query 14: Employee hierarchy report (manager to staff mapping)
-- Demonstrates: Self-join on Employees table to resolve 
--               manager-employee relationships
-- ----------------------------------------------------------------
SELECT 
    mgr.FirstName + ' ' + mgr.LastName AS ManagerName,
    mgr.Role AS ManagerRole,
    s.StoreName,
    staff.FirstName + ' ' + staff.LastName AS StaffName,
    staff.Role AS StaffRole,
    staff.HireDate
FROM Employees staff
JOIN Employees mgr ON mgr.EmployeeID = staff.ManagerID
JOIN Stores s ON s.StoreID = staff.StoreID
ORDER BY s.StoreName, ManagerName, staff.HireDate;


-- ----------------------------------------------------------------
-- Query 15: Most recent order per customer
-- Demonstrates: Window function - ROW_NUMBER() OVER (PARTITION BY...)
--               to pick the single latest row per group
-- ----------------------------------------------------------------
WITH RankedOrders AS (
    SELECT 
        o.OrderID,
        o.CustomerID,
        c.FirstName + ' ' + c.LastName AS CustomerName,
        o.OrderDate,
        o.Status,
        ROW_NUMBER() OVER (PARTITION BY o.CustomerID ORDER BY o.OrderDate DESC) AS rn
    FROM Orders o
    JOIN Customers c ON c.CustomerID = o.CustomerID
)
SELECT 
    OrderID,
    CustomerID,
    CustomerName,
    OrderDate,
    Status
FROM RankedOrders
WHERE rn = 1
ORDER BY OrderDate DESC;


