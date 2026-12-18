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
docker build -t mu09mprotonme/increment-api:1.0 .
docker push mu09mprotonme/increment-api:1.0

kubectl create namespace student-14
kubectl -n student-14 apply -f k8s/postgres.yaml -f k8s/app.yaml
kubectl -n student-14 get pods,svc,ing -o wide   # note NodePort + pod's node

# check (NodePort on the node that runs the pod):
curl -X POST http://<node-ip>:<nodeport>/increment \
     -H 'Content-Type: application/json' -d '{"number":5}'
```

Deployed on the class cluster at `172.16.2.43:31583` (node-04) —
`5->6`, duplicate and `n-1` return 409 and log to stdout.

## Load test

```
URL=http://<node-ip>:<nodeport>/increment MIN=1 MAX=10000 WORKERS=32 \
  python3 tools/load.py | sort | uniq -d | wc -l
```

Python deps are managed with uv (`pyproject.toml`/`uv.lock`);
`uv sync` for a local venv, the Dockerfile does the same in-image.
