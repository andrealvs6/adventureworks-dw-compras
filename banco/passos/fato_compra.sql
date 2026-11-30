CREATE TEMP TABLE pedido_mudou ON COMMIT DROP AS
SELECT h.purchaseorderid FROM ods.pedido_cabecalho h, controle.janela() j
WHERE h._capturado_em > j.corte_inicio AND h._capturado_em <= j.corte_fim
UNION
SELECT i.purchaseorderid FROM ods.pedido_item i, controle.janela() j
WHERE i._capturado_em > j.corte_inicio AND i._capturado_em <= j.corte_fim;

DELETE FROM dw.fato_compra f
USING pedido_mudou m
WHERE f.pedido_id = m.purchaseorderid
  AND NOT EXISTS (SELECT 1 FROM ods.pedido_item i
                  JOIN ods.pedido_cabecalho h ON h.purchaseorderid = i.purchaseorderid AND NOT h._excluido
                  WHERE i.purchaseorderid = f.pedido_id AND i.purchaseorderdetailid = f.linha_id
                    AND NOT i._excluido);

CREATE TEMP TABLE item_calculado ON COMMIT DROP AS
WITH base AS (
    SELECT h.*, i.purchaseorderdetailid, i.duedate, i.orderqty, i.productid, i.unitprice,
           i.receivedqty, i.rejectedqty,
           i.orderqty * i.unitprice AS valor,
           sum(i.orderqty * i.unitprice) OVER (PARTITION BY h.purchaseorderid) AS valor_pedido,
           count(*) OVER (PARTITION BY h.purchaseorderid) AS itens,
           row_number() OVER (PARTITION BY h.purchaseorderid ORDER BY i.purchaseorderdetailid DESC) = 1 AS ultimo
    FROM pedido_mudou m
    JOIN ods.pedido_cabecalho h ON h.purchaseorderid = m.purchaseorderid AND NOT h._excluido
    JOIN ods.pedido_item i      ON i.purchaseorderid = h.purchaseorderid AND NOT i._excluido
), parcial AS (
    SELECT *,
           round(COALESCE(freight, 0) * CASE WHEN valor_pedido > 0 THEN valor / valor_pedido ELSE 1.0 / itens END, 4) AS frete_bruto,
           round(COALESCE(taxamt, 0)  * CASE WHEN valor_pedido > 0 THEN valor / valor_pedido ELSE 1.0 / itens END, 4) AS imposto_bruto
    FROM base
)
SELECT *,

       CASE WHEN ultimo THEN COALESCE(freight, 0) - (sum(frete_bruto) OVER w - frete_bruto) ELSE frete_bruto END AS frete,
       CASE WHEN ultimo THEN COALESCE(taxamt, 0) - (sum(imposto_bruto) OVER w - imposto_bruto) ELSE imposto_bruto END AS imposto
FROM parcial
WINDOW w AS (PARTITION BY purchaseorderid);

CREATE TEMP TABLE versao_pedido ON COMMIT DROP AS
SELECT DISTINCT ON (f.pedido_id) f.pedido_id, f.fornecedor_sk, d.fornecedor_id
FROM dw.fato_compra f
JOIN pedido_mudou m ON m.purchaseorderid = f.pedido_id
JOIN dw.dim_fornecedor d ON d.fornecedor_sk = f.fornecedor_sk
ORDER BY f.pedido_id, f.linha_id;

