CREATE SCHEMA IF NOT EXISTS bi;

CREATE OR REPLACE VIEW bi.i01_gasto_anual AS
SELECT c.ano,
       sum(f.valor_item)            AS gasto_mercadoria,
       count(DISTINCT f.pedido_id)  AS pedidos,
       round(100 * (sum(f.valor_item) / lag(sum(f.valor_item)) OVER (ORDER BY c.ano) - 1), 2)
                                    AS variacao_ano_anterior_pct
FROM dw.fato_compra f
JOIN dw.dim_calendario c ON c.data_sk = f.data_pedido_sk
JOIN dw.dim_situacao s   ON s.situacao_sk = f.situacao_sk AND s.efetiva
GROUP BY c.ano;

CREATE OR REPLACE VIEW bi.i02_custo_total_aquisicao AS
SELECT sum(f.valor_item)        AS mercadoria,
       sum(f.frete_rateado)     AS frete,
       sum(f.imposto_rateado)   AS imposto,
       sum(f.custo_total_item)  AS custo_total,
       round(100 * sum(f.frete_rateado + f.imposto_rateado) / NULLIF(sum(f.valor_item), 0), 2)
                                AS acrescimo_sobre_mercadoria_pct
FROM dw.fato_compra f
JOIN dw.dim_situacao s ON s.situacao_sk = f.situacao_sk AND s.efetiva;

CREATE OR REPLACE VIEW bi.i03_ticket_pedido AS
WITH pedido AS (
    SELECT f.pedido_id, min(c.ano) AS ano, sum(f.custo_total_item) AS valor, count(*) AS itens
    FROM dw.fato_compra f
    JOIN dw.dim_calendario c ON c.data_sk = f.data_pedido_sk
    JOIN dw.dim_situacao s   ON s.situacao_sk = f.situacao_sk AND s.efetiva
    GROUP BY f.pedido_id
)
SELECT ano,
       round(avg(valor), 2)                                                  AS ticket_medio,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY valor)::numeric, 2) AS ticket_mediano,
       round(avg(itens), 2)                                                  AS itens_por_pedido
FROM pedido
GROUP BY ano;

CREATE OR REPLACE VIEW bi.i04_curva_abc_fornecedores AS
WITH gasto AS (
    SELECT d.fornecedor_id, d.nome, sum(f.valor_item) AS gasto
    FROM dw.fato_compra f
    JOIN dw.dim_fornecedor d ON d.fornecedor_sk = f.fornecedor_sk
    JOIN dw.dim_situacao s   ON s.situacao_sk = f.situacao_sk AND s.efetiva
    GROUP BY d.fornecedor_id, d.nome
), acumulado AS (
    SELECT *, 100 * sum(gasto) OVER (ORDER BY gasto DESC, fornecedor_id) / sum(gasto) OVER () AS acum_pct,
           100 * gasto / sum(gasto) OVER () AS participacao_pct
    FROM gasto
)
SELECT fornecedor_id, nome, gasto, round(participacao_pct, 2) AS participacao_pct,
       round(acum_pct, 2) AS participacao_acumulada_pct,
       CASE WHEN acum_pct - participacao_pct < 80 THEN 'A'
            WHEN acum_pct - participacao_pct < 95 THEN 'B' ELSE 'C' END AS classe
FROM acumulado;

CREATE OR REPLACE VIEW bi.i05_lead_time_transportadora AS
WITH pedido AS (
    SELECT DISTINCT f.pedido_id, f.transportadora_sk, f.dias_ate_envio
    FROM dw.fato_compra f
    JOIN dw.dim_situacao s ON s.situacao_sk = f.situacao_sk AND s.efetiva
    WHERE f.dias_ate_envio IS NOT NULL
)
SELECT t.nome AS transportadora,
       count(*)                                                     AS pedidos_enviados,
       round(avg(p.dias_ate_envio), 1)                              AS dias_medio,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY p.dias_ate_envio) AS dias_p90,
       max(p.dias_ate_envio)                                        AS dias_maximo
