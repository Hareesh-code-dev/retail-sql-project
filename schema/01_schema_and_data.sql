-- ================================================================
-- RETAIL MULTINATIONAL DB - FULL SCHEMA + DATA GENERATION SCRIPT
-- ================================================================
-- Portfolio Project: Medium-size multinational retail company
-- Built in SSMS, SQL Server Express
-- This script is idempotent-ish for reference purposes; it documents
-- the exact process used, including two bugs hit and fixed during
-- data generation (explained inline below).
-- ================================================================

CREATE DATABASE RetailMultinationalDB;
GO

USE RetailMultinationalDB;
GO

-- ================================================================
-- SECTION 1: SCHEMA - TABLE CREATION (dependency order)
-- ================================================================

-- ---- Batch 1: Independent / self-referencing tables ----

CREATE TABLE Countries (
    CountryID INT IDENTITY(1,1) PRIMARY KEY,
    CountryName VARCHAR(100) NOT NULL,
    Region VARCHAR(50) NOT NULL,
    CurrencyCode CHAR(3) NOT NULL
);

CREATE TABLE Categories (
    CategoryID INT IDENTITY(1,1) PRIMARY KEY,
    CategoryName VARCHAR(100) NOT NULL,
    ParentCategoryID INT NULL,
    CONSTRAINT FK_Categories_Parent FOREIGN KEY (ParentCategoryID)
        REFERENCES Categories(CategoryID)
);

-- ---- Batch 2: Tables depending on Batch 1 ----

CREATE TABLE Suppliers (
    SupplierID INT IDENTITY(1,1) PRIMARY KEY,
    SupplierName VARCHAR(150) NOT NULL,
    CountryID INT NOT NULL,
    CONSTRAINT FK_Suppliers_Country FOREIGN KEY (CountryID)
        REFERENCES Countries(CountryID)
);

CREATE TABLE Stores (
    StoreID INT IDENTITY(1,1) PRIMARY KEY,
    StoreName VARCHAR(150) NOT NULL,
    CountryID INT NOT NULL,
    City VARCHAR(100) NOT NULL,
    OpenDate DATE NOT NULL,
    CONSTRAINT FK_Stores_Country FOREIGN KEY (CountryID)
        REFERENCES Countries(CountryID)
);

CREATE TABLE Employees (
    EmployeeID INT IDENTITY(1,1) PRIMARY KEY,
    StoreID INT NOT NULL,
    FirstName VARCHAR(100) NOT NULL,
    LastName VARCHAR(100) NOT NULL,
    Role VARCHAR(50) NOT NULL,
    HireDate DATE NOT NULL,
    ManagerID INT NULL,
    CONSTRAINT FK_Employees_Store FOREIGN KEY (StoreID)
        REFERENCES Stores(StoreID),
    CONSTRAINT FK_Employees_Manager FOREIGN KEY (ManagerID)
        REFERENCES Employees(EmployeeID)
);

CREATE TABLE Products (
    ProductID INT IDENTITY(1,1) PRIMARY KEY,
    ProductName VARCHAR(150) NOT NULL,
    CategoryID INT NOT NULL,
    UnitPrice DECIMAL(10,2) NOT NULL,
    SupplierID INT NOT NULL,
    CONSTRAINT FK_Products_Category FOREIGN KEY (CategoryID)
        REFERENCES Categories(CategoryID),
    CONSTRAINT FK_Products_Supplier FOREIGN KEY (SupplierID)
        REFERENCES Suppliers(SupplierID)
);

CREATE TABLE Customers (
    CustomerID INT IDENTITY(1,1) PRIMARY KEY,
    FirstName VARCHAR(100) NOT NULL,
    LastName VARCHAR(100) NOT NULL,
    CountryID INT NOT NULL,
    JoinDate DATE NOT NULL,
    Email VARCHAR(150) NOT NULL,
    CONSTRAINT FK_Customers_Country FOREIGN KEY (CountryID)
        REFERENCES Countries(CountryID)
);

-- ---- Batch 3: Tables depending on Batch 2 ----

