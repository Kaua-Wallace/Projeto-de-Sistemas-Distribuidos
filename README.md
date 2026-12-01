# Galeria Colaborativa de Imagens

Projeto de Sistemas Distribuídos — **Entregas 1, 2 e 3**.
Repositório colaborativo de imagens: o usuário se cadastra, envia fotos (`multipart/form-data`), consulta a galeria (autor, data e miniatura), vê a prévia e baixa o original. O sistema mantém um histórico individual de uploads. Este README descreve a implementação atual e as instruções para reproduzi-la.

**Estado atual:** os dois microsserviços se comunicam por HTTP. O fluxo de cadastro, autenticação, upload, miniatura, listagem, prévia, download e histórico está implementado. A interface web é servida pela Galeria. Há testes automatizados, smoke test e script de carga; as instruções estão abaixo.

As entregas incrementais cobrem os itens definidos nos documentos do projeto: arquitetura, estado e contrato REST (Entrega 1); serviços funcionais, comunicação, operações, concorrência e logs (Entrega 2); interface integrada, histórico, feedback visual e persistência (Entrega 3). O roteiro de trabalho da Entrega 3 também recomenda proteções e testes complementares, descritos onde se aplicam neste README e no contrato da API.

## Tecnologia escolhida

**Python + FastAPI** (API RESTful sobre HTTP), com Pillow para gerar miniaturas e httpx para um serviço chamar o outro.

Justificativa: o FastAPI permite criar cada microsserviço em poucas linhas, em porta própria, com suporte nativo a `multipart/form-data`, validação de dados e rotas assíncronas (`async`), o que permite atender vários clientes ao mesmo tempo. Ele também gera a documentação interativa das rotas em `/docs`. É uma alternativa equivalente às tecnologias sugeridas no enunciado.

## Arquitetura

```mermaid
flowchart LR
    C[Cliente] -- "REST (JSON / multipart)" --> G["Serviço de Galeria :8001<br/>autenticação, metadados, armazenamento"]
    G -- "POST /internal/thumbnail" --> P["Serviço de Processamento :8002<br/>gera miniaturas"]
    P -- "miniatura (JPEG)" --> G
    G --- S[("storage/")]
```

| Serviço | Porta | Responsabilidade |
|---|---|---|
| Galeria (`gallery_service`) | 8001 | Cadastro/login, validação do upload, armazenamento, metadados, listagem, prévia, download e histórico |
| Processamento (`processing_service`) | 8002 | Recebe a imagem original e devolve a miniatura (lado máximo 256 px) |

**Como um chama o outro:** no upload, a Galeria valida o arquivo e envia a imagem ao Processamento (`POST /internal/thumbnail`). O Processamento devolve a miniatura em JPEG, e a Galeria grava original e miniatura em disco, registra os metadados e o histórico. Se o Processamento estiver fora do ar, o upload falha com `503`.

## Estado central (Galeria, SQLite + cache em memória)

| Estrutura | Conteúdo |
|---|---|
| `usuarios` | `username → hash da senha` (PBKDF2-SHA256 com salt aleatório) |
| `tokens` | `token → username` (sessões) |
| `imagens` | `id → {id, autor, data, nome, tipo, tamanho, caminho_original, caminho_miniatura, url_miniatura}` |
| `historico` | lista de uploads `{usuario, image_id, nome, data}` |

Tudo é gravado no SQLite (`storage/galeria.db`) a cada alteração e recarregado na inicialização; os dicionários em memória funcionam como cache. Reiniciar a Galeria **não** perde usuários, metadados nem histórico, desde que o diretório `storage/` seja mantido. Os tokens expiram em 24 h (`TOKEN_TTL_SEGUNDOS`) e a API oferece `POST /auth/logout`. O botão Sair da interface limpa a sessão do navegador, mas atualmente não chama essa rota para invalidar o token no servidor.

**Armazenamento em pastas por usuário:**
```
storage/
├── originals/<usuario>/<id>.<jpg|png|gif|webp>
└── thumbnails/<usuario>/<id>.jpg
```

## Validações implementadas

