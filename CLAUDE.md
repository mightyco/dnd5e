# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A D&D 2024 combat simulator in Ruby 4.1 (YJIT on via the Rakefile and sim server; set RUBY_YJIT_ENABLE=1 for direct `ruby` runs), used to measure class balance and build trade-offs by simulation. A Sinatra API and a React UI sit on top of the engine.

## Commands

```bash
bundle install
bundle exec rake test                 # all Minitest tests (SimpleCov always on)
bundle exec ruby -Ilib -Itest test/path/to/file_test.rb              # one file
bundle exec ruby -Ilib -Itest test/path/to/file_test.rb -n /pattern/ # one test
bundle exec rake lint                 # RuboCop
bundle exec rake examples             # every examples/*.rb (slow; FAST_SIM=true skips the slowest)
bundle exec rake ci                   # test, coverage check, lint, UI E2E, examples
bundle exec rake test:balance         # balance expectations over data/simulations/presets
bundle exec rake rules:build          # regenerate data/rules_cache.json from srd_reference/
bundle exec rake start | stop | status  # API + built UI on http://localhost:4567

npm test --prefix ui                  # Vitest
npm run lint --prefix ui
npm run build --prefix ui             # ui/dist, which the server serves
```

- While iterating, `rake test` and `rake lint` are enough. `rake ci` must pass before a final commit or push.
- The merge gate is `scripts/local_ci.sh PR_NUMBER...`, which runs CI on this machine and posts a `local-ci` status on the PR. `local-ci` is a required check on `main`, so direct pushes are rejected: go through a PR. The GitHub Actions workflow is manual-only (`gh workflow run ci.yml --ref BRANCH`).
- Coverage must stay at or above 90% and must not drop more than 0.5 points below `.coverage_baseline`.
- `rake ui:e2e` (part of `rake ci`) runs `scripts/verify_e2e_flow.js`, which needs Puppeteer (`npm ci` at the root).
- Simulation loops can hang, so run ad-hoc scripts under `timeout`.

## Architecture

**Engine (`lib/dnd5e/core`)**
- `Combat` runs rounds through `TurnManager`, holds positions in `TacticalGrid`, and raises `CombatTimeoutError` at `max_rounds`. `TeamCombat` (exactly two teams) overrides targeting and end conditions, so a change to base `Combat` behavior may not reach it.
- A combatant's decisions live in its `strategy` (`strategies/`). The class strategies build on shared helpers and `SimpleStrategy` logic, so check them all when changing base behavior.
- Feats and class or subclass abilities are `Feature` subclasses (`features/`) called by `FeatureManager` hooks. A new hook needs a no-op default on `Feature`, because the manager `send`s it to every feature.
- `Combat` publishes events (`:combat_start`, `:turn_start`, `:attack_resolved`, `:move_resolved`, `:combat_end`, ...). Result handlers observe them; logging and statistics belong there.

**Construction (`lib/dnd5e/builders`)**: `CharacterBuilder` and `MonsterBuilder`, with per-class logic in `class_logic/`. Feats, weapons and subclasses are looked up through registries in `core/`.

**Simulation (`lib/dnd5e/simulation`)**: `Runner` repeats a `Scenario`, deep-copying each statblock per battle. Strategy and feature objects are **shared across iterations**, so state stored on them leaks from one battle into the next. From 50 battles up it forks one worker per core (`DND5E_WORKERS=1` for serial, e.g. when debugging) if the handler implements `reset_tally`, `export_tally` and `merge_tally`; anything else a handler or observer records in a worker is lost.

**API and UI**
- `scripts/sim_server.rb` turns a JSON preset into scenarios (`VariableExpander` handles parameter sweeps), runs them, and returns `JSONCombatResultHandler` output. `PayloadRunner` does the work, and `MemberFactory` holds the class and monster lists, so a new class or monster needs changes there too.
- `site/` runs the simulator as an app on a shared website: a small Node server that starts `scripts/site_engine.rb` for each run, with limits (`RunLimits`, `site/server/app.ts`). Test it with `npm test --prefix site`, build its page with `npm run build:site --prefix ui`. Host names and paths belong in `site/deploy/site.env`, which git ignores, never in tracked files.
- `ui/` (Vite + React) is the app the server serves. `docs/portal/` is a separate Docusaurus site (port 3000) that renders the ADRs and specs and has its own copy of the simulation components.

## Conventions

- RuboCop defaults apply (10-line methods, 100-line classes, ABC 17, 120 columns); see `STYLE_GUIDE.md`. Get behavior green first, then refactor. Ask before adding a `rubocop:disable`.
- Reproduce a bug with a test or script before fixing it. A backend change that affects the UI also needs the E2E check.
- Simulation output has to be auditable: log rolls and resolution logic with full metadata, and when a change alters mechanics, explain its effect on combat math (ADRs and design docs included).
- Verify rules claims against `srd_reference/` (and `rules_reference/`, a gitignored local directory that may be absent). The 2024 rules in those files win over memory; say so when a rule is not there.
- Commits follow Conventional Commits (`.githooks/commit-msg-template`).

## Architecture Context

This project uses the [SDD plugin](https://github.com/joestump/claude-plugin-sdd) for architecture governance. Its skills need [qmd](https://github.com/tobi/qmd); if the repo is not indexed, run `/sdd:index`.

- Architecture Decision Records are in `docs/adrs/`
- Specifications are in `docs/openspec/specs/`

Code governed by an ADR or spec carries a comment naming it:

```ruby
# Governing: ADR-0003 (automated balance governance), SPEC-XXXX REQ "Requirement Name"
```

### SDD Configuration

#### Tracker
- **Type**: github
- **Owner**: mightyco
- **Repo**: dnd5e

#### Branch Conventions
- **Enabled**: true
- **Prefix**: feature
- **Epic Prefix**: epic
- **Slug Max Length**: 50

#### PR Conventions
- **Enabled**: true
- **Close Keyword**: Closes
- **Ref Keyword**: Part of
- **Include Spec Reference**: true
