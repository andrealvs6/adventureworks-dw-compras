# DW de Compras — AdventureWorks

Data Warehouse do processo de **compras** (módulo *Purchasing*) do AdventureWorks, construído em
três camadas: **ODS persistente → DW em Star Schema → indicadores**. A captura é
incremental por **marca d'água** (`ModifiedDate`) e o Apache Airflow 3 orquestra o fluxo com
**mapeamento dinâmico de tarefas**. Cada carga passa por uma **auditoria de qualidade baseada em
regras** antes de ser publicada.

```mermaid
flowchart LR
    A[(SQL Server<br/>AdventureWorks2022)] -- "captura por marca d'água<br/>9 tarefas mapeadas" --> B[(ODS<br/>espelho persistente)]
    B -- "janela do lote<br/>(_capturado_em)" --> C[(DW<br/>Star Schema)]
    C --> D{Auditoria<br/>10 regras}
    D -- aprovado --> E[Lote publicado]
    E --> F[bi.* 10 indicadores<br/>+ relatório CSV/MD]
    D -- reprovado --> G[Lote não publicado:<br/>próxima execução reprocessa]
```

## Requisitos do trabalho × onde estão

| Requisito | Entrega |
|---|---|
| Analisar o modelo OLTP | [docs/analise_oltp.md](docs/analise_oltp.md) + [banco/perfil_origem.sql](banco/perfil_origem.sql) |
| 10 indicadores | [banco/05_indicadores.sql](banco/05_indicadores.sql) (views `bi.i01` a `bi.i10`) |
| Modelo multidimensional em Star Schema | [banco/03_dw.sql](banco/03_dw.sql): `fato_compra` + 6 dimensões |
| Diagrama do modelo estrela | [docs/modelo_estrela.puml](docs/modelo_estrela.puml) (PlantUML) e [docs/img/modelo_estrela.png](docs/img/modelo_estrela.png) |
| DW no PostgreSQL | [banco/](banco/) (scripts 01 a 05 e passos de carga) |
| ETL no Apache Airflow | [orquestracao/](orquestracao/) + [pipeline/](pipeline/); prints em `docs/img/` |
| ETL incremental | Marca d'água + ODS + lotes ([docs/decisoes_de_projeto.md](docs/decisoes_de_projeto.md)) |
| Documentação técnica | Este README e a pasta [docs/](docs/) |

## Decisões principais

| Tema | Decisão | Por quê |
|---|---|---|
| Captura | Marca d'água em `ModifiedDate` + reconciliação de chaves para exclusões | Não exige alterar a origem (sem Change Tracking ou triggers) |
| Staging | **ODS persistente** (espelho da origem com `_capturado_em` e `_excluido`) | O DW pode ser reconstruído sem reler a origem; exclusões ficam rastreáveis |
| Incremento no DW | **Lotes** com janela `(corte_inicio, corte_fim]` sobre o ODS | Lote reprovado não é publicado e a janela é reprocessada inteira na próxima execução |
| Modelo | **Star Schema**: `fato_compra` no grão de item + 6 dimensões (calendário em 3 papéis) | Grão mais fino do processo; responde perguntas por produto, fornecedor, comprador e data |
| Frete e imposto | Rateados pelo valor do item, com a sobra do arredondamento no último item | A soma do rateio fecha **exatamente** com a origem (regra Q04) |
| Histórico | Fornecedor em **SCD tipo 2** (crédito, preferencial, ativo) | Compras antigas continuam ligadas à classificação vigente na época |
| Referências ausentes | Membro **Desconhecido (-1)** em cada dimensão | O fato nunca é descartado; a regra Q09 conta esses casos |
| Qualidade | Regras em tabela (`qualidade.regra`), severidade bloqueante/alerta | Nova regra = um `INSERT`, sem mexer na DAG |
| Orquestração | `capturar.expand(...)` e `montar_dimensao.expand(...)` | Uma instância por tabela/dimensão, criada a partir do catálogo |

Detalhes e justificativas: [docs/decisoes_de_projeto.md](docs/decisoes_de_projeto.md).

## Estrutura

