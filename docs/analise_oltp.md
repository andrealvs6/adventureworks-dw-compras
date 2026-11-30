# Análise do modelo OLTP (AdventureWorks — Compras)

O AdventureWorks é o banco transacional de exemplo da Microsoft para uma fabricante fictícia
de bicicletas. Ele tem cerca de 70 tabelas, organizadas em cinco schemas: *Person*,
*HumanResources*, *Production*, *Purchasing* e *Sales*. Este projeto analisa o processo de
**compras**: a empresa emite pedidos de compra para fornecedores, que enviam os produtos; no
recebimento, uma parte das unidades pode ser rejeitada na inspeção.

## Tabelas usadas

```mermaid
erDiagram
    Vendor            ||--o{ PurchaseOrderHeader : VendorID
    Employee          ||--o{ PurchaseOrderHeader : EmployeeID
    ShipMethod        ||--o{ PurchaseOrderHeader : ShipMethodID
    PurchaseOrderHeader ||--|{ PurchaseOrderDetail : PurchaseOrderID
    Product           ||--o{ PurchaseOrderDetail : ProductID
    ProductSubcategory |o--o{ Product : ProductSubcategoryID
    ProductCategory   ||--o{ ProductSubcategory : ProductCategoryID
    Person            ||--|| Employee : BusinessEntityID
```

| Tabela | Papel no processo | Colunas aproveitadas |
|---|---|---|
| Purchasing.PurchaseOrderHeader | Cabeçalho do pedido de compra | situação, datas do pedido e do envio, fornecedor, comprador, método de envio, subtotal, frete, imposto |
| Purchasing.PurchaseOrderDetail | Itens do pedido | produto, data prevista, quantidade pedida/recebida/rejeitada, preço unitário |
| Purchasing.Vendor | Fornecedores | nome, conta, classificação de crédito, preferencial, ativo |
| Purchasing.ShipMethod | Métodos de envio (transportadoras) | nome, taxa base, taxa por libra |
| Production.Product / ProductSubcategory / ProductCategory | Produto e hierarquia | código, nome, cor, fabricado ou comprado, custo padrão, preço de lista, subcategoria e categoria |
| HumanResources.Employee + Person.Person | Comprador que emitiu o pedido | cargo, admissão, situação e nome |

Todas as tabelas têm a coluna **ModifiedDate**, usada como marca d'água da captura incremental.
O cabeçalho e o item são ligados pelo par `(PurchaseOrderID, PurchaseOrderDetailID)`, e o
`SubTotal` do cabeçalho é mantido por trigger a partir dos itens.

## Perfil dos dados

Os números abaixo foram medidos com os dados oficiais de instalação do AdventureWorks
(scripts CSV da Microsoft). Para conferir no seu banco restaurado, rode `banco/perfil_origem.sql`
no SQL Server. O **período** pode variar conforme a versão do backup.

| Item | Valor |
|---|---|
| Pedidos de compra | 4.012 (abr/2022 a set/2025) |
| Itens de pedido | 8.845 (média de 2,2 itens por pedido) |
| Situação dos pedidos | 3.689 concluídos (92%), 225 pendentes, 86 rejeitados, 12 aprovados |
| Fornecedores | 104 cadastrados, 86 com pedido; 93 preferenciais, 4 inativos |
| Classificação de crédito | 84 fornecedores na faixa 1 (Superior); 20 nas faixas 2 a 5 |
| Compradores | 12 funcionários (9 *Buyer*, 2 *Purchasing Assistant*, 1 *Purchasing Manager*) |
| Produtos | 265 comprados, de 504 cadastrados; 182 dos comprados não têm subcategoria (componentes e matéria-prima) |
| Métodos de envio | 5 |
| Prazo de envio | 9 a 25 dias (média de 9,0); nenhum pedido sem data de envio |
| Recebimento | 2.348.637 unidades pedidas, 2.327.299 recebidas, 72.700 rejeitadas (563 itens com rejeição) |
| Frete e imposto | 2,48% e 8,00% do valor da mercadoria |
| SubTotal × soma dos itens | Confere em todos os pedidos |

## Observações que influenciaram o modelo

1. **Frete e imposto só existem no cabeçalho.** Como o grão da fato é o item, esses valores
   são rateados pelo valor de cada item. O último item do pedido recebe a sobra do
   arredondamento, e a regra Q04 confere que a soma fecha exatamente com a origem.
2. **Situação do pedido muda ao longo do tempo** (pendente → aprovado → concluído). A fato é
   atualizada a cada mudança, e os indicadores de gasto consideram só compras efetivas
   (aprovadas ou concluídas).
3. **Classificação de crédito e status de preferencial podem mudar.** Por isso o fornecedor
   foi modelado como SCD tipo 2.
4. **Muitos produtos comprados não têm subcategoria.** A dimensão de produto usa
   "Sem categoria"/"Sem subcategoria" em vez de deixar o campo nulo.
5. **Anomalia na origem:** 7 itens, de 2 pedidos (4003 e 4006), têm data prevista anterior à
   data do pedido. O dado é mantido como veio da origem e sinalizado pela regra de alerta Q08.
6. **Person.Person tem cerca de 20 mil pessoas,** a maioria clientes. A captura filtra só as
   que são funcionários.
