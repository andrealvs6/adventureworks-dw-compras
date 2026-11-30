# Guia de execução

Pré-requisitos: Docker Desktop (ou Docker Engine + Compose v2), Python 3.10+ e cerca de 6 GB
livres. Todos os comandos rodam na pasta do projeto.

## 1. Credenciais e backup

```bash
python scripts/gerar_env.py       # cria .env com três senhas aleatórias
python scripts/obter_backup.py    # salva backup/AdventureWorks2022.bak
```

O `.env` guarda senhas **separadas** para o SQL Server (`SQLSERVER_SENHA`), o PostgreSQL
(`POSTGRES_SENHA`) e o login do Airflow (`AIRFLOW_USUARIO` / `AIRFLOW_SENHA`). As Connections do
Airflow (`origem_mssql` e `dw_postgres`) são montadas a partir dessas variáveis no
`docker-compose.yml`, então **não é preciso cadastrar nada na interface**.

## 2. Subir o ambiente

```bash
docker compose up -d --build
docker compose ps                 # origem e armazem devem ficar "healthy"
```

| Serviço | O que é | Acesso pelo computador |
|---|---|---|
| `origem` | SQL Server 2022 com o AdventureWorks | `localhost,14500` (usuário `sa`) |
| `armazem` | PostgreSQL 16: banco `compras` (ODS + DW) e banco `airflow` | `localhost:15432` (usuário `dw_admin`) |
| `airflow` | Airflow 3.3 (standalone, LocalExecutor) | http://localhost:8090 |

## 3. Implantação (uma vez)

No Airflow, ative e dispare **dw_compras_implantacao**:

1. `restaurar_origem` — restaura `backup/AdventureWorks2022.bak` (pula se o banco já existe);
2. `conferir_origem` — confere as 9 tabelas e colunas usadas, incluindo `ModifiedDate`;
3. `criar_estrutura` — cria os schemas `controle`, `ods`, `dw`, `qualidade` e `bi`.

A DAG pode ser repetida sem efeito colateral.

## 4. Carga

Ative **dw_compras_incremental** e dispare uma execução manual (depois ela roda sozinha de
segunda a sábado, às 06:40). Na visão **Grafo**:

- `capturar` aparece com **[9]** instâncias (uma por tabela de origem, nomeadas pela fonte);
- `montar_dimensao` aparece com **[5]** instâncias (uma por dimensão);
- `auditar_qualidade` reprova o lote se alguma regra bloqueante encontrar violação. Nesse caso
  `publicar_lote` e `gerar_relatorio` não rodam, e a próxima execução reprocessa a mesma janela.

A primeira execução é completa: não há marca d'água, então todas as tabelas são lidas inteiras.
O relatório sai em `relatorios/lote_00001/RELATORIO.md`, com um CSV por indicador.

## 5. Teste do incremental

A captura usa `ModifiedDate` como marca d'água. Por isso, **toda alteração de teste precisa
atualizar `ModifiedDate`**, como faz uma aplicação real.

```bash
docker compose exec origem bash -c '/opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -d AdventureWorks2022 -Q "
UPDATE Purchasing.Vendor SET CreditRating = 3, ModifiedDate = GETDATE() WHERE BusinessEntityID = 1492;
UPDATE Purchasing.PurchaseOrderHeader SET Freight = Freight + 10, ModifiedDate = GETDATE() WHERE PurchaseOrderID = 1;"'
```

Dispare a DAG de novo e confira:

```sql
-- só 2 linhas lidas como alteradas (fornecedor e pedido)
SELECT fonte, marca_inicial, linhas_lidas, inseridas, alteradas, excluidas
FROM controle.captura ORDER BY captura_id DESC LIMIT 9;

-- SCD2: o fornecedor 1492 passa a ter duas versões
SELECT fornecedor_sk, classificacao_credito, valido_de, valido_ate, versao_atual
FROM dw.dim_fornecedor WHERE fornecedor_id = 1492 ORDER BY fornecedor_sk;

-- linhas tocadas por passo do DW no último lote
SELECT * FROM controle.passo WHERE lote_id = (SELECT max(lote_id) FROM controle.lote);
```

`linhas_lidas` pode ser um pouco maior que o número de alterações: a captura relê 30 minutos
antes da marca d'água por segurança, e o ODS ignora o que vier igual.

## 6. Consultas úteis

```sql
SELECT * FROM controle.lote ORDER BY lote_id DESC;            -- histórico de lotes
SELECT * FROM qualidade.resultado WHERE lote_id = 1;          -- auditoria do lote
SELECT * FROM bi.i04_curva_abc_fornecedores ORDER BY gasto DESC;
```

## 7. Prints para o trabalho

1. **dw_compras_incremental → Grafo**: mostra o fluxo completo com as tarefas mapeadas
   (`capturar [9]`, `montar_dimensao [5]`). Salve como `docs/img/dag_incremental.png`.
2. Clique em `capturar` → aba **Mapped Tasks** para mostrar as 9 instâncias nomeadas pela
   tabela. Salve como `docs/img/capturas_mapeadas.png`.
3. **dw_compras_implantacao → Grafo**. Salve como `docs/img/dag_implantacao.png`.
4. Depois do teste incremental, a visão **Grade** com as duas execuções (completa e
   incremental). Salve como `docs/img/execucoes.png`.

## 8. Publicar no GitHub

```bash
git init
git add .
git commit -m "DW de Compras AdventureWorks: ODS, Star Schema e ETL incremental no Airflow"
git branch -M main
git remote add origin https://github.com/SEU_USUARIO/adventureworks-dw-compras.git
git push -u origin main
```

O `.gitignore` já deixa de fora o `.env` (senhas), o backup `.bak` e os relatórios gerados.

## 9. Recomeçar do zero

```bash
docker compose down -v            # apaga os volumes (origem, ODS/DW e metadados)
```
