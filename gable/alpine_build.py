#!/usr/bin/env python3
"""Write upstream's Alpine build script with the changes Gable's builds make to it.

    gable/alpine_build.py --lwt 6.1.2 [--no-test] > gable-build-inside-alpine.sh

reads scripts/workflow-build-inside-alpine-container.sh and writes it with:

- lwt pinned to the given version before the OPAM dependencies are installed
  (gable-build.yml explains the pin);
- the GnuPG agent stopped before the script deletes the directory it verified
  the opam signature in. Otherwise the agent, seeing its socket deleted, shuts
  down and deletes its other sockets while `rm -rf` is still walking the
  directory, and `rm` fails on the entries that vanished;
- with `--no-test`, the test step left out.

It stops if any of the lines it changes is not found exactly once, so a change
upstream cannot silently drop one of them.
"""

import argparse
import sys
from pathlib import Path

SCRIPT = Path("scripts/workflow-build-inside-alpine-container.sh")
GNUPG_CLEANUP = 'rm -rf "${OPAM_TMP}"'
INSTALL_DEPS = "make install-opam-deps"
TEST = "opam exec -- make core-test"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--lwt", required=True, help="the lwt version to pin")
    parser.add_argument("--no-test", action="store_true", help="leave out the test step")
    args = parser.parse_args()

    lines = SCRIPT.read_text().splitlines()
    for anchor in (GNUPG_CLEANUP, INSTALL_DEPS) + ((TEST,) if args.no_test else ()):
        found = sum(line == anchor for line in lines)
        if found != 1:
            raise SystemExit(f"expected the line '{anchor}' once in {SCRIPT}, found it {found} times")

    out = []
    for line in lines:
        if line == GNUPG_CLEANUP:
            out.append('gpgconf --homedir "${OPAM_TMP}/gnupg" --kill all')
        elif line == INSTALL_DEPS:
            out.append(f"opam pin add -y -n lwt {args.lwt}")
        elif line == TEST and args.no_test:
            continue
        out.append(line)
    sys.stdout.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
