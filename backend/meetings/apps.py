from django.apps import AppConfig


class MeetingsConfig(AppConfig):
    name = "meetings"
    verbose_name = "Smart Meeting Recorder"

    def ready(self) -> None:
        """Register this app's two handlers.

        Imported here rather than by the views that queue the jobs,
        because the **worker** is the process that has to be able to run
        them and it never imports a view — the same reason `wallet.apps`
        registers OCR. A handler registered only by an HTTP import would
        be missing from the one place it is needed.
        """
        from . import draft, transcribe  # noqa: F401  (for their @register)
