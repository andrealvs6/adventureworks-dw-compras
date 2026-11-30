# Decisões de projeto

Este documento registra **o que foi escolhido, as alternativas consideradas e o custo de cada
escolha**. Ele serve de base para a seção de metodologia do artigo.

## 1. Captura por marca d'água (e não por CDC/Change Tracking)

**Como funciona.** Cada uma das 9 tabelas de origem tem uma marca d'água em
`controle.marca_dagua`: o maior `ModifiedDate` já lido. A captura lê as linhas com
`ModifiedDate >= marca − 30 min` e, em seguida, só as **chaves** da tabela. As chaves que estão
ativas no ODS e não vieram da origem são marcadas como `_excluido = true`.

**Alternativas.**
- *Change Tracking / CDC do SQL Server*: detecta exclusões nativamente, mas exige alterar o
  banco de origem (habilitar o recurso em cada tabela) e permissões de administrador.
- *Carga completa sempre*: simples, mas não atende ao requisito de ETL incremental.

**Custos assumidos.**
- A captura depende de quem altera a origem atualizar `ModifiedDate`, que é a convenção do
  AdventureWorks. Uma alteração que não toca essa coluna só é percebida na próxima carga
  completa (ver o teste no guia de execução).
- A reconciliação de chaves lê a lista completa de chaves a cada execução. Com os volumes do
  AdventureWorks (no máximo ~9 mil chaves por tabela) isso leva milissegundos.
- A margem de 30 minutos cobre transações longas na origem que gravam um `ModifiedDate`
  anterior à marca. As linhas relidas e iguais não são regravadas (`IS DISTINCT FROM`).
- Proteção: se a origem devolver **zero** chaves e o ODS tiver dados, a captura é interrompida
  em vez de excluir tudo.

## 2. ODS persistente

O ODS guarda uma cópia **atual e completa** de cada tabela de origem, com os nomes de coluna da
origem. Duas colunas técnicas controlam o incremento:

- `_capturado_em`: muda só quando a linha é inserida, alterada ou excluída;
- `_excluido`: exclusão lógica. A linha continua no ODS, para auditoria.

Com isso o DW pode ser reconstruído inteiro a partir do ODS (basta zerar os lotes), sem reler
a origem. Isso também desacopla os horários: a captura e a montagem do DW podem falhar ou ser
repetidas de forma independente.

## 3. Lotes com janela de tempo

`controle.abrir_lote()` fixa uma janela `(corte_inicio, corte_fim]`. O início é o fim do último
lote **publicado** e o fim é o instante da abertura. Cada passo do DW lê no ODS só o que mudou
nessa janela.

- Os passos são **idempotentes** (`INSERT ... ON CONFLICT ... WHERE IS DISTINCT FROM`), então
  repetir uma tarefa não duplica nem regrava linhas.
- Um lote só é publicado se a auditoria aprovar. Um lote não publicado é **descartado** na
  abertura do próximo, que recomeça do fim do último lote publicado. Nenhuma mudança se perde.

## 4. Star Schema no grão de item

O DW é uma estrela: uma tabela fato, `dw.fato_compra`, com **um registro por item de pedido de
compra**, cercada por seis dimensões. O grão de item é o mais fino do processo e permite
analisar o gasto por produto, fornecedor, comprador, transportadora, situação e data.

- **Dimensão de papéis (role-playing):** a mesma `dim_calendario` é usada três vezes, para a
  data do pedido, a de envio e a prevista do item.
- **Dimensão degenerada:** o número do pedido (`pedido_id`) fica na própria fato, sem tabela
  de dimensão.
- **Atributos do cabeçalho** (fornecedor, comprador, transportadora, situação e datas) são
  repetidos em todos os itens do pedido.
- **Frete e imposto** existem só no cabeçalho. Eles são rateados pelo valor de cada item
  (`qtd × preço / subtotal`). O último item do pedido recebe a sobra do arredondamento, então
  a soma do rateio é **igual, centavo a centavo**, ao valor da origem. A regra **Q04** verifica
  isso em todo lote.
