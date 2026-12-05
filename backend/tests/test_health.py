"""Unit tests for backend health check endpoints."""

from starlette.testclient import TestClient
from app.main import app

client = TestClient(app)


def test_root_endpoint():
    """Verify the root welcome endpoint returns 200 OK."""
    response = client.get("/")
    assert response.status_code == 200
    data = response.json()
    assert "KabadiSetu" in data["message"]


def test_health_check_endpoint():
    """Verify GET /health returns operational status and 200 OK."""
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert data["message"] == "KabadiSetu backend is running"
    assert "timestamp" in data


def test_api_v1_health_endpoint():
    """Verify GET /api/v1/health returns online status."""
    response = client.get("/api/v1/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "online"
    assert data["api_version"] == "v1"

