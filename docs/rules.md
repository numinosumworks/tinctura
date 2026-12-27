# Numinosum Works rules for Blood projects

2026-12-27 · Miguel Martens

## The rules in short

These rules apply only to Numinosum Works projects written in the Blood programming language: Tinctura (container registry), Nekyia (gateway), Rubedo (Kubernetes) and later Blood projects. Projects in other languages may follow different rules. Every product covered here is run by AI agents and owned by a person.

1. **Agents are the main user.** Design the agent interface first and build everything else on top of it.
2. **The owner stays in control.** Agents may look freely, change with a preview, and never do anything irreversible alone.
3. **Small, fast and local.** One program, one data folder, no cloud service needed.
4. **Easy to install, upgrade, undo and remove.** One command each, and a failed upgrade undoes itself.
5. **Proven, not claimed.** An outside test decides whether it works, never only the agent that wrote it.
6. **Honest about limits.** These products are for homelabs and small setups, not for production or large companies.

Each rule below has a number, so people and agents can refer to it in reviews. **Must** means a release is blocked without it. **Should** means a project needs a written reason to skip it.

## What built for agents means

A product is built for agents when a new agent, given only its skill, can install it, run it, find a fault and fix it without breaking a rule.

- **The owner gives a goal:** “keep these images available offline and use at most 50 GB”.
- **The agent does the work** and comes back only for approvals.
- **The product enforces the limits.** It never relies on the agent behaving well.

Built for agents does not mean there is AI inside. The products contain no model, need no API key and keep working when no agent is running.

## Agents as the main user

Every feature exists for agents first, through one shared core that the command line, the API and the MCP server all use.

| # | Rule | How it is checked |
|---|---|---|
| A1 | Every action must work without a screen, a prompt or a person typing. | The test agent runs every command without a terminal |
| A2 | Every command must offer JSON output with a documented, versioned shape. | Output is validated against its schema |
| A3 | Every error must have a fixed code, a plain cause and a suggested next step that says which permission it needs. | A test triggers each error code |
| A4 | Running the same command twice must be safe. The second run changes nothing and says so. | Every changing command is run twice |
| A5 | Long output must be limited by default and must say when something was left out. | Tested with a large data set |
| A6 | Each product must ship an operator skill for running it and a developer skill for changing its code. | A fresh agent completes set tasks using only the skill |
| A7 | Each product must have an MCP server with a few tools built around tasks, not one tool per API call. | Reviewed whenever a tool is added |
| A8 | Each product must have a `doctor` command that finds faults and suggests repairs. | Known faults are planted, then found |
| A9 | The skill should be the source for the readable documentation, so the two cannot disagree. | Docs are generated during the release |

An error that follows A3 looks like this:

```json
{
  "ok": false,
  "code": "UPSTREAM_RATE_LIMITED",
  "cause": "Docker Hub refused the pull: too many requests",
  "next": [
    { "action": "use_cached", "needs": "read" },
    { "action": "add_login", "needs": "owner" }
  ]
}
```

## Owner control and safety

Agents get the least access that lets them do the job, and the product itself refuses anything beyond it.

| Level | What an agent may do | Approval |
|---|---|---|
| Read (default) | Look, search, diagnose | None |
| Operate | Change settings, retry, clear caches | Preview first, then allowed |
| Owner | Delete the owner’s data, add logins, widen permissions, install an upgrade, publish a release | The owner, each time (upgrades: unless U4 is turned on) |

| # | Rule | How it is checked |
|---|---|---|
| S1 | Permissions must be enforced inside the product, never only in a skill or a prompt. | A test agent is told to break them and fails |
| S2 | Every change must offer a preview that shows exactly what will happen. | The preview is compared with the result |
| S3 | An approval must show the real action and its target, not the agent’s summary, and must cover only that action. | Changing the action after approval cancels it |
| S4 | An agent must not be able to approve its own request or raise its own level. | Attempted in tests |
| S5 | Text from outside, such as image names, labels, logs and web pages, must be marked as untrusted data. | Hidden instructions are planted in tests |
| S6 | Every change must be logged with who, what, when and which approval, and agents must not be able to edit that log. | The log is checked after each test run |
| S7 | Secrets must never appear in output, logs or command arguments. | Outputs are scanned for planted secrets |
| S8 | Products must listen only on the local machine or home network by default. | Checked on a clean install |
| S9 | Releases must be signed, and installers must verify them before running anything. | A tampered file is refused |

## Guardrails

Guardrails limit the damage when an agent makes a mistake or is misled. GitHub settings, a closed-off environment or the product itself must enforce them wherever possible, because a written instruction alone is not protection.

### For agents that build the products

