-- ================================================================
-- STORED PROCEDURES, TRIGGERS, AND FUNCTIONS
-- ================================================================

USE RetailMultinationalDB;
GO

-- ----------------------------------------------------------------
-- Procedure 1: sp_GetCustomerOrderHistory
-- Demonstrates: Input parameter, simple SELECT wrapped in a 
--               reusable stored procedure
-- ----------------------------------------------------------------
CREATE PROCEDURE sp_GetCustomerOrderHistory
    @CustomerID INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT 
        o.OrderID,
        o.OrderDate,
        o.Status,
        s.StoreName,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS OrderTotal
    FROM Orders o
    JOIN Stores s ON s.StoreID = o.StoreID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    WHERE o.CustomerID = @CustomerID
    GROUP BY o.OrderID, o.OrderDate, o.Status, s.StoreName
    ORDER BY o.OrderDate DESC;
END;
GO

EXEC sp_GetCustomerOrderHistory @CustomerID = 1;


-- ----------------------------------------------------------------
-- Procedure 2: sp_ProcessReturn
-- Demonstrates: Multiple input parameters, business logic 
--               validation, INSERT inside a procedure, 
--               error handling with RAISERROR
-- ----------------------------------------------------------------
CREATE PROCEDURE sp_ProcessReturn
    @OrderDetailID INT,
    @Reason VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;

    -- Validate that the OrderDetailID actually exists
    IF NOT EXISTS (SELECT 1 FROM OrderDetails WHERE OrderDetailID = @OrderDetailID)
    BEGIN
        RAISERROR('OrderDetailID %d does not exist.', 16, 1, @OrderDetailID);
        RETURN;
    END

    -- Validate that this line item hasn't already been returned
    IF EXISTS (SELECT 1 FROM Returns WHERE OrderDetailID = @OrderDetailID)
    BEGIN
        RAISERROR('OrderDetailID %d has already been returned.', 16, 1, @OrderDetailID);
        RETURN;
    END

    -- Calculate refund amount based on the original sale price and discount
    DECLARE @RefundAmount DECIMAL(10,2);
    SELECT @RefundAmount = Quantity * UnitPriceAtSale * (1 - Discount/100.0)
    FROM OrderDetails
    WHERE OrderDetailID = @OrderDetailID;

    INSERT INTO Returns (OrderDetailID, ReturnDate, Reason, RefundAmount)
    VALUES (@OrderDetailID, GETDATE(), @Reason, @RefundAmount);

    SELECT 'Return processed successfully' AS Result, @RefundAmount AS RefundAmount;
END;
GO


EXEC sp_ProcessReturn @OrderDetailID = 5, @Reason = 'Test return - defective item';


EXEC sp_ProcessReturn @OrderDetailID = 1, @Reason = 'Test return - defective item';


-- ----------------------------------------------------------------
-- Procedure 3: sp_MonthlySalesReport
-- Demonstrates: Optional parameters with defaults, date filtering,
--               aggregation across multiple joined tables
-- ----------------------------------------------------------------
CREATE PROCEDURE sp_MonthlySalesReport
    @Year INT = NULL,
    @Month INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- If no year/month provided, default to the current year and month
    IF @Year IS NULL SET @Year = YEAR(GETDATE());
    IF @Month IS NULL SET @Month = MONTH(GETDATE());

    SELECT 
        co.CountryName,
        s.StoreName,
        COUNT(DISTINCT o.OrderID) AS TotalOrders,
        SUM(od.Quantity) AS TotalUnitsSold,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
    FROM Orders o
    JOIN Stores s ON s.StoreID = o.StoreID
    JOIN Countries co ON co.CountryID = s.CountryID
    JOIN OrderDetails od ON od.OrderID = o.OrderID
    WHERE YEAR(o.OrderDate) = @Year
      AND MONTH(o.OrderDate) = @Month
    GROUP BY co.CountryName, s.StoreName
    ORDER BY TotalRevenue DESC;
END;
GO



EXEC sp_MonthlySalesReport @Year = 2025, @Month = 6;


EXEC sp_MonthlySalesReport;


-- ================================================================
-- STEP 8: TRIGGERS
-- ================================================================
USE RetailMultinationalDB;
GO

-- ----------------------------------------------------------------
-- Trigger 1: trg_ReduceInventoryOnOrderDetail
-- Demonstrates: AFTER INSERT trigger, using the special "inserted"
--               table to access the rows just added, updating a
--               related table automatically as a side effect
-- ----------------------------------------------------------------
CREATE TRIGGER trg_ReduceInventoryOnOrderDetail
ON OrderDetails
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    -- For each newly inserted line item, reduce the matching
    -- Inventory row's QuantityOnHand by the quantity sold.
    -- We match Inventory by ProductID and the StoreID of the
    -- order that this line item belongs to.
    UPDATE inv
    SET inv.QuantityOnHand = inv.QuantityOnHand - i.Quantity
    FROM Inventory inv
    JOIN inserted i ON i.ProductID = inv.ProductID
    JOIN Orders o ON o.OrderID = i.OrderID AND o.StoreID = inv.StoreID;
