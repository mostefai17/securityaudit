from django.db import DatabaseError


def test_healthz(client):
    response = client.get("/healthz/")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_readyz(client, mocker):
    cursor = mocker.MagicMock()
    cursor_manager = mocker.patch("scanner.views.connection.cursor")
    cursor_manager.return_value.__enter__.return_value = cursor

    response = client.get("/readyz/")

    assert response.status_code == 200
    assert response.json() == {"status": "ready"}
    cursor.execute.assert_called_once_with("SELECT 1")


def test_readyz_returns_unavailable_when_database_fails(client, mocker):
    mocker.patch("scanner.views.connection.cursor", side_effect=DatabaseError)

    response = client.get("/readyz/")

    assert response.status_code == 503
    assert response.json() == {"status": "not ready"}