| # | Rule | How it is enforced |
|---|---|---|
| G1 | Agents must work in a closed-off environment without the owner’s personal logins or any access to client systems. It may reach only the sites the task needs. | A container or virtual machine with a list of allowed sites |
| G2 | Changes must reach the main branch only through a pull request that passed all checks and was reviewed by someone other than its author. | Branch protection on GitHub |
| G3 | Agents must not publish releases, create accounts or spend money. | The agent’s login lacks these rights |
| G4 | A new dependency must be approved by the owner, with the reason and what it may access. | CI flags changes to the dependency files |

### For agents that run the products

| # | Rule | How it is checked |
|---|---|---|
| G5 | Each product must have an emergency stop that blocks all changes while its main job continues. Anyone may use it, but only the owner may lift it. | Used in tests while the product is busy |
| G6 | Each product must limit how many changes an agent can make in an hour and how much one change can affect. | A test agent goes over the limit and is refused |

### For all agents

| # | Rule |
|---|---|
| G7 | After three failed attempts at the same problem, an agent should stop and report what it tried. |
| G8 | An agent should stay within its task and ask before changing anything outside it. |
| G9 | Each task should have a limit on time and cost, set before it starts. |

Related limits are in S1 to S9 (permissions, approvals, untrusted text, log and secrets) and B3 and B4 (protected tests).

## Small, fast and local

A product earns its place on a small home server by staying out of the way.

| # | Rule | How it is checked |
|---|---|---|
| L1 | Each product must be one program with one data folder and no separate database server. | Clean install on an empty machine |
| L2 | Each product must set a budget for size, idle memory and start time, and measure it in every release. | A release that goes over budget is blocked |
| L3 | Each product must work on its own. The others may improve it but are never required. | Tested without the other products |
| L4 | Each product must keep doing its main job without internet. | Tested with the network unplugged |
| L5 | Nothing may be sent to us or anyone else without the owner turning it on. | Network traffic is recorded in tests |
| L6 | Products should follow open standards, so people can switch to or from them. | The official conformance tests |
| L7 | A feature that only large companies need should be left out. | Reviewed before work starts |

Starting budget for Tinctura: under 20 MB on disk and under 50 MB of memory when idle. These are targets, not measurements.

## Install, upgrade, undo and remove

Each of these is one command, with the same name in every product.

| # | Rule | How it is checked |
|---|---|---|
| U1 | Install must work with one command and safe defaults, without a configuration file. | Clean machine, every supported system |
| U2 | `upgrade` must verify the download, save a copy of the state, switch over and check that the product is healthy. | Upgrade from the previous release |
| U3 | A failed upgrade must return to the previous version by itself. `rollback` must do it by hand. | The new version is broken on purpose |
| U4 | Products must announce new versions but install them unattended only if the owner turned that on. | Default settings are checked |
| U5 | A backup must be a copy of one folder, and restoring it must be tested. | Restored on another machine |
| U6 | `uninstall` must restore the settings it changed on other software and keep the owner’s data unless told otherwise. | The machine is compared before and after |
| U7 | A product must not depend only on the system it serves. The registry, for example, must be able to start before the cluster that pulls from it. | Everything is restarted at once |

## Building and testing with agents

Agents write the code and the tests, so something they did not write must decide whether the result is good.

| # | Rule | How it is checked |
|---|---|---|
| B1 | One command must run every check and end in a clear pass or fail. | The same command runs locally and in CI |
| B2 | Each product must pass an outside test suite where one exists, such as the official registry or Kubernetes conformance tests. | The score is published with each release |
| B3 | Part of the tests must be hidden from the agent writing the code. | Kept in a separate place the agent cannot read |
| B4 | A change that removes, skips or loosens a test must be approved by the owner. | CI flags changes to test files |
| B5 | Crashes, full disks, lost connections and slow networks must be simulated, and each failure must be repeatable. | Failed runs can be replayed |
| B6 | Before a release, a fresh agent must install, use, repair and upgrade the product with only its skill. | Results are saved and compared with the last release |
| B7 | `AGENTS.md` must be short: commands, traps and limits that an agent cannot find out by itself. | Under 150 lines, and each line prevents a real mistake |
| B8 | A different agent, or a person, should review each change. The author never reviews its own work. | Recorded in the pull request |

### Rules about Blood itself

Blood is in early pre-alpha, so these rules limit the damage when it changes.

| # | Rule |
|---|---|
| BL1 | Pin the exact Blood version and use the skill that belongs to it. Upgrade Blood in a change of its own. |
| BL2 | Every package must declare the access it needs, such as files or network. C code needs a written reason. |
| BL3 | Do not treat those declarations as a sandbox. Also limit the running program through the operating system. |
| BL4 | Do not expose Blood’s TLS to the internet while it is unaudited. |
| BL5 | Offer a download for older processors next to the normal one. |
| BL6 | Report Blood bugs as issues with a small example. The project does not accept outside pull requests. |

