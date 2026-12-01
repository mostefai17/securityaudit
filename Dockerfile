# Start with the official, standard Python image
FROM python:3.12-slim-bookworm AS builder

# Set up your working directory and copyting UV binaries
WORKDIR /app
COPY --from=ghcr.io/astral-sh/uv:0.5.0 /uv /uvx /bin/
# Copy configuration files for dependancy installaiton
COPY pyproject.toml uv.lock ./

# Sync dependencies without dev packages into a dedicated virtualenv
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen 

# Stage 2: Final minimal runtinme image

FROM python:3.12-slim-bookworm

WORKDIR /app

COPY --from=builder /app/.venv /app/.venv

COPY . .

RUN SECRET_KEY=build-only-secret \
    ALLOWED_HOSTS=localhost \
    /app/.venv/bin/python manage.py collectstatic --noinput

#Place the virual environment binaries directly into the PATH
ENV PATH="/app/.venv/bin:$PATH"

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["gunicorn", "securityaudit.wsgi:application", \
     "--bind", "0.0.0.0:8000", \
     "--workers", "3", \
     "--control-socket", "/tmp/gunicorn.ctl"]
