FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim

WORKDIR /srv
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project
COPY app/main.py .

ENV DATABASE_URL=postgresql://app:app@db:5432/appdb \
    DB_RETRY_SEC=2

EXPOSE 8000
CMD ["uv", "run", "--no-sync", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