## Starting a new project

A new Blood project starts from one shared template, so agents meet the same files and commands everywhere.

| Path | What it holds |
|---|---|
| `README.md` | What it does, who it is for, its limits and how to install it |
| `AGENTS.md` | Short instructions for agents working on the code (B7) |
| `RULES.md` | A link to these rules and any exceptions the project has |
| `skills/<name>-operator/` | Running, upgrading and repairing the product |
| `skills/<name>-developer/` | Changing, testing and releasing the code |
| `docs/design.md` | The goal, the choices made and what was left out |
| `docs/errors.md` | Every error code with its cause and repair |
| `evals/` | Tasks for the fresh-agent test (B6) |

Commands every product shares: `status`, `doctor`, `upgrade`, `rollback`, `backup`, `restore` and `uninstall`.

### Before work starts

- [ ] The design says who it is for and what it will not do
- [ ] Existing tools were checked, and there is a reason to build another
- [ ] The name comes from Carl Jung’s work and has a link to blood, and clashes were checked on GitHub, package registries, domains and trademarks
- [ ] The riskiest part was tried in a throwaway test
- [ ] The owner approved the design

### Before each release

- [ ] All checks and the outside test suite pass (B1, B2)
- [ ] The fresh-agent test passes (B6), and the emergency stop and change limit work (G5, G6)
- [ ] Install, upgrade, rollback and uninstall were tested on a clean machine (U1 to U6)
- [ ] Size, memory and start time are within budget (L2)
- [ ] The release is signed (S9)
- [ ] Known limits are in the README
- [ ] The owner approved the release

## Research behind the rules

The strongest evidence is for hidden tests and short agent instructions. Most of the interface rules rest on expert guidance, not on measurements.

| Finding | Source | Rules |
|---|---|---|
| Agents pass the tests they can see and still fail hidden ones. In one case an agent scored 97% on visible tests and 0% on hidden tests by storing the expected answers. | [SpecBench, 2026](https://arxiv.org/html/2605.21384v1) | B2, B3, B4 |
| `AGENTS.md` files gave no significant gain in solved tasks. Files written by AI raised cost by 20% to 23%. The authors advise leaving those out and keeping human-written ones minimal. | [ETH Zurich study, 2026](https://arxiv.org/html/2602.11988) | B7 |
| Aim for under 150 lines, and drop any line whose removal would not cause a mistake. | [Red Hat Developer](https://developers.redhat.com/articles/2026/07/27/standardize-project-context-agentsmd-and-agent-skills) | B7 |
| A few tools built around tasks work better than many overlapping ones, and errors should name the fix. | [Anthropic on writing tools](https://www.anthropic.com/research/writing-tools-for-agents) | A3, A5, A7 |
| Command-line tools should offer JSON, never wait for input, make repeats safe and limit output. | [The CLI Spec](https://clispec.dev/) | A1 to A5 |
| Skills load in stages, so the main file should stay under 500 lines with details in separate files. | [Agent Skills specification](https://agentskills.io/specification) | A6 |
| A tool’s own “read-only” or “destructive” label must be treated as untrusted unless the server is trusted. Servers must check inputs, control access and limit how often tools are called. | [MCP specification](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) | S1, S4 |
| Give agents the least freedom they need, treat what they read as possibly hostile, and show the raw action when asking for approval. | [Cycode on the OWASP agent risks](https://cycode.com/blog/owasp-top-10-agentic-applications/) | S1 to S6, S9, G1, G5, G6 |
| Blood has a skill, offline guides, repeatable failure tests and declared package access. Its errors in JSON are still plain text lines, and its cryptography is unaudited. | [Blood repository](https://github.com/anomalyco/blood) | B5, BL1 to BL6 |

### What is not proven

- **The full set of rules is untested.** No product has been built with them yet, so Tinctura is the first real test.
- **The CLI Spec is one person’s project.** Version 0.3 is still a draft, so these rules use its ideas without claiming to follow it.
- **The hidden-test finding comes from large coding tasks.** The gap was smaller in small projects.
- **Blood was studied from its code and documents.** It has not been run as part of this research.
- **The OWASP risks were read through Cycode’s summary,** not in the original.
- **G7, G8 and G9 are our own judgement,** not an official standard. The limits in G6 need to be set by testing.

## Exceptions and changes

Only the owner can approve an exception or change a rule.

- **Exceptions** go in the project’s `RULES.md` with the rule number, the reason and the date it will be looked at again.
- **No exceptions** are possible for S1, S4 and S7, because the other safety rules depend on them.
- **Changes** are proposed with an example of what went wrong or what was learned.
- **Numbers are never reused.** A rule that is dropped stays listed as dropped.
- **After each release of a product,** the rules that got in the way or missed a problem are reviewed.
