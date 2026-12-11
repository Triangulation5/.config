#!/usr/bin/env python3
"""List unique executable commands available through PATH as JSON."""

import json
import os
import sys


def discover_commands(path=None):
    directories = (os.environ.get("PATH", "") if path is None else path).split(os.pathsep)
    commands = {}
    for directory in directories:
        if not directory:
            continue
        try:
            with os.scandir(directory) as files:
                for file in files:
                    name = file.name
                    if name in commands or any(ord(char) < 32 for char in name):
                        continue
                    try:
                        if file.is_file(follow_symlinks=True) and os.access(file.path, os.X_OK):
                            commands[name] = os.path.abspath(file.path)
                    except OSError:
                        continue
        except OSError:
            continue
    return [{"name": name, "path": commands[name]} for name in sorted(commands)]


if __name__ == "__main__":
    json.dump(discover_commands(), sys.stdout)
    sys.stdout.write("\n")