CREATE TABLE Orders (
    OrderID INT IDENTITY(1,1) PRIMARY KEY,
    CustomerID INT NOT NULL,
    StoreID INT NOT NULL,
    EmployeeID INT NOT NULL,
    OrderDate DATETIME NOT NULL,
    Status VARCHAR(30) NOT NULL,
    CONSTRAINT FK_Orders_Customer FOREIGN KEY (CustomerID)
        REFERENCES Customers(CustomerID),
    CONSTRAINT FK_Orders_Store FOREIGN KEY (StoreID)
        REFERENCES Stores(StoreID),
    CONSTRAINT FK_Orders_Employee FOREIGN KEY (EmployeeID)
        REFERENCES Employees(EmployeeID)
);

CREATE TABLE Inventory (
    InventoryID INT IDENTITY(1,1) PRIMARY KEY,
    ProductID INT NOT NULL,
    StoreID INT NOT NULL,
    QuantityOnHand INT NOT NULL,
    LastRestockDate DATE NOT NULL,
    CONSTRAINT FK_Inventory_Product FOREIGN KEY (ProductID)
        REFERENCES Products(ProductID),
    CONSTRAINT FK_Inventory_Store FOREIGN KEY (StoreID)
        REFERENCES Stores(StoreID)
);

CREATE TABLE Promotions (
    PromotionID INT IDENTITY(1,1) PRIMARY KEY,
    ProductID INT NOT NULL,
    DiscountPercent DECIMAL(5,2) NOT NULL,
    StartDate DATE NOT NULL,
    EndDate DATE NOT NULL,
    CONSTRAINT FK_Promotions_Product FOREIGN KEY (ProductID)
        REFERENCES Products(ProductID)
);

-- ---- Batch 4: Tables depending on Batch 3 ----

CREATE TABLE OrderDetails (
    OrderDetailID INT IDENTITY(1,1) PRIMARY KEY,
    OrderID INT NOT NULL,
    ProductID INT NOT NULL,
    Quantity INT NOT NULL,
    UnitPriceAtSale DECIMAL(10,2) NOT NULL,
    Discount DECIMAL(5,2) NOT NULL DEFAULT 0,
    CONSTRAINT FK_OrderDetails_Order FOREIGN KEY (OrderID)
        REFERENCES Orders(OrderID),
    CONSTRAINT FK_OrderDetails_Product FOREIGN KEY (ProductID)
        REFERENCES Products(ProductID)
);

CREATE TABLE Payments (
    PaymentID INT IDENTITY(1,1) PRIMARY KEY,
    OrderID INT NOT NULL,
    PaymentMethod VARCHAR(50) NOT NULL,
    Amount DECIMAL(10,2) NOT NULL,
    PaymentDate DATETIME NOT NULL,
    CONSTRAINT FK_Payments_Order FOREIGN KEY (OrderID)
        REFERENCES Orders(OrderID)
);

CREATE TABLE Returns (
    ReturnID INT IDENTITY(1,1) PRIMARY KEY,
    OrderDetailID INT NOT NULL,
    ReturnDate DATE NOT NULL,
    Reason VARCHAR(200) NULL,
    RefundAmount DECIMAL(10,2) NOT NULL,
    CONSTRAINT FK_Returns_OrderDetail FOREIGN KEY (OrderDetailID)
        REFERENCES OrderDetails(OrderDetailID)
);
GO

-- ================================================================
-- SECTION 2: DATA GENERATION
-- ================================================================
-- NOTE ON RANDOMIZATION BUGS ENCOUNTERED AND FIXED:
--
-- Bug pattern: SQL Server can evaluate an expression like
--   SELECT TOP (random_expr) ... ORDER BY NEWID()
-- ONCE for the whole query instead of freshly per output row,
-- causing every row to receive the SAME "random" value instead of
-- a different one each time. This bit us three times today:
--   1) OrderDetails: every order got exactly 1 line item instead of 1-4.
--   2) Orders: every row got the same StoreID and same EmployeeID
--      (collapsed to a single store/employee for all 8,000 orders).
--   3) Returns: the WHERE filter meant to keep ~7% of rows instead
--      matched ~100% of rows (same value reused for every row check).
--
-- FIX PATTERN: force per-row evaluation by computing the random
-- value inside its own CROSS APPLY subquery (or a CTE) BEFORE using
-- it in a WHERE/TOP/JOIN condition. This forces SQL Server to
-- re-evaluate NEWID() per source row rather than folding it into a
-- single constant for the whole query.
-- ================================================================

