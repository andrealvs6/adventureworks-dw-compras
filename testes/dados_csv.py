from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

from pipeline.fontes import POR_NOME

LAYOUT = {
    "pedido_cabecalho": ("PurchaseOrderHeader", "\t", "\n", (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12)),
    "pedido_item": ("PurchaseOrderDetail", "\t", "\n", (0, 1, 2, 3, 4, 5, 7, 8, 10)),
    "fornecedor": ("Vendor", "\t", "\n", (0, 1, 2, 3, 4, 5, 7)),
    "transportadora": ("ShipMethod", "\t", "\n", (0, 1, 2, 3, 5)),
    "produto": ("Product", "\t", "\n", (0, 1, 2, 3, 4, 5, 8, 9, 18, 20, 21, 24)),
    "subcategoria": ("ProductSubcategory", "\t", "\n", (0, 1, 2, 4)),
    "categoria": ("ProductCategory", "\t", "\n", (0, 1, 3)),
    "funcionario": ("Employee", "\t", "\n", (0, 5, 9, 13, 15)),
    "pessoa": ("Person", "+|", "&|\n", (0, 4, 5, 6, 12)),
}
TIPOS = {
    "int": {"PurchaseOrderID", "RevisionNumber", "Status", "EmployeeID", "VendorID", "ShipMethodID",
            "PurchaseOrderDetailID", "OrderQty", "ProductID", "BusinessEntityID", "CreditRating",
            "ProductSubcategoryID", "ProductCategoryID"},
    "dec": {"SubTotal", "TaxAmt", "Freight", "UnitPrice", "ReceivedQty", "RejectedQty", "ShipBase",
            "ShipRate", "StandardCost", "ListPrice"},
    "bool": {"PreferredVendorStatus", "ActiveFlag", "MakeFlag", "FinishedGoodsFlag", "CurrentFlag"},
    "ts": {"OrderDate", "ShipDate", "DueDate", "ModifiedDate", "SellStartDate", "SellEndDate"},
    "date": {"HireDate"},
}
FUNCIONARIOS = None


def _converter(coluna, texto):
    if texto == "":
        return None
    if coluna in TIPOS["int"]:
        return int(texto)
    if coluna in TIPOS["dec"]:
        return Decimal(texto)
    if coluna in TIPOS["bool"]:
        return texto == "1"
    if coluna in TIPOS["ts"]:
        return datetime.fromisoformat(texto[:19])
    if coluna in TIPOS["date"]:
        return date.fromisoformat(texto[:10])
    return texto


def linhas(pasta: Path, nome: str) -> list[tuple]:
    global FUNCIONARIOS
    arquivo, sep, fim, posicoes = LAYOUT[nome]
    fonte = POR_NOME[nome]
    texto = (pasta / f"{arquivo}.csv").read_text(encoding="utf-8-sig")
    saida = []
    for registro in texto.split(fim):
        if not registro.strip():
            continue
        campos = registro.rstrip("\r").split(sep)
        saida.append(tuple(_converter(c, campos[p]) for c, p in zip(fonte.colunas_origem, posicoes)))
    if nome == "pessoa":
        if FUNCIONARIOS is None:
            FUNCIONARIOS = {l[0] for l in linhas(pasta, "funcionario")}
        saida = [l for l in saida if l[0] in FUNCIONARIOS]
    return saida


def chaves(fonte_linhas: list[tuple], nome: str) -> list[tuple]:
    n = len(POR_NOME[nome].chave)
    return [l[:n] for l in fonte_linhas]
