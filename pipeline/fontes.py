from dataclasses import dataclass

COLUNA_MARCA = "ModifiedDate"


@dataclass(frozen=True)
class Fonte:
    nome: str
    tabela: str
    chave: tuple[str, ...]
    colunas: tuple[str, ...]
    filtro: str = ""

    @property
    def colunas_origem(self) -> tuple[str, ...]:
        return (*self.colunas, COLUNA_MARCA)

    @property
    def colunas_ods(self) -> tuple[str, ...]:
        return tuple(c.lower() for c in self.colunas_origem)

    @property
    def chave_ods(self) -> tuple[str, ...]:
        return tuple(c.lower() for c in self.chave)


FONTES = (
    Fonte("pedido_cabecalho", "Purchasing.PurchaseOrderHeader", ("PurchaseOrderID",),
          ("PurchaseOrderID", "RevisionNumber", "Status", "EmployeeID", "VendorID", "ShipMethodID",
           "OrderDate", "ShipDate", "SubTotal", "TaxAmt", "Freight")),
    Fonte("pedido_item", "Purchasing.PurchaseOrderDetail", ("PurchaseOrderID", "PurchaseOrderDetailID"),
          ("PurchaseOrderID", "PurchaseOrderDetailID", "DueDate", "OrderQty", "ProductID", "UnitPrice",
           "ReceivedQty", "RejectedQty")),
    Fonte("fornecedor", "Purchasing.Vendor", ("BusinessEntityID",),
          ("BusinessEntityID", "AccountNumber", "Name", "CreditRating", "PreferredVendorStatus",
           "ActiveFlag")),
    Fonte("transportadora", "Purchasing.ShipMethod", ("ShipMethodID",),
          ("ShipMethodID", "Name", "ShipBase", "ShipRate")),
    Fonte("produto", "Production.Product", ("ProductID",),
          ("ProductID", "Name", "ProductNumber", "MakeFlag", "FinishedGoodsFlag", "Color",
           "StandardCost", "ListPrice", "ProductSubcategoryID", "SellStartDate", "SellEndDate")),
    Fonte("subcategoria", "Production.ProductSubcategory", ("ProductSubcategoryID",),
          ("ProductSubcategoryID", "ProductCategoryID", "Name")),
    Fonte("categoria", "Production.ProductCategory", ("ProductCategoryID",),
          ("ProductCategoryID", "Name")),
    Fonte("funcionario", "HumanResources.Employee", ("BusinessEntityID",),
          ("BusinessEntityID", "JobTitle", "HireDate", "CurrentFlag")),
    Fonte("pessoa", "Person.Person", ("BusinessEntityID",),
          ("BusinessEntityID", "FirstName", "MiddleName", "LastName"),
          filtro="BusinessEntityID IN (SELECT BusinessEntityID FROM HumanResources.Employee)"),
)

POR_NOME = {f.nome: f for f in FONTES}
