CREATE SCHEMA IF NOT EXISTS qualidade;

CREATE TABLE IF NOT EXISTS qualidade.regra (
    codigo      varchar(10)  PRIMARY KEY,
    descricao   varchar(200) NOT NULL,
    severidade  varchar(10)  NOT NULL CHECK (severidade IN ('bloqueante', 'alerta')),
    consulta    text         NOT NULL,
    ativa       boolean      NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS qualidade.resultado (
    lote_id       integer     NOT NULL REFERENCES controle.lote,
    codigo        varchar(10) NOT NULL REFERENCES qualidade.regra,
    violacoes     bigint      NOT NULL,
    aprovada      boolean     NOT NULL,
    verificada_em timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (lote_id, codigo)
);

INSERT INTO qualidade.regra (codigo, descricao, severidade, consulta) VALUES
('Q01', 'Todo item ativo do ODS precisa estar na fato', 'bloqueante', $q$
    SELECT count(*) FROM ods.pedido_item i
    JOIN ods.pedido_cabecalho h ON h.purchaseorderid = i.purchaseorderid AND NOT h._excluido
    WHERE NOT i._excluido
      AND NOT EXISTS (SELECT 1 FROM dw.fato_compra f
                      WHERE f.pedido_id = i.purchaseorderid AND f.linha_id = i.purchaseorderdetailid)$q$),
('Q02', 'A fato nao pode ter itens que nao existem (ou foram excluidos) no ODS', 'bloqueante', $q$
    SELECT count(*) FROM dw.fato_compra f
    WHERE NOT EXISTS (SELECT 1 FROM ods.pedido_item i
                      WHERE i.purchaseorderid = f.pedido_id AND i.purchaseorderdetailid = f.linha_id
                        AND NOT i._excluido)$q$),
('Q03', 'Soma dos itens igual ao SubTotal do pedido na origem (tolerancia de 1 centavo)', 'bloqueante', $q$
    SELECT count(*) FROM ods.pedido_cabecalho h
    JOIN (SELECT pedido_id, sum(valor_item) AS soma FROM dw.fato_compra GROUP BY pedido_id) f
      ON f.pedido_id = h.purchaseorderid
    WHERE NOT h._excluido AND abs(h.subtotal - f.soma) > 0.01$q$),
('Q04', 'Rateio fecha exatamente: soma de frete e imposto rateados = Freight e TaxAmt do pedido', 'bloqueante', $q$
    SELECT count(*) FROM ods.pedido_cabecalho h
    JOIN (SELECT pedido_id, sum(frete_rateado) AS frete, sum(imposto_rateado) AS imposto
          FROM dw.fato_compra GROUP BY pedido_id) f ON f.pedido_id = h.purchaseorderid
    WHERE NOT h._excluido AND (f.frete, f.imposto) IS DISTINCT FROM (h.freight, h.taxamt)$q$),
('Q05', 'Envio do fornecedor nao pode ser anterior ao pedido', 'bloqueante', $q$
    SELECT count(*) FROM dw.fato_compra WHERE dias_ate_envio < 0$q$),
('Q06', 'Quantidade rejeitada nao pode passar da recebida', 'bloqueante', $q$
    SELECT count(*) FROM dw.fato_compra WHERE qtd_rejeitada > qtd_recebida$q$),
('Q07', 'SCD2: vigencias do mesmo fornecedor nao podem se sobrepor', 'bloqueante', $q$
    SELECT count(*) FROM dw.dim_fornecedor a
    JOIN dw.dim_fornecedor b ON b.fornecedor_id = a.fornecedor_id AND b.fornecedor_sk > a.fornecedor_sk
    WHERE a.fornecedor_id > 0
      AND tstzrange(a.valido_de, a.valido_ate) && tstzrange(b.valido_de, b.valido_ate)$q$),
('Q08', 'Data prevista do item anterior a data do pedido (anomalia conhecida da origem)', 'alerta', $q$
    SELECT count(*) FROM dw.fato_compra WHERE data_prevista_sk < data_pedido_sk$q$),
('Q09', 'Itens apontando para membro Desconhecido (-1) de alguma dimensao', 'alerta', $q$
    SELECT count(*) FROM dw.fato_compra
    WHERE -1 IN (produto_sk, fornecedor_sk, funcionario_sk, transportadora_sk, situacao_sk)$q$),
('Q10', 'Pedido concluido sem data de envio', 'alerta', $q$
    SELECT count(DISTINCT pedido_id) FROM dw.fato_compra WHERE situacao_sk = 4 AND data_envio_sk IS NULL$q$)
ON CONFLICT (codigo) DO UPDATE
    SET descricao = EXCLUDED.descricao, severidade = EXCLUDED.severidade, consulta = EXCLUDED.consulta;
