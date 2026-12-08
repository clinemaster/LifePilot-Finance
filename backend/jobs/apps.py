from django.apps import AppConfig


class JobsConfig(AppConfig):
    name = "jobs"
    verbose_name = "Background work"

    def ready(self) -> None:
        """Import whatever registers a handler.

        Empty today: the first handler is OCR in Stage 3, and it will be
        imported here so that a worker process has the registry populated
        without having to know which features exist. A handler registered
        only by an HTTP view's import would be missing from the worker,
        which is the one process that has to be able to run it.
        """
