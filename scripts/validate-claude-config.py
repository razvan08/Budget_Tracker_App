#!/usr/bin/env python3
"""Validează configurația .claude/: frontmatter YAML al agenților și skill-urilor, referințe între ele,
settings.json. Rulează în CI (job guards) și local: python scripts/validate-claude-config.py"""
import json
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("PyYAML lipsește (pip install pyyaml)")
    sys.exit(1)

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parent.parent
CLAUDE = ROOT / ".claude"
MODELS = {"opus", "sonnet", "haiku", "fable", "inherit"}
errors = []


def frontmatter(path):
    text = path.read_text(encoding="utf-8")
    if not text.startswith("---\n"):
        errors.append(f"{path}: lipsește frontmatter")
        return {}, text
    _, fm, body = text.split("---\n", 2)
    try:
        return yaml.safe_load(fm) or {}, body
    except yaml.YAMLError as e:
        errors.append(f"{path}: YAML invalid: {e}")
        return {}, body


skills = {}
for skill_md in sorted((CLAUDE / "skills").glob("*/SKILL.md")):
    meta, _ = frontmatter(skill_md)
    name = meta.get("name", skill_md.parent.name)
    if not meta.get("description"):
        errors.append(f"{skill_md}: lipsește description")
    skills[name] = skill_md

agents = {}
for agent_md in sorted((CLAUDE / "agents").glob("*.md")):
    meta, body = frontmatter(agent_md)
    name = meta.get("name")
    agents[name] = agent_md
    for field in ("name", "description", "model"):
        if not meta.get(field):
            errors.append(f"{agent_md}: lipsește {field}")
    if meta.get("model") and meta["model"] not in MODELS:
        errors.append(f"{agent_md}: model necunoscut {meta['model']}")
    if name and agent_md.stem != name:
        errors.append(f"{agent_md}: numele fișierului diferă de name={name}")
    for s in meta.get("skills") or []:
        if s not in skills:
            errors.append(f"{agent_md}: skill inexistent '{s}'")
    if name != "orchestrator" and "## Raport" not in body:
        errors.append(f"{agent_md}: lipsește contractul de raport")

settings = json.loads((CLAUDE / "settings.json").read_text(encoding="utf-8"))
if settings.get("agent") and settings["agent"] not in agents:
    errors.append(f"settings.json: agent '{settings['agent']}' inexistent")

if errors:
    print("Configurație .claude invalidă:\n - " + "\n - ".join(errors))
    sys.exit(1)
print(f"OK: {len(agents)} agenți, {len(skills)} skill-uri.")