- **Unidade de reprocessamento = pedido:** como o rateio depende de todos os itens, qualquer
  mudança no cabeçalho ou em um item recalcula todos os itens daquele pedido.
- **Medidas calculadas** (colunas geradas): `valor_item`, `custo_total_item` e `qtd_aceita`.
- **Indicadores no nível do pedido** (ticket médio, lead time, carteira por situação) agregam os
  itens por `pedido_id` antes de calcular, para não contar o mesmo pedido várias vezes.

*Alternativa considerada:* duas fatos (pedido e item) compartilhando dimensões, a chamada
constelação. Ela evita o rateio, mas foge do Star Schema pedido no trabalho e torna as
consultas mais complexas.

## 5. SCD tipo 2 no fornecedor

- **Tipo 2** (nova versão): classificação de crédito, fornecedor preferencial, cadastro ativo.
  São atributos que mudam a interpretação das compras feitas antes da mudança.
- **Tipo 1** (sobrescreve todas as versões): nome e número da conta, que são correções.
- Vigência em `valido_de` / `valido_ate` (`[de, ate)`), com `versao_atual` e índice único
  parcial (uma versão atual por fornecedor). A primeira versão vale desde `-infinity`.
- Os itens do pedido guardam a versão vigente **quando o pedido entrou no DW** e só troca de versão se mudar de
  fornecedor. O teste de integração confirma isso: um pedido antigo fica na versão antiga e um
  pedido novo usa a versão nova.
- A regra **Q07** verifica que não há vigências sobrepostas.

## 6. Membro Desconhecido

Toda dimensão tem a linha `-1 / Desconhecido`. Um item cuja referência não existe na dimensão
é gravado apontando para `-1`, em vez de ser descartado ou de criar um membro com dados
falsos. A regra de alerta **Q09** conta esses casos.

## 7. Qualidade orientada a regras

As regras ficam na tabela `qualidade.regra`. Cada uma é uma consulta que devolve o número de
violações. O motor (`pipeline/qualidade.py`) executa todas, grava o resultado por lote em
`qualidade.resultado` e reprova o lote se uma regra **bloqueante** tiver violação.

| Código | Severidade | Regra |
|---|---|---|
| Q01 | bloqueante | todo item ativo do ODS está no DW |
| Q02 | bloqueante | o DW não tem item inexistente ou excluído no ODS |
| Q03 | bloqueante | soma dos itens = SubTotal do pedido na origem |
| Q04 | bloqueante | soma do frete e do imposto rateados = Freight e TaxAmt da origem |
| Q05 | bloqueante | envio não antecede o pedido |
| Q06 | bloqueante | quantidade rejeitada ≤ recebida |
| Q07 | bloqueante | SCD2 sem sobreposição de vigência |
| Q08 | alerta | data prevista do item antes da data do pedido |
| Q09 | alerta | itens apontando para o membro Desconhecido |
| Q10 | alerta | pedido concluído sem data de envio |

A **Q08** é um alerta, e não uma regra bloqueante, porque o próprio AdventureWorks traz 7 itens
(pedidos 4003 e 4006) com data prevista anterior à data do pedido. O DW preserva o dado da
origem e a anomalia fica registrada a cada lote.

## 8. Orquestração com mapeamento dinâmico

A DAG não declara uma tarefa por tabela. `conferir_ambiente` devolve a lista de fontes do
catálogo (`pipeline/fontes.py`) e `capturar.expand(fonte=...)` cria uma instância para cada uma,
nomeada pela fonte na interface (`map_index_template`). O pool `leitura_origem` (3 vagas)
limita as leituras simultâneas no SQL Server. Incluir uma tabela nova exige só uma entrada no
catálogo e a tabela correspondente no ODS.

## 9. Limitações conhecidas

- Exclusões são detectadas pela comparação de chaves, então uma linha excluída e recriada com a
  mesma chave entre duas capturas aparece como alteração.
- O SCD2 registra a mudança no momento da captura, e não no momento exato em que ela aconteceu
  na origem (o AdventureWorks não guarda histórico).
- O ambiente Docker é de desenvolvimento: o Airflow roda em modo standalone e as senhas ficam
  no `.env`.
