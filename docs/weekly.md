# The weekly round

Once a week someone, usually an agent, goes through this list. `./dev weekly` prints the facts for points 1 to 8; the
`Weekly` workflow does too, with a longer fuzz run, on Sundays. Take the points in this order, and stop after about
three real changes: small and finished beats all of it half done.

1. **Crashes.** A finding of the fuzzer first: make it again with the seed it names, fix it, and add its input as a
   test. Then make that kind of mistake impossible if the code can.
2. **Flaky tests.** A check that failed and then passed without a change is a bug in the test or in bawl. Find out
   which before touching it. Never a longer sleep, a retry or a skip without knowing the cause.
3. **Known defects.** The next kind in [known-defects.md](known-defects.md): change the code so that it cannot happen,
   with a lint rule or a type, and take its rows away.
4. **Dead code.** What nothing uses goes, with its tests. No switch for something that has been decided: an
   experiment that won becomes the code, one that lost is deleted, one that is still open has a row in
   `arena/LOG.md` saying what decides it.
5. **CI speed.** The slowest job. Every check stays: make it faster, do not drop it.
6. **Size.** `./dev weekly` prints `GREW` above 2% over the last row of [metrics.md](metrics.md): that has a reason in
   the commit that caused it, or gets smaller.
7. **Docs.** Read one page of `docs/` as a new user would and try what it says. Fix or delete what is not so.
8. **Blood.** On the newest release ([releasing.md](releasing.md#staying-on-the-newest-blood)). Read its closed
   issues for a line of `tests/bloodbugs.py` that can go, and its open ones for a form to add.
9. **Rules.** A correction made twice this week becomes a lint rule. A rule that never fired and guards nothing goes.

Every change passes `./dev verify --all`. Add the row to `docs/metrics.md`. End with a short report: what was found,
what changed, what is left and why.