-- ---- Countries (8 rows) ----
INSERT INTO Countries (CountryName, Region, CurrencyCode) VALUES
('United States', 'North America', 'USD'),
('Canada', 'North America', 'CAD'),
('United Kingdom', 'Europe', 'GBP'),
('Germany', 'Europe', 'EUR'),
('France', 'Europe', 'EUR'),
('India', 'Asia', 'INR'),
('Australia', 'Oceania', 'AUD'),
('Japan', 'Asia', 'JPY');

-- ---- Categories (10 rows, self-referencing hierarchy) ----
INSERT INTO Categories (CategoryName, ParentCategoryID) VALUES
('Electronics', NULL),
('Clothing', NULL),
('Home & Kitchen', NULL),
('Sports & Outdoors', NULL),
('Mobile Phones', 1),
('Laptops', 1),
('Men''s Wear', 2),
('Women''s Wear', 2),
('Furniture', 3),
('Cookware', 3);

-- ---- Suppliers (24 rows) ----
INSERT INTO Suppliers (SupplierName, CountryID) VALUES
('Global Electronics Ltd', 1),
('TechSource Inc', 1),
('Northern Gadgets Co', 2),
('Maple Supply Chain', 2),
('British Goods Trading', 3),
('London Textiles Ltd', 3),
('Deutsche Warenhandel', 4),
('Berlin Tech Distributors', 4),
('Paris Fashion Supply', 5),
('French Home Essentials', 5),
('Mumbai Manufacturing Co', 6),
('Delhi Textile Mills', 6),
('Bangalore Electronics', 6),
('Sydney Sports Supply', 7),
('Melbourne Home Goods', 7),
('Tokyo Precision Parts', 8),
('Osaka Consumer Goods', 8),
('Atlantic Import Export', 1),
('Pacific Trade Partners', 2),
('Continental Suppliers UK', 3),
('EuroGoods GmbH', 4),
('Alpine Distribution', 5),
('SubContinent Traders', 6),
('Southern Cross Wholesale', 7);

-- ---- Stores (16 rows) ----
INSERT INTO Stores (StoreName, CountryID, City, OpenDate) VALUES
('NYC Flagship Store', 1, 'New York', '2015-03-10'),
('LA Downtown Store', 1, 'Los Angeles', '2016-07-22'),
('Chicago Central Store', 1, 'Chicago', '2018-01-15'),
('Toronto Main Store', 2, 'Toronto', '2016-05-01'),
('Vancouver Store', 2, 'Vancouver', '2019-09-12'),
('London Oxford Street', 3, 'London', '2014-11-03'),
('Manchester Store', 3, 'Manchester', '2017-02-20'),
('Berlin City Store', 4, 'Berlin', '2015-08-18'),
('Munich Store', 4, 'Munich', '2019-04-05'),
('Paris Champs Store', 5, 'Paris', '2016-10-30'),
('Lyon Store', 5, 'Lyon', '2020-01-14'),
('Mumbai Central Store', 6, 'Mumbai', '2017-06-25'),
('Delhi Flagship Store', 6, 'Delhi', '2018-03-08'),
('Sydney Harbor Store', 7, 'Sydney', '2016-12-01'),
('Melbourne Store', 7, 'Melbourne', '2019-07-19'),
('Tokyo Shibuya Store', 8, 'Tokyo', '2015-05-27');

-- ---- Employees (64 rows: 16 managers + 48 staff) ----

-- Step 1: One store manager per store (ManagerID = NULL, top of hierarchy)
INSERT INTO Employees (StoreID, FirstName, LastName, Role, HireDate, ManagerID)
SELECT StoreID,
       'Manager' + CAST(StoreID AS VARCHAR),
       'Lead',
       'Store Manager',
       DATEADD(YEAR, -3, GETDATE()),
       NULL