| Regra | Resposta |
|---|---|
| Rotas de imagens e histórico exigem token válido (`Authorization: Bearer <token>`) | 401 |
| Tipo aceito: `image/jpeg`, `image/png`, `image/gif`, `image/webp` | 415 |
| Arquivo obrigatório | 422 |
| Arquivo não vazio | 400 |
| Tamanho máximo de 5 MB | 413 |
| Arquivo corrompido (detectado pelo Processamento e repassado) | 422 |
| Processamento fora do ar | 503 |
| Imagem inexistente ou arquivo removido do disco | 404 |
| `username` com 3–30 caracteres, `password` com mínimo de 6 | 422 |
| `username` único | 409 |
| Login com credenciais erradas | 401 |

## Concorrência

- A Galeria chama o Processamento com um `httpx.AsyncClient` criado uma única vez (no `lifespan`) e reutilizado, então a espera pela miniatura não bloqueia as outras requisições. O timeout é configurável com `PROCESSING_TIMEOUT_SECONDS` (padrão 10 s).
- No Processamento, o trabalho de CPU do Pillow roda em uma thread separada (`run_in_threadpool`), fora do event loop.
- **Não use `--workers` maior que 1** no uvicorn: os caches de estado são em memória, e cada worker teria sua própria cópia. A concorrência vem do `async`, das threads e dos locks.

O script `scripts/teste_concorrencia.py` cadastra N usuários e dispara N uploads simultâneos. Com os serviços rodando:

```bash
python scripts/teste_concorrencia.py --total 30
```

Resultado registrado em uma execução: `Uploads solicitados: 30 · Sucessos: 30 · Falhas: 0 · Tempo total: 0.60 segundos`. O resultado depende do ambiente e não é garantia de desempenho.

**Decisões e limitações conhecidas**

O Uvicorn utiliza 1 worker, pois os caches são mantidos em memória e não são compartilhados entre processos. Qualquer usuário autenticado pode ver e baixar todas as imagens, por se tratar de uma galeria colaborativa; o histórico é individual. A rota interna do Processamento não tem autenticação própria. No Compose, sua porta é publicada no host para testes diretos, embora a comunicação entre contêineres use a rede interna. Essa publicação é apropriada para desenvolvimento local; uma implantação acessível a terceiros precisa restringir o acesso.

## Logs

Cada requisição gera uma linha JSON no console (`stdout`) com `servico`, `metodo`, `rota`, `status`, `duracao_ms` e `usuario`. Na Galeria, o usuário é resolvido pelo token; ao chamar o Processamento, a Galeria encaminha `X-User-Context` apenas para correlacionar os logs (não é um mecanismo de autenticação). Eventos de negócio também são registrados: `upload_concluido`, `chamada_processamento`, `falha_miniatura`, `login_falhou`, `thumbnail_entrada` e `thumbnail_resultado`.

Trecho real de um upload (saída dos dois serviços):

```json
{"timestamp": "2026-11-22T18:10:58.939+00:00", "evento": "http_request", "servico": "gallery", "metodo": "POST", "rota": "/auth/login", "status": 200, "duracao_ms": 33.3, "usuario": null}
{"timestamp": "2026-11-22T18:10:58.988+00:00", "evento": "thumbnail_entrada", "servico": "processing", "arquivo": "foto.png", "usuario": "smoke_1795371058"}
{"timestamp": "2026-11-22T18:10:58.993+00:00", "evento": "thumbnail_resultado", "servico": "processing", "status": 200, "tamanho": 1397, "usuario": "smoke_1795371058"}
{"timestamp": "2026-11-22T18:10:58.994+00:00", "evento": "chamada_processamento", "servico": "gallery", "status": 200, "duracao_ms": 9.74}
{"timestamp": "2026-11-22T18:10:58.995+00:00", "evento": "upload_concluido", "servico": "gallery", "usuario": "smoke_1795371058", "id": "56f507f4-e375-4c85-b38d-7b3b1595da65", "tamanho": 2786}
{"timestamp": "2026-11-22T18:10:58.995+00:00", "evento": "http_request", "servico": "gallery", "metodo": "POST", "rota": "/images", "status": 201, "duracao_ms": 11.19, "usuario": "smoke_1795371058"}
{"timestamp": "2026-11-22T18:10:59.021+00:00", "evento": "http_request", "servico": "gallery", "metodo": "GET", "rota": "/images", "status": 200, "duracao_ms": 0.81, "usuario": "smoke_1795371058"}
```

