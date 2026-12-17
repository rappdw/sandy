# Decisions: the decide-with-me default, the waiting signal, and the step loop's packaging (2026-12-17)

Decided by the maintainer on 2026-12-17, one decision at a time. Decisions 1, 2 and 4 are built by plan steps 17 and 18 (decision rows D17 and D18). Decision 3 is built outside this repository. Decision 5 changes nothing.

**Background.** Two activity mismatches were reported against 2.14.0. A session waiting at a multiple-choice question read `idle` (#703), and a live session read `ended` (#704, not covered here). The maintainer also wanted operator decisions walked through one at a time by the `decide-with-me` skill instead of arriving as a batch of `AskUserQuestion` calls. That skill lives in `rappdw/thinkkit`. A turn it ends with a question fires the same hook event as a finished turn, so it too read `idle`. The step build loop was still a gist that generates files into each repository.

The Claude Code facts below were read from its documentation on 2026-12-17. None was measured in a sandbox; steps 17 and 18 measure them in the pty rig first.

| # | Decision | Choice | Deciding reason |
|---|----------|--------|-----------------|
| 1 | Where `decide-with-me` comes from, and whether sandy turns it on | `rappdw/thinkkit` is the skill's only source. sandy fetches the one file from thinkkit's latest release at image build, keeps it current with a check like the agents' (rebuilding only when that file's content changes), and installs it in each Claude sandbox as `decide-with-me`. One config key turns it off. thinkkit keeps shipping it in its plugin as `thinkkit:decide-with-me`. | thinkkit has users who do not use sandy, so the skill stays there. A fetch at image build leaves no second copy to drift and nothing to download at launch. |
| 2 | Which `AskUserQuestion` calls are sent to the skill | Two `PreToolUse` hooks in the managed settings, registered only when the skill is present. A command hook blocks a call carrying two or more questions. A model-judged hook blocks a single question that is the operator's decision. Anything else passes. | A batch is the failure the skill exists to prevent, and a count finds it. The judged hook catches a single-question decision without slowing a plain clarification. |
| 3 | How the step build loop is packaged | An opt-in Claude Code plugin, `step-loop` (`rappdw/step-loop`, MIT), listed in the `sandy-plugins` marketplace. An init skill writes one settings file per repository, `STEP-LOOP.md`. sandy does not change. | The loop merges pull requests, so a repository adopts it deliberately. A fix ships as a plugin version instead of a gist revision and a patch per repository. |
| 4 | How a session waiting on the operator is reported | One change to the activity helper covers three waits. A pending `AskUserQuestion` reads `waiting` with detail `ask_user`. A plan approval reads `waiting` with detail `plan_approval`. A turn that ends after the agent ran the no-op command `sandy-await-input` reads `waiting` with detail `declared`. The design is recorded on #703; the skill and hooks are #705. | No hook event tells a turn that ended with a question from one that ended with "done", so the agent has to declare the wait. The command's name is generic: any skill or agent can use it. |
| 5 | synthkit | It stays in the image. | It brings the PDF rendering libraries the maintainer uses. |

Consequences:

- **Decision 1:** a change to the skill in thinkkit reaches every sandbox without a pull request here. It also makes images stale, so the next `--update-sessions` restarts running daemon sessions.
- **Decisions 1 and 4** meet only at the command name. thinkkit's copy checks once for `/etc/sandy-session.json`, and when that file exists it runs `sandy-await-input` as the last action of each turn that waits on the operator. An older copy without that line still works and reads `idle`.
- **Decision 2:** if the rig shows that the model-judged hook does not work from the managed settings, or judges badly, the step stops and asks. The fallback the maintainer named is "bounce once": block a single question the first time with the criteria, and allow the next attempt.
- **Decision 3:** each sandbox installs the plugin once (`/plugin install`). The maintainer reopened this decision the same day and kept it. A skill pack that loads the plugin from the image is recorded as a deferred idea in #706. The loop is for code workspaces. Extending it to specification work waits for real runs, and research work uses thinkkit's discovery skills.

Options considered and not taken:

- **1:**
  - a new small plugin enabled by default (still a second copy once thinkkit keeps its own, plus a fetch at launch);
  - enabling all of thinkkit by default (a dozen skill descriptions in every session);
  - the skill's text embedded in the `sandy` script and refreshed by a regen script (a copy to keep in step);
  - no default.
- **2:**
  - the batch rule alone, chosen first and then replaced the same day;
  - "bounce once" for single questions (every clarification takes two attempts);
  - blocking every `AskUserQuestion` call (loses the quick multiple-choice box).
- **3:**
  - a sandy skill pack, opt-in per workspace (#706, deferred);
  - a sandy default in every Claude sandbox;
  - keeping the gist.
- **4:**
  - reading the last message from the transcript in the `Stop` hook (a heuristic, wrong both ways);
  - a hidden marker in the message text (visible, and tied to the transcript format);
  - a dedicated MCP tool (the same behaviour, with a server to run).
- **5:**
  - announcing synthkit as deprecated now for removal in 3.0.0;
  - removing it in the next minor.
