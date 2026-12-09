from django.apps import AppConfig


class MeetingsConfig(AppConfig):
    name = "meetings"
    verbose_name = "Smart Meeting Recorder"

    def ready(self) -> None:
        """Register the transcription handler.

        Imported here rather than by the view that queues the job, because
        the **worker** is the process that has to be able to run it and it
        never imports a view — the same reason `wallet.apps` registers OCR.
        A handler registered only by an HTTP import would be missing from
        the one place it is needed.
        """
        from . import transcribe  # noqa: F401  (imported for its @register)