FROM Stores;

-- Step 2: 3 staff per store, each reporting to that store's manager
INSERT INTO Employees (StoreID, FirstName, LastName, Role, HireDate, ManagerID)
SELECT
    s.StoreID,
    'Staff' + CAST(s.StoreID AS VARCHAR) + '_' + CAST(n.n AS VARCHAR),
    'Associate',
    CASE n.n
        WHEN 1 THEN 'Sales Associate'
        WHEN 2 THEN 'Cashier'
        WHEN 3 THEN 'Stock Clerk'
    END,
    DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 1000, GETDATE()),
    e.EmployeeID
FROM Stores s
CROSS JOIN (SELECT 1 AS n UNION SELECT 2 UNION SELECT 3) n
JOIN Employees e ON e.StoreID = s.StoreID AND e.ManagerID IS NULL;

-- ---- Products (120 rows: 12 per category x 10 categories) ----
INSERT INTO Products (ProductName, CategoryID, UnitPrice, SupplierID)
SELECT
    c.CategoryName + ' Item ' + CAST(n.n AS VARCHAR),
    c.CategoryID,
    CAST(10 + (ABS(CHECKSUM(NEWID())) % 990) AS DECIMAL(10,2)) / 1.0,
    (ABS(CHECKSUM(NEWID())) % 24) + 1
FROM Categories c
CROSS JOIN (
    SELECT TOP 12 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects
) n;

-- ---- Customers (600 rows) ----
;WITH FirstNames AS (
    SELECT name FROM (VALUES
        ('James'),('Mary'),('John'),('Patricia'),('Robert'),('Jennifer'),
        ('Michael'),('Linda'),('William'),('Elizabeth'),('David'),('Barbara'),
        ('Richard'),('Susan'),('Joseph'),('Jessica'),('Thomas'),('Sarah'),
        ('Charles'),('Karen')
    ) AS t(name)
),
LastNames AS (
    SELECT name FROM (VALUES
        ('Smith'),('Johnson'),('Williams'),('Brown'),('Jones'),('Garcia'),
        ('Miller'),('Davis'),('Rodriguez'),('Martinez'),('Wilson'),('Anderson'),
        ('Taylor'),('Thomas'),('Moore'),('Jackson'),('Martin'),('Lee'),
        ('Perez'),('Thompson')
    ) AS t(name)
),
Numbered AS (
    SELECT TOP 600 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO Customers (FirstName, LastName, CountryID, JoinDate, Email)
SELECT
    fn.name,
    ln.name,
    (ABS(CHECKSUM(NEWID())) % 8) + 1,
    DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 1800, GETDATE()),
    LOWER(fn.name + '.' + ln.name + CAST(num.n AS VARCHAR) + '@email.com')
FROM Numbered num
CROSS APPLY (SELECT TOP 1 name FROM FirstNames ORDER BY NEWID()) fn
CROSS APPLY (SELECT TOP 1 name FROM LastNames ORDER BY NEWID()) ln;

