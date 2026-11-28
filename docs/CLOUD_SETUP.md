# Lucru de pe telefon: Claude Code web / aplicația Claude

## O singură dată
1. Pe claude.ai/code (sau în aplicația Claude → Code), conectezi GitHub-ul și alegi repo-ul `Budget_Tracker_App`.
2. Creezi un **environment** pentru proiect și setezi **Setup script** la scriptul de mai jos (opțional, dar recomandat). El instalează Swift pe mașina cloud (Ubuntu), ca agenții să poată rula `swift test` pe BudgetCore înainte de PR. Fără el, testele rulează doar în CI.

```bash
#!/bin/bash
# Instalează Swift 6.1 pentru Ubuntu 24.04 în /opt/swift (folosit de .claude/hooks/session-start.mjs)
set -e
if [ ! -x /opt/swift/usr/bin/swift ]; then
  apt-get update -qq && apt-get install -y -qq libcurl4-openssl-dev libxml2-dev libncurses-dev libedit2 libsqlite3-0 >/dev/null || true
  V=6.1.2
  URL="https://download.swift.org/swift-${V}-release/ubuntu2404/swift-${V}-RELEASE/swift-${V}-RELEASE-ubuntu24.04.tar.gz"
  mkdir -p /opt/swift && curl -fsSL "$URL" | tar -xz -C /opt/swift --strip-components=1 || echo "Swift nu s-a instalat (rețea?) — testele vor rula doar în CI"
fi
exit 0
```

Dacă domeniul `download.swift.org` e blocat de politica de rețea a environment-ului, adaugă-l la domeniile permise sau renunță la script. CI-ul rulează oricum testele.

## Zi de zi
- Deschizi o sesiune pe repo. Sesiunea pornește automat ca **orchestrator** (`.claude/settings.json`) și îți spune unde suntem în roadmap.
- Scrii ce vrei, de exemplu:
  - „continuă cu următorul task”;
  - „vreau ca graficul lunar să arate și media”;
  - „fă un release”.
- Orchestratorul lucrează pe un branch, deschide PR-ul și așteaptă CI-ul. Te întreabă doar la decizii importante.
- Update pe telefon: SideStore → My Apps → Update (vezi `docs/RELEASE.md`).
