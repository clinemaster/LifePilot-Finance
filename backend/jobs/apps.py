from django.apps import AppConfig


class JobsConfig(AppConfig):
    name = "jobs"
    verbose_name = "Background work"

    def ready(self) -> None:
        """Import whatever registers a handler that belongs to nobody.

        A feature's handler is registered by the feature — OCR by
        `wallet.apps`, because reading a document's text is the wallet's
        work. What is imported *here* is work no feature owns: the sweep
        for `Kind.SWEEP`, which looks at a wallet and a notepad in one
        pass and could not sensibly be registered by either.

        Either way the point is the same one this method was written for:
        the **worker** is the process that has to be able to run a
        handler, and a worker never imports a view. A handler registered
        only by an HTTP import would be missing from the one place it is
        needed.

        Stage 13 added the second one: `Kind.EXPORT`, which reads the
        ledger, the wallet, the notepad, the recorder, the job table and
        the audit trail. It owns no feature either, so it is registered
        here beside the sweep.

        Release 2 Phase C adds the third: `Kind.RECURRENCE`, which writes
        the transactions a repeating schedule owes. It reads the ledger
        and the schedules and belongs to no feature either, so it is
        registered here beside the other two.

        None of them imports a feature at module scope, so this costs the
        app registry nothing while it is still being built.
        """
        from lifepilot_api import (  # noqa: F401
            export_job,
            recurrence_job,
            sweep_job,
        )
