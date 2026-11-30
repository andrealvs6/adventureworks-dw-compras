CREATE SCHEMA IF NOT EXISTS ods;

CREATE TABLE IF NOT EXISTS ods.pedido_cabecalho (
    purchaseorderid  integer PRIMARY KEY,
    revisionnumber   smallint,
    status           smallint,
    employeeid       integer,
    vendorid         integer,
    shipmethodid     integer,
    orderdate        timestamp,
    shipdate         timestamp,
    subtotal         numeric(19,4),
    taxamt           numeric(19,4),
    freight          numeric(19,4),
    modifieddate     timestamp NOT NULL,
    _capturado_em    timestamptz NOT NULL DEFAULT now(),
    _excluido        boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.pedido_item (
    purchaseorderid       integer NOT NULL,
    purchaseorderdetailid integer NOT NULL,
    duedate               timestamp,
    orderqty              smallint,
    productid             integer,
    unitprice             numeric(19,4),
    receivedqty           numeric(8,2),
    rejectedqty           numeric(8,2),
    modifieddate          timestamp NOT NULL,
    _capturado_em         timestamptz NOT NULL DEFAULT now(),
    _excluido             boolean     NOT NULL DEFAULT false,
    PRIMARY KEY (purchaseorderid, purchaseorderdetailid)
);

CREATE TABLE IF NOT EXISTS ods.fornecedor (
    businessentityid      integer PRIMARY KEY,
    accountnumber         varchar(15),
    name                  varchar(50),
    creditrating          smallint,
    preferredvendorstatus boolean,
    activeflag            boolean,
    modifieddate          timestamp NOT NULL,
    _capturado_em         timestamptz NOT NULL DEFAULT now(),
    _excluido             boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.transportadora (
    shipmethodid  integer PRIMARY KEY,
    name          varchar(50),
    shipbase      numeric(19,4),
    shiprate      numeric(19,4),
    modifieddate  timestamp NOT NULL,
    _capturado_em timestamptz NOT NULL DEFAULT now(),
    _excluido     boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.produto (
    productid            integer PRIMARY KEY,
    name                 varchar(50),
    productnumber        varchar(25),
    makeflag             boolean,
    finishedgoodsflag    boolean,
    color                varchar(15),
    standardcost         numeric(19,4),
    listprice            numeric(19,4),
    productsubcategoryid integer,
    sellstartdate        timestamp,
    sellenddate          timestamp,
    modifieddate         timestamp NOT NULL,
    _capturado_em        timestamptz NOT NULL DEFAULT now(),
    _excluido            boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.subcategoria (
    productsubcategoryid integer PRIMARY KEY,
    productcategoryid    integer,
    name                 varchar(50),
    modifieddate         timestamp NOT NULL,
    _capturado_em        timestamptz NOT NULL DEFAULT now(),
    _excluido            boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.categoria (
    productcategoryid integer PRIMARY KEY,
    name              varchar(50),
    modifieddate      timestamp NOT NULL,
    _capturado_em     timestamptz NOT NULL DEFAULT now(),
    _excluido         boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.funcionario (
    businessentityid integer PRIMARY KEY,
    jobtitle         varchar(50),
    hiredate         date,
    currentflag      boolean,
    modifieddate     timestamp NOT NULL,
    _capturado_em    timestamptz NOT NULL DEFAULT now(),
    _excluido        boolean     NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS ods.pessoa (
    businessentityid integer PRIMARY KEY,
    firstname        varchar(50),
    middlename       varchar(50),
    lastname         varchar(50),
    modifieddate     timestamp NOT NULL,
    _capturado_em    timestamptz NOT NULL DEFAULT now(),
    _excluido        boolean     NOT NULL DEFAULT false
);

CREATE INDEX IF NOT EXISTS ix_pedido_cabecalho_cap ON ods.pedido_cabecalho (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_pedido_item_cap      ON ods.pedido_item (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_fornecedor_cap       ON ods.fornecedor (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_transportadora_cap   ON ods.transportadora (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_produto_cap          ON ods.produto (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_subcategoria_cap     ON ods.subcategoria (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_categoria_cap        ON ods.categoria (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_funcionario_cap      ON ods.funcionario (_capturado_em);
CREATE INDEX IF NOT EXISTS ix_pessoa_cap           ON ods.pessoa (_capturado_em);
