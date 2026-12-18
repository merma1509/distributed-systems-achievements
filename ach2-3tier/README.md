# increment-api — three-tier increment service

`CLIENT -> WEB-SERVER -> APP-SERVER -> DATABASE`

`POST /increment {"number": n}` returns `{"result": n+1}`. Two rejection
cases, both answered with 409 and an ERROR line on stdout:

- `n` was already processed
- `n+1` was already processed (i.e. `n` is one less)

Numbers live in Postgres (`processed_numbers`, PK = the number).

## Diagrams

`uml/component.puml` and `uml/sequence.puml` — the PNGs next to them are
the rendered versions (`docker run --rm -v "$PWD/uml:/work" -w /work
plantuml/plantuml -tpng *.puml`).

## Run

```
docker compose up -d --build          # api on :8080
curl -X POST localhost:8080/increment -d '{"number":5}' -H 'Content-Type: application/json'
```

Config is env-only: `DATABASE_URL`, `DB_RETRY_SEC`.

## Deploy

```
docker build -t <user>/increment-api:1.0 .
docker push <user>/increment-api:1.0

# fill in image + host in k8s/app.yaml, then:
kubectl -n student-<NN> apply -f k8s/postgres.yaml -f k8s/app.yaml
```

Python deps are managed with uv (`pyproject.toml`/`uv.lock`);
`uv sync` for a local venv, the Dockerfile does the same in-image.
