# Releasing bawl

A release is a `vX.Y.Z` tag on a `main` commit that passed CI. The Release workflow
(`.github/workflows/release.yml`) refuses anything else.

## Verifying a download

Every release carries a signed statement (a GitHub artifact attestation) that the
Release workflow built its binaries from the release's tag. Check yours with the
[GitHub CLI](https://cli.github.com), logged in (`gh auth login`), with the version and file you
downloaded:

    sha256sum -c SHA256SUMS --ignore-missing
    gh attestation verify bawl-linux-x86_64 --repo AstralDrift/blood-awl \
      --signer-workflow AstralDrift/blood-awl/.github/workflows/release.yml \
      --source-ref refs/tags/vX.Y.Z

The second command exits 0 only if this repository's `release.yml` built that exact file from that
tag.

## Rebuilding a release

Releases (tags `vX.Y.Z`) attach `bawl-linux-x86_64`, `SHA256SUMS` (`sha256sum` format) and the licences. The bytes depend on the
source, the Blood version `package.blood` pins, and the clang and musl of the Arch Linux packages of the day named in
`tests/arch.sh` (`RELEASE_DATE`). With docker you can build the same ones and compare:

    git checkout vX.Y.Z
    tests/arch.sh --release ./dev release
    cat blood-out/release/SHA256SUMS

The folder, the user and the machine do not matter. `bawl --version` prints the version and commit
(`bawl X.Y.Z (COMMIT)`); without git the build has `(unknown)` in place of the commit, so build from a git checkout
of the tag.

Every push to `main` also uploads that binary as a workflow artifact, `bawl-<commit>`, kept 14 days.

## Cutting a release

1. In a PR, set `version` in `package.blood` to the new version (semver; before 1.0 a
   minor bump may break things). Merge it once CI is green.
2. Wait for CI on that `main` commit to finish green (`gh run list -b main -L 1`).
3. Tag that commit and push the tag:

       git checkout main && git pull --ff-only
       git tag -a vX.Y.Z -m "bawl vX.Y.Z"
       git push origin vX.Y.Z

4. The Release workflow checks the tag against `package.blood`, checks the commit is on
   `main` and that every CI job passed on it, builds the binary on two runners, runs the unit tests and,
   against that binary, the budgets, end-to-end, embedder-contract and sandbox suites, and publishes only if both
   builds are byte-identical and the attestation it just made verifies.
   Release notes are the tag's section of `CHANGELOG.md` (write it in the version PR), the
   checksums, and GitHub's generated list of merged PRs.

If the gate fails because CI was still running, re-run the workflow from the Actions tab
once CI is green. CI runs on the last commit of each push to `main`, and a queued run is
cancelled when a newer push arrives, so a commit can be on `main` with no CI result: run CI on
the tag (`gh workflow run ci.yml --ref vX.Y.Z`), then re-run the Release workflow.

A bad tag: delete the release and the tag, fix on `main`, and use the next patch version; never
move a published tag.

To check reproducibility without publishing, run the Release workflow by hand
(workflow_dispatch) on a branch. Run by hand on a tag, it publishes.

## Staying on the newest Blood

`.github/workflows/blood.yml` looks for a new release every six hours, tries bawl with it, and ends red when there is
one. Then:

    ./dev blood                      # the pin in package.blood, and the copy of its TLS package
    ./dev verify --all
    tests/push_check.sh --install    # the hook runs the compiler it found at install

When something no longer compiles, the release's `UPGRADE.md` says what changed.

## Repository settings

These live on GitHub, not in the repo:

- Ruleset for `main`: require a pull request and the `test` check, which waits for every other job; block force-pushes
  and deletion.
- Ruleset for tags `v*`: block deletion and updates, so a published tag cannot move.
