#!/usr/bin/env python
"""Django's command-line utility.

`migrate` has nothing to do here: this service owns no Django tables. The
schema belongs to `lifepilot.db`, which migrates itself when a connection is
opened. See `lifepilot_api/settings.py` for why.
"""

import os
import sys


def main() -> None:
    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "lifepilot_api.settings")
    from django.core.management import execute_from_command_line

    execute_from_command_line(sys.argv)


if __name__ == "__main__":
    main()
