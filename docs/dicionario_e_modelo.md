# Modelo dimensional e dicionário de dados

## Modelo estrela

![Modelo estrela](img/modelo_estrela.png)

Fonte do diagrama: [modelo_estrela.puml](modelo_estrela.puml) (PlantUML; renderize no VS Code,
no draw.io em *Arrange > Insert > Advanced > PlantUML* ou em plantuml.com). A imagem foi gerada a
partir de [modelo_estrela.dot](modelo_estrela.dot) (Graphviz).

## Fato

### dw.fato_compra — grão: item do pedido de compra

| Coluna | Tipo | Descrição | Origem |
|---|---|---|---|
| pedido_id | integer PK | Número do pedido (dimensão degenerada) | PurchaseOrderHeader.PurchaseOrderID |
| linha_id | integer PK | Item do pedido | PurchaseOrderDetail.PurchaseOrderDetailID |
| revisao_pedido | smallint | Revisão do pedido | RevisionNumber |
| produto_sk | integer FK | Produto comprado | Detail.ProductID |
| fornecedor_sk | integer FK | Versão do fornecedor (SCD2) vigente quando o pedido entrou no DW | Header.VendorID |
| funcionario_sk | integer FK | Comprador que emitiu o pedido | Header.EmployeeID |
| transportadora_sk | integer FK | Método de envio | Header.ShipMethodID |
| situacao_sk | smallint FK | 1 pendente, 2 aprovada, 3 rejeitada, 4 concluída | Header.Status |
| data_pedido_sk | integer FK | Data do pedido (AAAAMMDD) | Header.OrderDate |
| data_envio_sk | integer FK, nulo | Data de envio pelo fornecedor | Header.ShipDate |
| data_prevista_sk | integer FK | Data prevista de entrega do item | Detail.DueDate |
| qtd_pedida | smallint | Quantidade pedida | OrderQty |
| qtd_recebida | numeric(8,2) | Quantidade recebida | ReceivedQty |
| qtd_rejeitada | numeric(8,2) | Quantidade rejeitada na inspeção | RejectedQty |
| qtd_aceita | numeric(8,2), calculada | recebida − rejeitada | — |
| preco_unitario | numeric(19,4) | Preço unitário pago | UnitPrice |
| custo_padrao_na_compra | numeric(19,4) | Custo padrão do produto na primeira carga do item (congelado) | Product.StandardCost |
| frete_rateado | numeric(19,4) | Frete do pedido × participação do item no subtotal | Header.Freight |
| imposto_rateado | numeric(19,4) | Imposto do pedido × participação do item no subtotal | Header.TaxAmt |
| valor_item | numeric(19,4), calculada | qtd_pedida × preco_unitario | — |
| custo_total_item | numeric(19,4), calculada | valor_item + frete_rateado + imposto_rateado | — |
| dias_ate_envio | integer | ShipDate − OrderDate | — |
| lote_id | integer | Último lote que gravou a linha | controle.lote |

## Dimensões

| Dimensão | Chave natural | Atributos | Tipo |
|---|---|---|---|
| dim_calendario | data | ano, semestre, trimestre, mês, nome do mês, ano_mes, dia, dia da semana (ISO), nome do dia, fim de semana | gerada (anos completos) |
| dim_fornecedor | fornecedor_id (Vendor.BusinessEntityID) | numero_conta, nome (tipo 1); classificacao_credito, faixa_credito, preferencial, cadastro_ativo (tipo 2); valido_de, valido_ate, versao_atual | SCD 2 |
| dim_funcionario | funcionario_id (Employee.BusinessEntityID) | nome completo (Person), cargo, data de admissão, em atividade | SCD 1 |
| dim_transportadora | transportadora_id (ShipMethodID) | nome, taxa base, taxa por libra | SCD 1 |
| dim_produto | produto_id (ProductID) | código, nome, cor, categoria, subcategoria, origem (fabricado/comprado), custo padrão, preço de lista | SCD 1 |
| dim_situacao | situacao_sk | descrição, efetiva (entra no gasto), encerrada | estática |

Todas as dimensões, exceto o calendário, têm o membro `-1 = Desconhecido` e a coluna
`excluido_origem`, que marca registros apagados na origem sem removê-los do DW.

## Camadas de apoio

| Schema | Tabelas | Função |
|---|---|---|
| controle | marca_dagua, captura, lote, passo | Estado da captura, janelas dos lotes e tempos de cada passo |
| ods | 9 tabelas espelho | Cópia persistente da origem com `_capturado_em` e `_excluido` |
| qualidade | regra, resultado | Regras de qualidade e resultado por lote |
| bi | i01 … i10 | Indicadores |
