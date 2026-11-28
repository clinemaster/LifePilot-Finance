"""The whole URL surface.

Versioned from the first endpoint, because the client that calls these is
installed on a phone and cannot be redeployed in step with the server. A v2
can live beside v1 for as long as old installs need it.
"""

from django.urls import include, path

urlpatterns = [
    path("api/v1/", include("api.urls")),
]
