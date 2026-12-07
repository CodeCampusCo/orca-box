# Notice

This skill adapts parts of [mobile-agent-testers](https://github.com/pierridotite/mobile-agent-testers), read at commit `67d5d60fd38543943592c2d45bb9b15c45afb416`, under the MIT license in `LICENSE`.

| Here | Upstream | Change |
|---|---|---|
| `SKILL.md` | `AGENT_BRIEF.md`, `scripts/android/run_agent.sh` | Android parts only; emulator lifecycle, device claim and report fields added |
| `personas.json` | `personas.json` | the 10 Android entries, text unchanged |
| `apply_persona.sh` | `scripts/android/run_agent.sh` | the adb persona settings only; resets fields a persona leaves out |
| `scripts/screen.py` | `scripts/android/screen.py` | adb lookup, imports from its own folder, density memo in the output folder; action log removed |
| `scripts/type.py` | `scripts/android/type.py` | adb lookup, says when it stripped text; action log removed |
| `scripts/a11y.py` | `scripts/a11y.py` | none |
| `scripts/color_filter.py` | `scripts/color_filter.py` | none |
| `LICENSE` | `LICENSE` | none |

Upstream's `NOTICE`:

```text
mobile-agent-testers
Copyright (c) 2026 Pierre Raffalli
https://github.com/pierridotite/mobile-agent-testers

Released under the MIT license (see LICENSE). If you copy or redistribute the
code, keep the copyright notice and the license text.

If you use it in a product, a paper or a talk, a link to the repository is
appreciated. CITATION.cff gives the reference.
```
