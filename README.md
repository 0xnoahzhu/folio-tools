# folio-tools

Builds of the tools Folio downloads on first launch that have no upstream macOS release. Today that is only git-crypt, which Folio offers when a ledger is encrypted.

Each release holds the macOS archives (arm64 and x64), their `SHA256SUMS`, and the exact sources they were built from. Folio checks every file against the sha256 pinned in its signed `tools.lock.json` before it runs it.

To build a new version, update `versions.env` and run the git-crypt workflow. `scripts/build-git-crypt.sh` also runs locally on a Mac with the Xcode command line tools.

git-crypt is GPL-3.0-or-later and OpenSSL is Apache-2.0; their license texts are inside each archive under `share/licenses/`. The scripts here are MIT.