```
banco/                      SQL do PostgreSQL (executado pela DAG de implantação)
  01_controle.sql           marcas d'água, log de captura, lotes e passos
  02_ods.sql                ODS: 9 tabelas espelho
  03_dw.sql                 estrela: 6 dimensões, fato_compra e membros Desconhecido
  04_qualidade.sql          tabela de regras + 10 regras
  05_indicadores.sql        10 views no schema bi
  passos/                   um script por passo do DW (dim_*.sql, fato_compra.sql)
  perfil_origem.sql         perfil do OLTP (rodar no SQL Server)
pipeline/                   código Python chamado pelas DAGs
  fontes.py                 catálogo das tabelas de origem
  captura.py                origem -> ODS
  camada_dw.py              lotes e execução dos passos
  qualidade.py              motor de regras
  relatorio.py              CSV + Markdown por lote
  implantacao.py            restauração do backup e conferência da origem
orquestracao/               DAGs do Airflow
  dw_compras_implantacao.py manual, uma vez
  dw_compras_incremental.py seg. a sáb., 06:40 (Brasília)
docker/  docker-compose.yml infraestrutura (SQL Server, PostgreSQL, Airflow)
scripts/                    gerar_env.py, obter_backup.py
testes/                     estrutura, DAG (Airflow real) e integração (PostgreSQL + dados reais)
docs/                       análise do OLTP, modelo estrela (PlantUML + PNG), guia, decisões e dicionário
relatorios/                 saída dos relatórios por lote (montada no container)
```

## Como executar

Resumo (passo a passo completo em [docs/GUIA_EXECUCAO.md](docs/GUIA_EXECUCAO.md)):

```bash
python scripts/gerar_env.py        # cria .env com senhas aleatórias
python scripts/obter_backup.py     # baixa o AdventureWorks2022.bak (~200 MB)
docker compose up -d --build       # Airflow em http://localhost:8090
```

No Airflow: rode **dw_compras_implantacao** uma vez e depois **dw_compras_incremental**.
O relatório de cada lote aparece em `relatorios/lote_NNNNN/`.

## Modelo estrela

![Modelo estrela](docs/img/modelo_estrela.png)

Fonte do diagrama: [docs/modelo_estrela.puml](docs/modelo_estrela.puml) (PlantUML). Análise da origem: [docs/analise_oltp.md](docs/analise_oltp.md).

## Indicadores (schema `bi`)

| View | Indicador |
|---|---|
| `i01_gasto_anual` | Gasto com mercadoria por ano e variação sobre o ano anterior |
| `i02_custo_total_aquisicao` | Mercadoria + frete + imposto e o acréscimo percentual sobre a mercadoria |
| `i03_ticket_pedido` | Ticket médio e mediano por pedido e itens por pedido, por ano |
| `i04_curva_abc_fornecedores` | Curva ABC (Pareto) do gasto por fornecedor |
| `i05_lead_time_transportadora` | Dias entre pedido e envio (média, p90, máximo) por transportadora |
| `i06_taxa_recebimento` | Unidades recebidas / pedidas nos pedidos concluídos |
| `i07_rejeicao_por_categoria` | Rejeição na inspeção de recebimento por categoria/subcategoria |
| `i08_preco_vs_custo_padrao` | Preço pago comparado ao custo padrão do produto |
| `i09_gasto_mensal_media_movel` | Gasto mensal com média móvel de 3 meses |
| `i10_carteira_por_situacao` | Pedidos e valor por situação (pendente, aprovada, rejeitada, concluída) |

## Testes

```bash
python -m pytest testes/test_estrutura.py           # sem banco e sem Airflow
python -m pytest testes/test_dag.py                 # com o Airflow 3.3 instalado
COMPRAS_PG_DSN="host=localhost port=15432 dbname=compras_teste user=dw_admin password=..." \
AW_CSV_DIR=/caminho/oltp-install-script \
python -m pytest testes/test_integracao_postgres.py # carga completa, incremental, SCD2, lote reprovado
```

## Referências

- ELMASRI, R.; NAVATHE, S. B. *Sistemas de banco de dados*. 7. ed. Pearson, 2018 (conceito de DW).
- KIMBALL, R. et al. *The Data Warehouse Lifecycle Toolkit*. 2. ed. Wiley, 2008 (Star Schema, dimensões com papéis, SCD tipo 2).
- KIMBALL, R.; CASERTA, J. *The Data Warehouse ETL Toolkit*. Wiley, 2004 (ETL incremental).
- INMON, W. H.; IMHOFF, C.; SOUSA, R. *Corporate Information Factory*. 2. ed. Wiley, 2001 (ODS).
- WANG, R. Y.; STRONG, D. M. Beyond accuracy: what data quality means to data consumers. *Journal of Management Information Systems*, v. 12, n. 4, 1996 (qualidade de dados).
- Apache Airflow 3 — Dynamic Task Mapping: https://airflow.apache.org/docs/
- Microsoft — AdventureWorks sample databases: https://github.com/microsoft/sql-server-samples
