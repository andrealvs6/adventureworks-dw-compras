SELECT COUNT(*) AS pedidos, MIN(OrderDate) AS primeiro, MAX(OrderDate) AS ultimo
FROM Purchasing.PurchaseOrderHeader;

SELECT COUNT(*) AS itens,
       CAST(COUNT(*) * 1.0 / (SELECT COUNT(*) FROM Purchasing.PurchaseOrderHeader) AS decimal(5,2)) AS itens_por_pedido
FROM Purchasing.PurchaseOrderDetail;

SELECT Status, COUNT(*) AS pedidos FROM Purchasing.PurchaseOrderHeader GROUP BY Status ORDER BY Status;

SELECT COUNT(*) AS fornecedores,
       SUM(CAST(PreferredVendorStatus AS int)) AS preferenciais,
       SUM(CASE WHEN ActiveFlag = 0 THEN 1 ELSE 0 END) AS inativos,
       (SELECT COUNT(DISTINCT VendorID) FROM Purchasing.PurchaseOrderHeader) AS com_compra
FROM Purchasing.Vendor;
SELECT CreditRating, COUNT(*) AS fornecedores FROM Purchasing.Vendor GROUP BY CreditRating ORDER BY 1;

SELECT e.JobTitle, COUNT(DISTINCT h.EmployeeID) AS compradores, COUNT(*) AS pedidos
FROM Purchasing.PurchaseOrderHeader h
JOIN HumanResources.Employee e ON e.BusinessEntityID = h.EmployeeID
GROUP BY e.JobTitle;

SELECT COUNT(DISTINCT d.ProductID) AS produtos_comprados,
       COUNT(DISTINCT CASE WHEN p.ProductSubcategoryID IS NULL THEN d.ProductID END) AS sem_subcategoria,
       (SELECT COUNT(*) FROM Production.Product) AS produtos_cadastrados
FROM Purchasing.PurchaseOrderDetail d
JOIN Production.Product p ON p.ProductID = d.ProductID;

SELECT MIN(DATEDIFF(day, OrderDate, ShipDate)) AS dias_min, MAX(DATEDIFF(day, OrderDate, ShipDate)) AS dias_max,
       AVG(DATEDIFF(day, OrderDate, ShipDate) * 1.0) AS dias_medio,
       SUM(CASE WHEN ShipDate IS NULL THEN 1 ELSE 0 END) AS sem_envio
FROM Purchasing.PurchaseOrderHeader;
SELECT COUNT(*) AS pedidos_subtotal_divergente
FROM Purchasing.PurchaseOrderHeader h
JOIN (SELECT PurchaseOrderID, SUM(OrderQty * UnitPrice) AS soma FROM Purchasing.PurchaseOrderDetail
      GROUP BY PurchaseOrderID) d ON d.PurchaseOrderID = h.PurchaseOrderID
WHERE ABS(h.SubTotal - d.soma) > 0.01;

SELECT SUM(OrderQty) AS pedidas, SUM(ReceivedQty) AS recebidas, SUM(RejectedQty) AS rejeitadas,
       SUM(CASE WHEN RejectedQty > 0 THEN 1 ELSE 0 END) AS itens_com_rejeicao
FROM Purchasing.PurchaseOrderDetail;

SELECT d.PurchaseOrderID, d.PurchaseOrderDetailID, h.OrderDate, d.DueDate,
       DATEDIFF(day, h.OrderDate, d.DueDate) AS dias
FROM Purchasing.PurchaseOrderDetail d
JOIN Purchasing.PurchaseOrderHeader h ON h.PurchaseOrderID = d.PurchaseOrderID
WHERE d.DueDate < h.OrderDate;

SELECT CAST(100 * SUM(Freight) / SUM(SubTotal) AS decimal(6,2)) AS frete_pct,
       CAST(100 * SUM(TaxAmt)  / SUM(SubTotal) AS decimal(6,2)) AS imposto_pct
FROM Purchasing.PurchaseOrderHeader;

SELECT OBJECT_SCHEMA_NAME(fk.parent_object_id) + '.' + OBJECT_NAME(fk.parent_object_id) AS filha,
       COL_NAME(fc.parent_object_id, fc.parent_column_id) AS coluna,
       OBJECT_SCHEMA_NAME(fk.referenced_object_id) + '.' + OBJECT_NAME(fk.referenced_object_id) AS pai
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns fc ON fc.constraint_object_id = fk.object_id
WHERE OBJECT_NAME(fk.parent_object_id) IN ('PurchaseOrderHeader', 'PurchaseOrderDetail', 'Vendor',
                                           'Product', 'ProductSubcategory', 'Employee')
ORDER BY filha, coluna;
