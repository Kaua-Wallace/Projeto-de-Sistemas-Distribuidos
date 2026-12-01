# Contrato da API REST

Rotas protegidas usam o cabeçalho `Authorization: Bearer <token>`. Sem token, ou com token inválido ou expirado, a resposta é `401`. Os tokens têm validade padrão de 24 horas, configurável pela variável `TOKEN_TTL_SEGUNDOS`.

## Galeria — http://localhost:8001

### POST /auth/register
```json
{"username": "ana", "password": "segredo"}
```
`username`: 3 a 30 caracteres, apenas letras, números, `_`, `.` e `-`, sem iniciar com ponto; `password`: mínimo 6.

`201` `{"username": "ana"}` · `409` usuário existe · `422` username ou senha fora do formato

O username deve ter de 3 a 30 caracteres, usar letras ASCII, números, `_`, `.` ou `-` e não pode começar com ponto. A senha deve ter ao menos 6 caracteres. As senhas são armazenadas como hashes PBKDF2-SHA256 com salt aleatório.

### POST /auth/login
Mesmo corpo do cadastro. `200` `{"token": "abc123..."}` · `401` credenciais inválidas

### POST /auth/logout

Requer autenticação. Invalida o token enviado no cabeçalho e retorna `204` sem corpo. A interface atual limpa a sessão local ao clicar em **Sair**, mas não chama essa rota; para invalidar o token no servidor, o cliente deve fazer a chamada explicitamente.

### POST /images
`multipart/form-data` com o campo `file` (jpeg, png, gif ou webp, até 5 MB).

O `nome` retornado é o nome de exibição, único por usuário: um segundo `foto.png` do mesmo usuário vira
`foto (2).png`, o terceiro `foto (3).png`. O arquivo em disco usa sempre um UUID, então nada é sobrescrito,
mesmo com uploads simultâneos. O tipo é validado pelo `Content-Type` **e** pelo formato real da imagem.
```bash
curl -X POST localhost:8001/images -H "Authorization: Bearer $TOKEN" -F "file=@foto.png"
```
`201`:
```json
{"id": "32fe5d7c-...", "autor": "ana", "data": "2026-11-17T01:50:00", "nome": "foto.png",
 "tipo": "image/png", "tamanho": 1949, "url_miniatura": "/images/32fe5d7c-.../thumbnail"}
```
`400` vazio · `401` sem token · `413` maior que 5 MiB (também rejeitado cedo pelo `Content-Length`) ·
`415` MIME declarado não aceito · `422` sem arquivo, imagem corrompida, formato real não suportado, formato real diferente do
declarado ou dimensões excessivas · `500` falha ao gravar no disco ou registrar os metadados (os arquivos
são removidos) · `502` falha inesperada no Processamento · `503` Processamento indisponível

### GET /images
Lista as imagens de todos os usuários, mais recentes primeiro por padrão. Parâmetros opcionais:

| Parâmetro | Valores | Padrão | Descrição |
|---|---|---:|---|
| `autor` | nome de usuário | — | Filtra pelo nome exato do autor. |
| `ordem` | `data_desc`, `data_asc` | `data_desc` | Ordena pela data do envio, da mais recente ou da mais antiga. |
| `limit` | inteiro maior que 0 | `100` | Número máximo de imagens retornadas. |
| `offset` | inteiro maior ou igual a 0 | `0` | Número de imagens a ignorar para paginar os resultados. |

Os filtros e a ordenação são aplicados antes da paginação. Exemplo:

```bash
curl 'localhost:8001/images?autor=ana&ordem=data_asc&limit=20&offset=0' \
  -H "Authorization: Bearer $TOKEN"
```

`200`:
```json
[{"id": "32fe5d7c-...", "autor": "ana", "data": "2026-11-17T01:50:00",
  "nome": "foto.png", "tamanho": 1949,
  "url_miniatura": "/images/32fe5d7c-.../thumbnail"}]
```
`401` sem token · `422` valor inválido para `ordem`, `limit` ou `offset`

### GET /images/{id}/thumbnail
`200` imagem `image/jpeg` · `401` · `404` imagem não existe ou arquivo não está mais no disco

### GET /images/{id}/download
`200` arquivo original, com o nome enviado no `Content-Disposition` · `401` · `404` imagem não existe ou
arquivo não está mais no disco

### GET /history
Retorna somente os uploads do usuário autenticado, ordenados do mais recente para o mais antigo. Cada item inclui a URL da miniatura:
```json
[{"usuario": "ana", "image_id": "32fe5d7c-...", "nome": "foto.png",
  "data": "2026-11-17T01:50:00", "url_miniatura": "/images/32fe5d7c-.../thumbnail"}]
```
`401` sem token

## Processamento — porta 8002

No Docker Compose, a Galeria chama o Processamento pelo endereço interno `http://processing:8002`. A porta do Processamento é publicada apenas em `127.0.0.1:8002` para testes locais no host; não fica acessível aos outros computadores da rede e não é necessária à comunicação entre contêineres. Em execução local sem Docker, os dois serviços usam `localhost`.

O serviço não implementa autenticação própria nesta rota. `X-User-Context` é somente contexto para os logs e pode ser omitido; não deve ser tratado como credencial.

### POST /internal/thumbnail
`multipart/form-data` com o campo `file`. A Galeria também envia `X-User-Context` para correlacionar
os logs entre os serviços; esse cabeçalho é apenas contexto de log, não autentica a chamada.

Exemplo de chamada e gravação da miniatura:
```bash
curl -X POST http://localhost:8002/internal/thumbnail \
  -H "X-User-Context: ana" \
  -F "file=@foto.png" \
  --output miniatura.jpg
```

`200` corpo = bytes `image/jpeg` (lado máx. 256 px) ·
`400` vazio · `413` grande · `415` MIME declarado não aceito ou formato real não suportado · `422` imagem corrompida,
formato real diferente do declarado ou dimensões excessivas (limite de 40 milhões de pixels)

A miniatura respeita a orientação EXIF e compõe imagens com transparência sobre fundo branco.