## Rotas

**Galeria (:8001)**

| Método | Rota | Descrição |
|---|---|---|
| GET | `/health` | health-check |
| POST | `/auth/register` | cadastro |
| POST | `/auth/login` | login (devolve token) |
| POST | `/auth/logout` | encerra o token atual (204) |
| POST | `/images` | upload (`multipart/form-data`, campo `file`) |
| GET | `/images` | listagem JSON: autor, data e URL da miniatura |
| GET | `/images/{id}/thumbnail` | prévia |
| GET | `/images/{id}/download` | download do original |
| GET | `/history` | histórico de uploads do usuário logado |

**Processamento (:8002)**

No Compose, a Galeria o acessa pela rede interna. A porta também é publicada no host para health check manual e testes diretos; isso é uma conveniência de desenvolvimento, não uma dependência entre os contêineres. A rota de miniatura não tem autenticação própria. `X-User-Context` é apenas contexto para logs.

| Método | Rota | Descrição |
|---|---|---|
| GET | `/health` | health-check |
| POST | `/internal/thumbnail` | recebe a imagem e devolve a miniatura |

Exemplos de request/response e códigos HTTP: [`docs/api.md`](docs/api.md).

## Estrutura de pastas

```
.
├── gallery_service/
│   ├── main.py                   # Serviço de Galeria
│   ├── db.py                     # persistência SQLite
│   └── Dockerfile                # imagem da Galeria
├── processing_service/
│   ├── main.py                   # Serviço de Processamento
│   └── Dockerfile                # imagem do Processamento
├── common/logging_config.py      # logs JSON e middleware HTTP
├── frontend/                     # interface web
├── docker-compose.yml            # serviços, rede, healthchecks e volume
├── .dockerignore                 # arquivos excluídos do contexto de build
├── scripts/
│   ├── rodar.sh / rodar.ps1      # sobe os dois serviços juntos
│   ├── smoke_test.sh             # fluxo completo com curl
│   ├── teste_concorrencia.py     # uploads simultâneos
│   └── teste_carga.py            # teste de carga da Galeria
├── tests/                        # pytest: test_galeria, test_processamento, test_regras
├── storage/                      # imagens enviadas (ignoradas pelo git)
├── docs/
│   ├── api.md                    # contrato da API
│   └── relatorio_carga.md        # relatório do teste de carga
├── requirements.txt              # dependências com versões fixas
└── README.md
```

## Como rodar

Requer **Python 3.11+** e `curl`.

### 1. Ambiente

```bash
# Linux/macOS
python3 -m venv .venv
source .venv/bin/activate
```

No Windows PowerShell:

```powershell
py -3 -m venv .venv
.venv\Scripts\Activate.ps1
```

Depois, em qualquer sistema:

```bash
pip install -r requirements.txt
```

### 2. Subir os dois serviços juntos

```bash
# Linux/macOS
./scripts/rodar.sh
```

```powershell
# Windows PowerShell
.\scripts\rodar.ps1
```

O script sobe o Processamento (:8002), espera ele responder e sobe a Galeria (:8001), disponível neste PC e na rede local. `Ctrl+C` encerra os dois.

#### Acessar de outro PC na mesma rede

Deixe os serviços rodando em apenas um PC. No segundo PC, abra `http://IP_DO_SERVIDOR:8001/app`, substituindo `IP_DO_SERVIDOR` pelo IPv4 do computador que iniciou os serviços (no Windows, encontre-o com `ipconfig`; no Linux/macOS, com `ip -4 addr`). Não use `localhost` no segundo PC: esse endereço apontaria para o próprio computador.

Se o firewall do servidor bloquear a conexão, permita entrada TCP na porta 8001 somente no perfil de rede privada. No Windows, uma regra pode ser criada em PowerShell como administrador:

```powershell
New-NetFirewallRule -DisplayName "Galeria Colaborativa (LAN)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8001 -Profile Private
```

Não é necessário abrir a porta 8002 para os outros computadores; o Serviço de Processamento é usado pela Galeria.

Alternativa manual, em **dois terminais** na raiz do projeto:

```bash
# terminal 1 — Processamento
python -m uvicorn processing_service.main:app --port 8002

# terminal 2 — Galeria
python -m uvicorn gallery_service.main:app --host 0.0.0.0 --port 8001
```

Documentação interativa: http://localhost:8001/docs

### 3. Testar

Com os serviços rodando, em outro terminal:

```bash
./scripts/smoke_test.sh
```

O smoke test faz cadastro → login → upload → listagem → prévia → download → histórico contra os serviços reais e mostra `OK` ou `FALHOU` em cada passo (no Windows, rode pelo Git Bash ou WSL).

Testes automatizados (não precisam dos serviços no ar):

```bash
python -m pytest
```

## Teste de carga

Com os serviços rodando, execute o teste de carga na raiz do projeto:

```bash
python scripts/teste_carga.py --usuarios 20 --ciclos 5 --concorrencia 20
```

Na execução registrada, foram 400 requisições em 4.39 s, taxa média de 91.1 req/s e 0 erros. Upload teve média de 555.7 ms e p95 de 592.3 ms; listagem, prévia e download tiveram média de 8.3 ms, 19.3 ms e 20.2 ms, respectivamente. São medições daquele ambiente, não uma garantia. Consulte [`docs/relatorio_carga.md`](docs/relatorio_carga.md) para os parâmetros e a tabela completa.

### 4. Rodar com Docker

Requer Docker Desktop ou Docker Engine com suporte a contêineres Linux e Docker Compose v2. Na raiz do projeto:

```bash
docker compose up --build
```

O Compose constrói e inicia os dois serviços. A Galeria fica disponível em http://localhost:8001/docs e aceita conexões encaminhadas pela rede. O Processamento é acessível pelo host somente em http://localhost:8002, para testes locais; a porta não fica exposta aos outros PCs. A Galeria chama o Processamento pelo nome do serviço (`processing:8002`) na rede interna. O endpoint interno não autentica chamadas. O Compose aguarda o healthcheck do Processamento antes de iniciar a Galeria.

O volume `./storage:/app/storage` mantém os arquivos enviados na pasta `storage/` do projeto. O banco galeria.db fica no mesmo volume e os dados sobrevivem a docker compose restart e docker compose down. Para encerrar, use `Ctrl+C`; para remover os contêineres e a rede, execute `docker compose down`.

### Abrir a interface gráfica

Com os serviços no ar (script ou Docker), abra **http://localhost:8001/app** no computador servidor. Para outros PCs na mesma rede, use `http://IP_DO_SERVIDOR:8001/app` conforme as instruções acima. Cadastre-se, entre, envie imagens e use a galeria, a prévia, o download e a aba Histórico. A galeria se atualiza sozinha a cada 5 segundos. Erros (tipo inválido, arquivo grande, falha de miniatura, sem conexão) aparecem na tela.

## Exemplos com curl

```bash
# cadastro
curl -X POST localhost:8001/auth/register -H "Content-Type: application/json" \
  -d '{"username": "ana", "password": "segredo"}'

# login: guarda o token na variável TOKEN
TOKEN=$(curl -s -X POST localhost:8001/auth/login -H "Content-Type: application/json" \
  -d '{"username": "ana", "password": "segredo"}' | python -c 'import sys, json; print(json.load(sys.stdin)["token"])')

# upload (multipart/form-data, campo file)
curl -X POST localhost:8001/images -H "Authorization: Bearer $TOKEN" -F "file=@foto.png"

# listagem (autor, data e URL da miniatura)
curl localhost:8001/images -H "Authorization: Bearer $TOKEN"

# prévia (miniatura JPEG) — troque <id> pelo id devolvido no upload
curl -o miniatura.jpg localhost:8001/images/<id>/thumbnail -H "Authorization: Bearer $TOKEN"

# download do original, com o nome enviado
curl -OJ localhost:8001/images/<id>/download -H "Authorization: Bearer $TOKEN"

# histórico de uploads do usuário
curl localhost:8001/history -H "Authorization: Bearer $TOKEN"
```

## Equipe

- Gustavo José Carneiro Leão Neto
- Kauã Wallace Silva Melo
- Luiz Ribeiro da Silva Neto
- Ithalo Henrique Ferreira dos Santos Silva