-- ================================================================
-- BUG FIX: Customers - name randomization collapsed
-- ------------------------------------------------------------
-- The original INSERT used CROSS APPLY (SELECT TOP 1 name FROM
-- FirstNames ORDER BY NEWID()) to pick a random name per customer.
-- Same bug pattern as Orders/OrderDetails/Returns: SQL Server
-- evaluated this ONCE for the whole query, so every customer got
-- the SAME first name and SAME last name (only CustomerID varied).
--
-- FIX: compute random name-index picks (FirstPick, LastPick) as
-- plain integers per row inside a CTE, forcing per-row evaluation,
-- then JOIN those integers back to the name lists via ROW_NUMBER.
-- ================================================================
;WITH FirstNames AS (
    SELECT name, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM (VALUES 
        ('James'),('Mary'),('John'),('Patricia'),('Robert'),('Jennifer'),
        ('Michael'),('Linda'),('William'),('Elizabeth'),('David'),('Barbara'),
        ('Richard'),('Susan'),('Joseph'),('Jessica'),('Thomas'),('Sarah'),
        ('Charles'),('Karen')
    ) AS t(name)
),
LastNames AS (
    SELECT name, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM (VALUES 
        ('Smith'),('Johnson'),('Williams'),('Brown'),('Jones'),('Garcia'),
        ('Miller'),('Davis'),('Rodriguez'),('Martinez'),('Wilson'),('Anderson'),
        ('Taylor'),('Thomas'),('Moore'),('Jackson'),('Martin'),('Lee'),
        ('Perez'),('Thompson')
    ) AS t(name)
),
RandomAssign AS (
    SELECT 
        CustomerID,
        (ABS(CHECKSUM(NEWID())) % 20) + 1 AS FirstPick,
        (ABS(CHECKSUM(NEWID())) % 20) + 1 AS LastPick
    FROM Customers
)
UPDATE c
SET c.FirstName = fn.name,
    c.LastName = ln.name,
    c.Email = LOWER(fn.name + '.' + ln.name + CAST(c.CustomerID AS VARCHAR) + '@email.com')
FROM Customers c
JOIN RandomAssign ra ON ra.CustomerID = c.CustomerID
JOIN FirstNames fn ON fn.rn = ra.FirstPick
JOIN LastNames ln ON ln.rn = ra.LastPick;


-- ================================================================
-- Orders (~8,000 rows)
-- ------------------------------------------------------------
-- BUG FIX (see note above): an earlier version used
--   CROSS APPLY (SELECT TOP 1 StoreID FROM Stores ORDER BY NEWID())
-- for both Store and Employee selection. SQL Server folded this
-- into a SINGLE evaluated value shared by all 8,000 rows, so every
-- order ended up with the same store and same employee.
--
-- FIX: compute a random StoreID as a plain integer expression
-- (ABS(CHECKSUM(NEWID())) % 16 + 1) inside a CTE, so it's forced to
-- be evaluated fresh per row. Employee selection then uses a
-- RANK-based approach: since every store has exactly 4 employees
-- (1 manager + 3 staff), we rank employees 1-4 within their store
-- and pick a random rank number (also computed per-row in the CTE),
-- avoiding ORDER BY NEWID() entirely for the employee join.
-- ================================================================
;WITH Numbered AS (
    SELECT TOP 8000 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
),
RandomPicks AS (
    SELECT
        n,
        (ABS(CHECKSUM(NEWID())) % 600) + 1 AS CustID,
        (ABS(CHECKSUM(NEWID())) % 16) + 1 AS StID,
        (ABS(CHECKSUM(NEWID())) % 4) + 1 AS EmpRank,
        DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 730, GETDATE()) AS OrdDate,
        CASE (ABS(CHECKSUM(NEWID())) % 10)
            WHEN 0 THEN 'Cancelled'
            WHEN 1 THEN 'Pending'
            ELSE 'Completed'
        END AS OrdStatus
    FROM Numbered
),
EmpRanked AS (
    SELECT EmployeeID, StoreID,
           ROW_NUMBER() OVER (PARTITION BY StoreID ORDER BY EmployeeID) AS rn
    FROM Employees
)
INSERT INTO Orders (CustomerID, StoreID, EmployeeID, OrderDate, Status)
SELECT
    rp.CustID,
    rp.StID,
    er.EmployeeID,
    rp.OrdDate,
    rp.OrdStatus
FROM RandomPicks rp
JOIN EmpRanked er ON er.StoreID = rp.StID AND er.rn = rp.EmpRank;

