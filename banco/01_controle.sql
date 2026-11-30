CREATE SCHEMA IF NOT EXISTS controle;

CREATE TABLE IF NOT EXISTS controle.marca_dagua (
    fonte          varchar(40) PRIMARY KEY,
    valor          timestamp   NOT NULL,
    atualizada_em  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS controle.captura (
    captura_id    bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    execucao      varchar(250) NOT NULL,
    fonte         varchar(40)  NOT NULL,
    marca_inicial timestamp,
    marca_final   timestamp,
    linhas_lidas  integer     NOT NULL,
    inseridas     integer     NOT NULL,
    alteradas     integer     NOT NULL,
    excluidas     integer     NOT NULL,
    duracao_seg   numeric(10,2) NOT NULL,
    registrada_em timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_captura_execucao ON controle.captura (execucao);

CREATE TABLE IF NOT EXISTS controle.lote (
    lote_id       integer     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    execucao      varchar(250) NOT NULL,
    corte_inicio  timestamptz NOT NULL,
    corte_fim     timestamptz NOT NULL,
    situacao      varchar(10) NOT NULL DEFAULT 'aberto'
                  CHECK (situacao IN ('aberto', 'publicado', 'descartado')),
    aberto_em     timestamptz NOT NULL DEFAULT now(),
    encerrado_em  timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_lote_um_aberto ON controle.lote ((true)) WHERE situacao = 'aberto';

CREATE TABLE IF NOT EXISTS controle.passo (
    lote_id      integer     NOT NULL REFERENCES controle.lote,
    passo        varchar(40) NOT NULL,
    linhas       integer     NOT NULL,
    duracao_seg  numeric(10,2) NOT NULL,
    executado_em timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (lote_id, passo)
);

CREATE OR REPLACE FUNCTION controle.abrir_lote(p_execucao text) RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE
    v_inicio timestamptz;
    v_id     integer;
BEGIN
    UPDATE controle.lote SET situacao = 'descartado', encerrado_em = now()
    WHERE situacao = 'aberto';

    SELECT COALESCE(max(corte_fim), '-infinity') INTO v_inicio
    FROM controle.lote WHERE situacao = 'publicado';

    INSERT INTO controle.lote (execucao, corte_inicio, corte_fim)
    VALUES (p_execucao, v_inicio, clock_timestamp())
    RETURNING lote_id INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION controle.janela()
RETURNS TABLE (lote_id integer, corte_inicio timestamptz, corte_fim timestamptz)
LANGUAGE plpgsql STABLE AS $$
BEGIN
    RETURN QUERY SELECT l.lote_id, l.corte_inicio, l.corte_fim
                 FROM controle.lote l WHERE l.situacao = 'aberto';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Nenhum lote aberto: execute controle.abrir_lote() antes dos passos do DW.';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION controle.publicar_lote(p_lote integer) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE controle.lote SET situacao = 'publicado', encerrado_em = now()
    WHERE lote_id = p_lote AND situacao = 'aberto';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lote % nao esta aberto; nada foi publicado.', p_lote;
    END IF;
END $$;
