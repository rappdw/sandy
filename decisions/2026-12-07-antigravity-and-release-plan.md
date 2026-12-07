# Decisions: the Antigravity agent and the 2.12.1 / 2.13.0 release plan (2026-12-07)

Decided by the maintainer on 2026-12-07, for the build loop's plan (decision rows D8 to D13, and D5's version bumps).

**Background.** Google is replacing Gemini CLI with Antigravity CLI (`agy`). The `gemini` agent was deprecated in 2.10.0 for removal in 3.0.0 (`decisions/2026-11-20-deprecation-in-a-minor.md`). Its replacement is #611 (umbrella #610). The plan also carries six fixes (#614, #512, #528, #616, #637, #618) that are unrelated to agy.

The agy facts below come from Google's docs and a run of the 1.5.13 binary with no credentials. The ones still unconfirmed are listed under decision 5.

| # | Decision | Choice | Deciding reason |
|---|----------|--------|-----------------|
| 1 | Releases and version bumps | Two releases. The fixes ship as **2.12.1**. The maintainer then bumps the tree to `2.13.0-dev`, and the Antigravity work ships as **2.13.0**: its config keys and schema entries carry `since` 2.13.0, and the `all` deprecation row reads `2.13.0 (removal: 3.0.0)`. Build-loop steps never change `SANDY_VERSION`; the maintainer does the bumps. | The macOS path-gate fix (#637) and the real `--dry-run` fix (#614) should not wait on a new agent. §138 rejects a *since* cell newer than the tree's version, so the bump has to come before the `all` row. |
| 2 | Name and keys | The agent is `antigravity` (binary `agy`). Its keys are `ANTIGRAVITY_MODEL` and `SANDY_ANTIGRAVITY_AUTH`. It does not join `all` (#635), and there is no `agy` alias for now. | From day one the name is a contract in the pane identity, the session marker and `--print-state`. `AGY_*` is Google's own variable prefix (`AGY_ADC_AUTH`, `AGY_CLI_DISABLE_AUTO_UPDATE`), and an `AGY_MODEL` key would sit in it. An alias can be added later in a minor. |
| 3 | Home layout | Antigravity has its own whole home, `$SANDBOX_DIR/antigravity/`, mounted at `~/.gemini`. A combo of `gemini` and `antigravity` is refused, with an error saying they share `~/.gemini` and should run in separate sessions. Combos with any other agent are unaffected. | agy keeps its state under `~/.gemini`, inside Gemini CLI's home. Sub-path mounts would nest into `$SANDBOX_DIR/gemini/`, depend on an unconfirmed list of paths, and lose anything else agy writes. The whole-home layout needs no migration at 3.0.0, when old `gemini/` homes are ignored (#613). |
| 4 | Credentials | Under `auto`: the sandbox's own login (`sandy --login antigravity`), then `GEMINI_API_KEY`, then Google Cloud ADC. Exactly one is used. `SANDY_ANTIGRAVITY_AUTH=auto\|oauth\|api_key\|adc` forces one. `api_key` also writes `"modelProvider": "gemini"` into agy's settings; `adc` mounts the ADC file read-only and sets `AGY_ADC_AUTH=true`. The key is gated by value, as an ordered tier like `SANDY_CODEX_AUTH`. With no credential, an interactive launch starts and a daemon or headless launch refuses. | A `GEMINI_API_KEY` exported for some other tool must not silently move a subscriber's billing onto the API. A host sign-in sits in the OS keyring and cannot be forwarded, so the login has to be made inside the sandbox. |
| 5 | Real-host testing | A spike on a Docker host with a real Google login, run while the fixes are built and before the first agy build step. Its findings go into the plans of the agy steps. The build loop still proves those steps against stubs, and a real-login acceptance run comes before release. | Six unknowns sit under every agy step: the release manifest and checksum, where a login is stored with no keyring, whether `agy -p` prints when stdout is not a terminal, whether the selected mode wins over a login file in the home, what agy does with no credential, and whether `--settings` exists along with what else it writes under `~/.gemini`. Learning them during the fixes costs no loop time; learning them at the end means redoing verified work. |

A consequence of decision 3: the two agents never run in one session, so they never share `GEMINI_API_KEY` there, and no rule for sharing it is needed.

Options considered and not taken:

- **1:** a single 2.13.0 release holding everything. The fixes would wait on agy.
- **2:** `agy` with keys `AGY_MODEL` and `SANDY_AGY_AUTH` (inside Google's prefix); `antigravity` with an `agy` alias from the start (extra surface while the `all` alias is being retired for that same cost).
- **3:**
  - mount only agy's two known sub-paths (nests into Gemini's home in a combo);
  - one shared `~/.gemini` home (each agent sees the other's login, and 3.0.0 would orphan agy's state);
  - agy's own home with Gemini's files mounted one by one over it (the most code, for an agent leaving in 3.0.0).
- **4:**
  - Gemini CLI's order, API key first (a stray key overrides a subscription by default);
  - no precedence, refusing whenever more than one credential is present (most users with both would need a setting, and daemon launches would fail until they set it).
- **5:** stubs only, until the acceptance run at the end; a pause in the loop before the credential step (pinning would already be built by then).