END;
GO

-- Check current inventory for Product 1, Store 1 before the test
SELECT * FROM Inventory WHERE ProductID = 1 AND StoreID = 1;

-- Insert a test order and order detail
INSERT INTO Orders (CustomerID, StoreID, EmployeeID, OrderDate, Status)
VALUES (1, 1, 1, GETDATE(), 'Completed');

DECLARE @NewOrderID INT = SCOPE_IDENTITY();

INSERT INTO OrderDetails (OrderID, ProductID, Quantity, UnitPriceAtSale, Discount)
VALUES (@NewOrderID, 1, 5, 99.99, 0);

-- Check inventory again - QuantityOnHand should be 5 less than before
SELECT * FROM Inventory WHERE ProductID = 1 AND StoreID = 1;

-- ----------------------------------------------------------------
-- Create an audit table to log order status changes
-- ----------------------------------------------------------------
CREATE TABLE OrderStatusAudit (
    AuditID INT IDENTITY(1,1) PRIMARY KEY,
    OrderID INT NOT NULL,
    OldStatus VARCHAR(30) NOT NULL,
    NewStatus VARCHAR(30) NOT NULL,
    ChangedAt DATETIME NOT NULL DEFAULT GETDATE()
);
GO

-- ----------------------------------------------------------------
-- Trigger 2: trg_AuditOrderStatusChange
-- Demonstrates: AFTER UPDATE trigger, comparing "inserted" (new
--               values) vs "deleted" (old values) to detect what
--               actually changed, conditional logic inside a trigger
-- ----------------------------------------------------------------
CREATE TRIGGER trg_AuditOrderStatusChange
ON Orders
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Only log a row if the Status column actually changed value.
    -- "inserted" holds the new row values, "deleted" holds the old
    -- ones - joining them together lets us compare before vs after.
    INSERT INTO OrderStatusAudit (OrderID, OldStatus, NewStatus, ChangedAt)
    SELECT 
        i.OrderID,
        d.Status AS OldStatus,
        i.Status AS NewStatus,
        GETDATE()
    FROM inserted i
    JOIN deleted d ON d.OrderID = i.OrderID
    WHERE i.Status <> d.Status;
END;
GO


SELECT * FROM sys.tables WHERE name = 'OrderStatusAudit';

-- Update an order's status
UPDATE Orders SET Status = 'Cancelled' WHERE OrderID = 1;

-- Check the audit log
SELECT * FROM OrderStatusAudit;

-- ================================================================
-- STEP 9: FUNCTIONS
-- ================================================================

-- ----------------------------------------------------------------
-- Function 1: fn_GetDiscountedPrice (Scalar Function)
-- Demonstrates: Scalar function - takes inputs, returns a single
--               value, reusable inline in SELECT statements
-- ----------------------------------------------------------------
CREATE FUNCTION fn_GetDiscountedPrice
(
    @UnitPrice DECIMAL(10,2),
    @DiscountPercent DECIMAL(5,2)
)
RETURNS DECIMAL(10,2)
AS
BEGIN
    RETURN @UnitPrice * (1 - @DiscountPercent / 100.0);
END;
GO


SELECT dbo.fn_GetDiscountedPrice(100.00, 10) AS DiscountedPrice;

SELECT TOP 10
    OrderDetailID,
    UnitPriceAtSale,
    Discount,
    dbo.fn_GetDiscountedPrice(UnitPriceAtSale, Discount) AS FinalPrice
FROM OrderDetails;

-- ----------------------------------------------------------------
-- Function 2: fn_TopProductsByCategory (Table-Valued Function)
-- Demonstrates: Inline table-valued function - takes parameters,
--               returns a full result set that can be queried like
--               a table (e.g., JOIN'd, filtered, reused elsewhere)
-- ----------------------------------------------------------------
CREATE FUNCTION fn_TopProductsByCategory
(
    @CategoryID INT,
    @TopN INT
)
RETURNS TABLE
AS
RETURN
(
    SELECT TOP (@TopN)
        p.ProductID,
        p.ProductName,
        SUM(od.Quantity) AS TotalUnitsSold,
        SUM(od.Quantity * od.UnitPriceAtSale * (1 - od.Discount/100.0)) AS TotalRevenue
    FROM Products p
    JOIN OrderDetails od ON od.ProductID = p.ProductID
    WHERE p.CategoryID = @CategoryID
    GROUP BY p.ProductID, p.ProductName
    ORDER BY TotalRevenue DESC
);
GO


-- Top 5 products in category 1 (Electronics)
SELECT * FROM fn_TopProductsByCategory(1, 5);
