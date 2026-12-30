# Rules

Tinctura follows the [Numinosum Works rules for Blood projects](https://github.com/numinosumworks/.github/blob/main/blood/rules.md). They apply only to Numinosum Works projects written in Blood.

Only the owner can approve an exception or change a rule. No exceptions are possible for S1, S4 and S7.

## Exceptions

Each one needs the rule number, the reason and when it will be looked at again.

| Rule | Exception | Reason | Looked at again |
|---|---|---|---|
| G1 | Development for build plans [1](docs/plans/1-proof-and-image-store.md), [2](docs/plans/2-pull-and-cache.md), [3](docs/plans/3-push-and-cleanup.md), [4](docs/plans/4-agent-interface.md) and [5](docs/plans/5-install-and-release.md) happens directly on the owner's Mac | Local development by the owner | When build plan 5 is done. Extended after plan 1 on 2026-12-27, and after plans 2 and 3 and for plan 5 on 2026-12-28 |
| G1 | Throwaway tests and build plans for three optional parts, a terminal interface, a small web page and image scanning, happen directly on the owner's Mac. Building them is not included | Local development by the owner | When these plans are written. Approved on 2026-12-28 |
| B6 | The first release comes without a run of [the fresh-agent test](evals/README.md) with a real agent | The owner decided on 2026-12-30 to skip it. The test itself is ready, and scripts in the place of the agent pass it | Before the second release |
