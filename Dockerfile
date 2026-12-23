# Start with the official, standard Python image
FROM python:3.12-slim-bookworm AS builder

# Set up your working directory and copyting UV binaries
WORKDIR /app
COPY --from=ghcr.io/astral-sh/uv:0.5.0 /uv /uvx /bin/
# Copy configuration files for dependancy installaiton
COPY pyproject.toml uv.lock ./

# Keep development tools out of the runtime image.
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev

# Stage 2: Final minimal runtinme image

FROM python:3.12-slim-bookworm

WORKDIR /app

COPY --from=builder /app/.venv /app/.venv

COPY . .

RUN SECRET_KEY=build-only-secret \
    ALLOWED_HOSTS=localhost \
    /app/.venv/bin/python manage.py collectstatic --noinput

ENV PATH="/app/.venv/bin:$PATH"

COPY entrypoint.sh /entrypoint.sh
RUN chmod 0555 /entrypoint.sh \
    && addgroup --gid 1000 app \
    && adduser --uid 1000 --ingroup app --no-create-home --disabled-password --gecos "" app \
    && chown -R app:app /app

USER 1000:1000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz/', timeout=2).read()" || exit 1

ENTRYPOINT ["/entrypoint.sh"]
CMD ["gunicorn", "securityaudit.wsgi:application", \
     "--bind", "0.0.0.0:8000", \
     "--workers", "3", \
     "--control-socket", "/tmp/gunicorn.ctl"]
