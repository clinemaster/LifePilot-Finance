from django.apps import AppConfig


class WalletConfig(AppConfig):
    name = "wallet"
    verbose_name = "Smart Wallet"

    def ready(self) -> None:
        """Register the OCR handler.

        Imported here rather than by the view that queues the job, because
        the **worker** is the process that has to be able to run it and it
        never imports a view. A handler registered only by an HTTP import
        would be missing from the one place it is needed.
        """
        from . import ocr  # noqa: F401  (imported for its @register)
