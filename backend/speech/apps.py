from django.apps import AppConfig


class SpeechConfig(AppConfig):
    name = "speech"
    verbose_name = "Shared speech recognition"

    #: Nothing is registered on `ready()`.
    #:
    #: Unlike `meetings.apps` and `wallet.apps`, this app queues no job and
    #: therefore has no handler for a worker to find. Its provider map is
    #: populated by `providers.py`, which `engine.provider()` imports at the
    #: moment it is asked -- so a deployment that never starts a session
    #: never imports a provider, and a test that overrides the map does not
    #: have to undo an import that happened at startup.