-- ================================================================
-- OrderDetails (~20,000 rows: 1-4 line items per order)
-- ------------------------------------------------------------
-- BUG FIX: an earlier version used
--   CROSS APPLY (SELECT TOP (random_expr) ... ORDER BY NEWID())
-- directly, where random_expr was computed inline. SQL Server
-- evaluated the TOP expression ONCE for the whole query, so every
-- order got exactly 1 line item instead of a varying 1-4.
--
-- FIX: split into two CROSS APPLY steps - first compute ItemCount
-- as its own value per row, THEN use that already-materialized
-- value inside the TOP() clause of the next CROSS APPLY. This
-- forces per-row evaluation.
-- ================================================================
INSERT INTO OrderDetails (OrderID, ProductID, Quantity, UnitPriceAtSale, Discount)
SELECT
    o.OrderID,
    p.ProductID,
    (ABS(CHECKSUM(NEWID())) % 5) + 1,
    p.UnitPrice,
    CASE (ABS(CHECKSUM(NEWID())) % 10)
        WHEN 0 THEN 5.00
        WHEN 1 THEN 10.00
        ELSE 0.00
    END
FROM Orders o
CROSS APPLY (SELECT (ABS(CHECKSUM(NEWID())) % 4) + 1 AS ItemCount) x
CROSS APPLY (
    SELECT TOP (x.ItemCount) ProductID, UnitPrice
    FROM Products
    ORDER BY NEWID()
) p;

-- ================================================================
-- Payments (one per order, amount = actual order total)
-- ================================================================
INSERT INTO Payments (OrderID, PaymentMethod, Amount, PaymentDate)
SELECT
    o.OrderID,
    CASE (ABS(CHECKSUM(NEWID())) % 4)
        WHEN 0 THEN 'Credit Card'
        WHEN 1 THEN 'Debit Card'
        WHEN 2 THEN 'PayPal'
        ELSE 'Cash'
    END,
    od.OrderTotal,
    o.OrderDate
FROM Orders o
CROSS APPLY (
    SELECT SUM(Quantity * UnitPriceAtSale * (1 - Discount/100.0)) AS OrderTotal
    FROM OrderDetails
    WHERE OrderID = o.OrderID
) od
WHERE od.OrderTotal IS NOT NULL;

-- ================================================================
-- Inventory (Products x Stores combinations, ~1,920 rows)
-- No randomization bug here - CROSS JOIN naturally produces one
-- row per combination, and each row's random values are correctly
-- evaluated independently since there's no TOP/WHERE filter relying
-- on a shared random expression.
-- ================================================================
INSERT INTO Inventory (ProductID, StoreID, QuantityOnHand, LastRestockDate)
SELECT
    p.ProductID,
    s.StoreID,
    (ABS(CHECKSUM(NEWID())) % 500) + 10,
    DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 90, GETDATE())
FROM Products p
CROSS JOIN Stores s;

-- ================================================================
-- Returns (~7% of OrderDetails, ~1,300-1,450 rows)
-- ------------------------------------------------------------
-- BUG FIX: an earlier version filtered directly with
--   WHERE ABS(CHECKSUM(NEWID())) % 100 < 7
-- in the main WHERE clause. SQL Server evaluated this ONCE for the
-- whole query (same folding issue as above), so the filter matched
-- either ~0% or ~100% of rows instead of a genuine 7% sample.
--
-- FIX: compute the random value in its own CROSS APPLY step first
-- (forces per-row evaluation), THEN filter on that materialized
-- value in the WHERE clause.
-- ================================================================
INSERT INTO Returns (OrderDetailID, ReturnDate, Reason, RefundAmount)
SELECT
    od.OrderDetailID,
    DATEADD(DAY, (ABS(CHECKSUM(NEWID())) % 14) + 1, o.OrderDate),
    CASE (ABS(CHECKSUM(NEWID())) % 5)
        WHEN 0 THEN 'Defective product'
        WHEN 1 THEN 'Wrong item shipped'
        WHEN 2 THEN 'No longer needed'
        WHEN 3 THEN 'Better price found elsewhere'
        ELSE 'Changed mind'
    END,
    od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)
FROM OrderDetails od
JOIN Orders o ON o.OrderID = od.OrderID
CROSS APPLY (SELECT ABS(CHECKSUM(NEWID())) % 100 AS RandVal) r
WHERE r.RandVal < 7;
GO

-- ================================================================
-- SECTION 3: VERIFICATION QUERIES
-- ================================================================