WITH gravados AS (
    INSERT INTO dw.fato_compra AS f
        (pedido_id, linha_id, revisao_pedido, produto_sk, fornecedor_sk, funcionario_sk,
         transportadora_sk, situacao_sk, data_pedido_sk, data_envio_sk, data_prevista_sk,
         qtd_pedida, qtd_recebida, qtd_rejeitada, preco_unitario, custo_padrao_na_compra,
         frete_rateado, imposto_rateado, dias_ate_envio, lote_id)
    SELECT c.purchaseorderid, c.purchaseorderdetailid, COALESCE(c.revisionnumber, 0),
           COALESCE(pr.produto_sk, -1),
           COALESCE(CASE WHEN v.fornecedor_id = c.vendorid THEN v.fornecedor_sk END, fo.fornecedor_sk, -1),
           COALESCE(fu.funcionario_sk, -1), COALESCE(t.transportadora_sk, -1),
           COALESCE(si.situacao_sk, -1),
           to_char(c.orderdate, 'YYYYMMDD')::int, to_char(c.shipdate, 'YYYYMMDD')::int,
           to_char(c.duedate, 'YYYYMMDD')::int,
           c.orderqty, COALESCE(c.receivedqty, 0), COALESCE(c.rejectedqty, 0), c.unitprice,

           CASE WHEN atual.produto_sk = COALESCE(pr.produto_sk, -1) THEN atual.custo_padrao_na_compra
                ELSE pr.custo_padrao END,
           c.frete, c.imposto, c.shipdate::date - c.orderdate::date, j.lote_id
    FROM item_calculado c
    CROSS JOIN controle.janela() j
    LEFT JOIN versao_pedido v           ON v.pedido_id = c.purchaseorderid
    LEFT JOIN dw.dim_fornecedor fo      ON fo.fornecedor_id = c.vendorid AND fo.versao_atual
    LEFT JOIN dw.dim_produto pr         ON pr.produto_id = c.productid
    LEFT JOIN dw.dim_funcionario fu     ON fu.funcionario_id = c.employeeid
    LEFT JOIN dw.dim_transportadora t   ON t.transportadora_id = c.shipmethodid
    LEFT JOIN dw.dim_situacao si        ON si.situacao_sk = c.status AND si.situacao_sk > 0
    LEFT JOIN dw.fato_compra atual      ON atual.pedido_id = c.purchaseorderid
                                       AND atual.linha_id = c.purchaseorderdetailid
    ON CONFLICT (pedido_id, linha_id) DO UPDATE
        SET revisao_pedido = EXCLUDED.revisao_pedido, produto_sk = EXCLUDED.produto_sk,
            fornecedor_sk = EXCLUDED.fornecedor_sk, funcionario_sk = EXCLUDED.funcionario_sk,
            transportadora_sk = EXCLUDED.transportadora_sk, situacao_sk = EXCLUDED.situacao_sk,
            data_pedido_sk = EXCLUDED.data_pedido_sk, data_envio_sk = EXCLUDED.data_envio_sk,
            data_prevista_sk = EXCLUDED.data_prevista_sk, qtd_pedida = EXCLUDED.qtd_pedida,
            qtd_recebida = EXCLUDED.qtd_recebida, qtd_rejeitada = EXCLUDED.qtd_rejeitada,
            preco_unitario = EXCLUDED.preco_unitario,
            custo_padrao_na_compra = EXCLUDED.custo_padrao_na_compra,
            frete_rateado = EXCLUDED.frete_rateado, imposto_rateado = EXCLUDED.imposto_rateado,
            dias_ate_envio = EXCLUDED.dias_ate_envio, lote_id = EXCLUDED.lote_id, atualizado_em = now()
        WHERE (f.revisao_pedido, f.produto_sk, f.fornecedor_sk, f.funcionario_sk, f.transportadora_sk,
               f.situacao_sk, f.data_pedido_sk, f.data_envio_sk, f.data_prevista_sk, f.qtd_pedida,
               f.qtd_recebida, f.qtd_rejeitada, f.preco_unitario, f.custo_padrao_na_compra,
               f.frete_rateado, f.imposto_rateado)
              IS DISTINCT FROM
              (EXCLUDED.revisao_pedido, EXCLUDED.produto_sk, EXCLUDED.fornecedor_sk,
               EXCLUDED.funcionario_sk, EXCLUDED.transportadora_sk, EXCLUDED.situacao_sk,
               EXCLUDED.data_pedido_sk, EXCLUDED.data_envio_sk, EXCLUDED.data_prevista_sk,
               EXCLUDED.qtd_pedida, EXCLUDED.qtd_recebida, EXCLUDED.qtd_rejeitada,
               EXCLUDED.preco_unitario, EXCLUDED.custo_padrao_na_compra, EXCLUDED.frete_rateado,
               EXCLUDED.imposto_rateado)
    RETURNING 1
)
SELECT count(*)::int AS linhas FROM gravados;
