# Relatório do teste de carga

Este documento registra uma execução do script `scripts/teste_carga.py`, incluído como verificação complementar da Entrega 3. Os valores são observações daquela máquina e configuração; não representam uma meta de desempenho nem garantem os mesmos resultados em outros ambientes.

- Data da execução: 28/11/2026, 00:03 (horário local registrado)
- Ambiente: Windows 11, Python 3.14.0
- Parâmetros: 20 usuários, 5 ciclos por usuário, concorrência configurada em 20
- Requisições medidas: 400 em 4.39 s (91.1 req/s)
- Erros: 0

| Operação | Qtd | Média (ms) | p50 (ms) | p95 (ms) | Máx (ms) |
|---|---:|---:|---:|---:|---:|
| upload | 100 | 555.7 | 554.1 | 592.3 | 629.5 |
| listagem | 100 | 8.3 | 7.9 | 13.1 | 15.3 |
| prévia | 100 | 19.3 | 18.5 | 30.1 | 33.3 |
| download | 100 | 20.2 | 20.0 | 30.4 | 36.1 |
