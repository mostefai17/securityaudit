import pytest

pytestmark = pytest.mark.django_db


def test_healthz(client):
    response = client.get("/healthz/", secure=True)
    if response:
        assert response.status_code == 200, (
            f"Redirect to: {response.headers.get('Location')}"
        )
        assert response.json() == {"status": "ok"}
    else:
        assert response.status_code == 301
        assert response.json() == {"status": "unhealthy"}


def test_readyz(client):
    response = client.get("/readyz/", secure=True)
    if response:
        assert response.status_code == 200
        assert response.json() == {"status": "ready"}
    else:
        assert response.status_code == 301
        assert response.json() == {"status": "not ready"}