-- Row counts across all tables
SELECT 'Countries' AS TableName, COUNT(*) AS Cnt FROM Countries
UNION ALL SELECT 'Categories', COUNT(*) FROM Categories
UNION ALL SELECT 'Suppliers', COUNT(*) FROM Suppliers
UNION ALL SELECT 'Stores', COUNT(*) FROM Stores
UNION ALL SELECT 'Employees', COUNT(*) FROM Employees
UNION ALL SELECT 'Products', COUNT(*) FROM Products
UNION ALL SELECT 'Customers', COUNT(*) FROM Customers
UNION ALL SELECT 'Orders', COUNT(*) FROM Orders
UNION ALL SELECT 'OrderDetails', COUNT(*) FROM OrderDetails
UNION ALL SELECT 'Payments', COUNT(*) FROM Payments
UNION ALL SELECT 'Inventory', COUNT(*) FROM Inventory
UNION ALL SELECT 'Returns', COUNT(*) FROM Returns;

-- Diversity check: confirms no hidden randomization collapse bugs
SELECT
    (SELECT COUNT(DISTINCT StoreID) FROM Orders) AS DistinctStoresInOrders,
    (SELECT COUNT(DISTINCT EmployeeID) FROM Orders) AS DistinctEmployeesInOrders,
    (SELECT COUNT(DISTINCT CustomerID) FROM Orders) AS DistinctCustomersInOrders,
    (SELECT COUNT(DISTINCT ProductID) FROM OrderDetails) AS DistinctProductsInOrderDetails,
    (SELECT COUNT(DISTINCT StoreID) FROM Inventory) AS DistinctStoresInInventory,
    (SELECT COUNT(DISTINCT ProductID) FROM Inventory) AS DistinctProductsInInventory;

-- ================================================================
-- Expected final results (as verified today):
-- Countries: 8 | Categories: 10 | Suppliers: 24 | Stores: 16
-- Employees: 64 | Products: 120 | Customers: 600
-- Orders: ~7,992 | OrderDetails: ~19,967 | Payments: ~7,992
-- Inventory: 1,920 | Returns: ~1,359
-- ================================================================


BACKUP DATABASE RetailMultinationalDB 
TO DISK = 'C:\SQLBackups\RetailMultinationalDB.bak';


BACKUP DATABASE RetailMultinationalDB 
TO DISK = 'C:\SQLBackups\RetailMultinationalDB.bak';


-- ----------------------------------------------------------------
-- Add orphan customers (no orders) - for demo purposes on Query 5
-- ----------------------------------------------------------------
USE RetailMultinationalDB;

;WITH FirstNames AS (
    SELECT name, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM (VALUES 
        ('Nathan'),('Olivia'),('Ethan'),('Grace'),('Lucas'),('Chloe'),
        ('Mason'),('Sophie'),('Aiden'),('Ella'),('Logan'),('Amelia'),
        ('Caleb'),('Hannah'),('Owen')
    ) AS t(name)
),
LastNames AS (
    SELECT name, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS rn
    FROM (VALUES 
        ('Baker'),('Carter'),('Turner'),('Phillips'),('Campbell'),('Parker'),
        ('Evans'),('Edwards'),('Collins'),('Stewart'),('Sanchez'),('Morris'),
        ('Rogers'),('Reed'),('Cook')
    ) AS t(name)
),
Numbered AS (
    SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15)) AS t(x)
)
INSERT INTO Customers (FirstName, LastName, CountryID, JoinDate, Email)
SELECT 
    fn.name,
    ln.name,
    (ABS(CHECKSUM(NEWID())) % 8) + 1,
    DATEADD(DAY, -ABS(CHECKSUM(NEWID())) % 180, GETDATE()),
    LOWER(fn.name + '.' + ln.name + CAST(600 + num.n AS VARCHAR) + '@email.com')
FROM Numbered num
JOIN FirstNames fn ON fn.rn = num.n
JOIN LastNames ln ON ln.rn = num.n;

BACKUP DATABASE RetailMultinationalDB 
TO DISK = 'C:\SQLBackups\RetailMultinationalDB.bak';
