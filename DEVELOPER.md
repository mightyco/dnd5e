# Developer Guide

This document covers rule management, code quality, and benchmarking for the D&D 2024 Combat Simulator.

## 📜 Rules Management for AI Agents

So that AI coding agents can check rules claims, we maintain a text-based reference of the D&D 2024 rules.

### Setup
1.  **Obtain PDFs**: Place your legally obtained D&D 2024 Core Rulebook PDFs into the `rules_reference/` directory.
    *   *Note*: This directory is `.gitignored` to prevent copyright infringement. Do not commit these files.
2.  **Extract Text**: Run the extraction script to convert PDFs to lightweight text files.
    ```bash
    ruby scripts/extract_rules.rb
    ```
    *   This requires the `pdf-reader` gem (`bundle install` or `gem install pdf-reader`).

### How it Works
*   [CLAUDE.md](CLAUDE.md) instructs agents to verify rules claims against `srd_reference/` and `rules_reference/`.
*   This ensures the AI uses the actual text of the rules rather than potentially hallucinated or outdated training data.

## 🛠 Code Quality & Linting

We adhere to a strict Ruby Style Guide enforced by **RuboCop**.

### Strict Enforcement
All contributors and AI assistants **MUST** strictly adhere to the project's [STYLE_GUIDE.md](STYLE_GUIDE.md). This guide captures complexity, naming, and formatting rules that ensure a clean and maintainable engine.

Key mandates from the guide include:
- **Frozen String Literals**: Mandatory in every Ruby file.
- **Complexity**: Hard limit of 10 lines per method and 100 lines per class.
- **Boolean Naming**: Methods returning booleans must end in `?`.
- **Testing**: Use predicate assertions (`assert_predicate`) instead of standard boolean checks.

### Running the Linter
You MUST run RuboCop before committing any code.

```bash
rubocop
```

To automatically fix safe offenses:

```bash
rubocop -A
```

## ✅ Continuous Integration

CI runs on a development machine, not on GitHub's runners:

```bash
scripts/local_ci.sh 12 13   # pull request numbers
```

Each PR's head commit gets a clean clone, `rake all` and `rake test:balance`, then a `local-ci` commit status. Logs are in `~/.local/state/local-ci/`. PRs from forks are refused, because their code would run with your credentials. `local-ci` is a required check on `main` (admins included), so changes reach `main` only through a PR.

It needs `gh` (logged in), rbenv with the version in `.ruby-version` (build with `rustc` installed for YJIT), Node.js 24, and a Chromium. On ARM Linux, `npx playwright install --with-deps chromium` provides one; elsewhere set `LOCAL_CI_CHROME` to a browser binary. The browser runs with `--no-sandbox` against the local app.

## 📊 Benchmarking

Running all examples exercises the core simulation loop and is the slowest part of the suite.

### Performance Testing
Use the `FAST_SIM=true` environment variable to skip the slowest examples:

```bash
FAST_SIM=true bundle exec rake all
```