FROM pedido p
JOIN dw.dim_transportadora t ON t.transportadora_sk = p.transportadora_sk
GROUP BY t.nome;

CREATE OR REPLACE VIEW bi.i06_taxa_recebimento AS
SELECT c.ano,
       sum(f.qtd_pedida)   AS unidades_pedidas,
       sum(f.qtd_recebida) AS unidades_recebidas,
       round(100 * sum(f.qtd_recebida) / NULLIF(sum(f.qtd_pedida), 0), 2) AS taxa_recebimento_pct
FROM dw.fato_compra f
JOIN dw.dim_calendario c ON c.data_sk = f.data_pedido_sk
WHERE f.situacao_sk = 4
GROUP BY c.ano;

CREATE OR REPLACE VIEW bi.i07_rejeicao_por_categoria AS
SELECT pr.categoria, pr.subcategoria,
       sum(f.qtd_recebida)  AS recebidas,
       sum(f.qtd_rejeitada) AS rejeitadas,
       round(100 * sum(f.qtd_rejeitada) / NULLIF(sum(f.qtd_recebida), 0), 2) AS rejeicao_pct
FROM dw.fato_compra f
JOIN dw.dim_produto pr ON pr.produto_sk = f.produto_sk
WHERE f.situacao_sk = 4
GROUP BY pr.categoria, pr.subcategoria;

CREATE OR REPLACE VIEW bi.i08_preco_vs_custo_padrao AS
SELECT pr.categoria,
       sum(f.valor_item)                             AS valor_pago,
       sum(f.qtd_pedida * f.custo_padrao_na_compra)  AS valor_ao_custo_padrao,
       round(100 * (sum(f.valor_item) / NULLIF(sum(f.qtd_pedida * f.custo_padrao_na_compra), 0) - 1), 2)
                                                     AS diferenca_pct
FROM dw.fato_compra f
JOIN dw.dim_produto pr ON pr.produto_sk = f.produto_sk
JOIN dw.dim_situacao s ON s.situacao_sk = f.situacao_sk AND s.efetiva
WHERE f.custo_padrao_na_compra > 0
GROUP BY pr.categoria;

CREATE OR REPLACE VIEW bi.i09_gasto_mensal_media_movel AS
WITH limites AS (
    SELECT min(data_pedido_sk) AS ini, max(data_pedido_sk) AS fim FROM dw.fato_compra
), meses AS (
    SELECT DISTINCT c.ano_mes FROM dw.dim_calendario c, limites l
    WHERE c.data_sk BETWEEN l.ini AND l.fim
), gasto AS (
    SELECT c.ano_mes, sum(f.valor_item) AS gasto
    FROM dw.fato_compra f
    JOIN dw.dim_calendario c ON c.data_sk = f.data_pedido_sk
    JOIN dw.dim_situacao s   ON s.situacao_sk = f.situacao_sk AND s.efetiva
    GROUP BY c.ano_mes
)
SELECT m.ano_mes, COALESCE(g.gasto, 0) AS gasto,
       round(avg(COALESCE(g.gasto, 0)) OVER (ORDER BY m.ano_mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2)
           AS media_movel_3m
FROM meses m LEFT JOIN gasto g USING (ano_mes);

CREATE OR REPLACE VIEW bi.i10_carteira_por_situacao AS
SELECT s.descricao AS situacao,
       count(DISTINCT f.pedido_id)                                          AS pedidos,
       round(100.0 * count(DISTINCT f.pedido_id)
             / (SELECT count(DISTINCT pedido_id) FROM dw.fato_compra), 2)  AS pedidos_pct,
       sum(f.custo_total_item)                                              AS valor_total,
       round(100 * sum(f.custo_total_item) / sum(sum(f.custo_total_item)) OVER (), 2) AS valor_pct
FROM dw.fato_compra f
JOIN dw.dim_situacao s ON s.situacao_sk = f.situacao_sk
GROUP BY s.situacao_sk, s.descricao;
