# =============================================================================
# bootstrap.ps1 — one command to set up (or repair) a developer machine.
#   pwsh ./tools/bootstrap.ps1          # install / update everything
#   pwsh ./tools/bootstrap.ps1 -Check   # only verify (same as tools/doctor.sh)
# Safe to run many times (idempotent). Works on Windows; Git Bash is required for the hooks.
# =============================================================================
param([switch]$Check)
$ErrorActionPreference = 'Stop'
Set-Location (git rev-parse --show-toplevel)

function Has($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }
function Step($m) { Write-Host "▶ $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "  ✔ $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  ⚠ $m" -ForegroundColor Yellow }

if ($Check) { bash ./tools/doctor.sh; exit $LASTEXITCODE }

$winget = Has winget
function Ensure($cmd, $wingetId, $hint) {
  if (Has $cmd) { Ok "$cmd found"; return }
  if ($winget -and $wingetId) {
    Step "Installing $cmd ($wingetId)"
    winget install --id $wingetId --exact --silent --accept-source-agreements --accept-package-agreements | Out-Null
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Has $cmd) { Ok "$cmd installed" } else { Warn "$cmd still not found (open a new terminal, or install manually: $hint)" }
  } else { Warn "$cmd missing — $hint" }
}

Step "Core tools"
Ensure git       'Git.Git'               'https://git-scm.com'
Ensure dotnet    'Microsoft.DotNet.SDK.10' 'https://dot.net'
Ensure node      'OpenJS.NodeJS.LTS'     'https://nodejs.org (version in .nvmrc)'
Ensure python    'Python.Python.3.12'    'https://python.org'
Ensure uv        'astral-sh.uv'          'https://docs.astral.sh/uv'
Ensure terraform 'Hashicorp.Terraform'   'https://developer.hashicorp.com/terraform/install (version in .terraform-version)'
Ensure tflint    'TerraformLinters.tflint' 'https://github.com/terraform-linters/tflint'
Ensure gitleaks  'Gitleaks.Gitleaks'     'https://github.com/gitleaks/gitleaks'
Ensure terraform-docs 'Terraform-docs.Terraform-docs' 'https://terraform-docs.io'

Step "Git hooks"
git config core.hooksPath .githooks
git update-index --chmod=+x (Get-ChildItem .githooks -File | ForEach-Object { ".githooks/$($_.Name)" }) 2>$null
git update-index --chmod=+x tools/pr-check.sh tools/doctor.sh tools/selftest.sh 2>$null
Ok "hooks active (.githooks)"

Step ".NET local tools (pinned in .config/dotnet-tools.json)"
if (-not (Test-Path .config/dotnet-tools.json)) { dotnet new tool-manifest | Out-Null }
$manifest = Get-Content .config/dotnet-tools.json -Raw
if ($manifest -notmatch 'dotnet-stryker') { dotnet tool install dotnet-stryker | Out-Null }
dotnet tool restore | Out-Null
Ok "dotnet tools restored"

Step "Node dev tools (pinned in package-lock.json)"
if (Has npm) {
  if (-not (Test-Path package-lock.json)) {
    npm install --save-dev --save-exact eslint @eslint/js globals prettier eslint-config-prettier cspell markdownlint-cli2 | Out-Null
  } else { npm ci --no-audit --no-fund | Out-Null }
  Ok "npm tools installed"
}

Step "Python dev tools"
if (Has uv) {
  uv tool install --upgrade sqlfluff | Out-Null
  uv tool install --upgrade diff-cover | Out-Null
  uv tool install --upgrade "graphifyy[sql,terraform]" | Out-Null   # double-y = official package
  Ok "sqlfluff, diff-cover, graphify installed (uv tools)"
} elseif (Has python) {
  python -m pip install --user -r requirements-dev.txt | Out-Null
  python -m pip freeze | Select-String -Pattern '^(sqlfluff|diff-cover)==' | Set-Content requirements-dev.lock
  Ok "python tools installed (pip)"
}

Step "AI context (token saver)"
if (Has graphify) {
  if (-not (Test-Path graphify-out/graph.json)) {
    graphify extract . --code-only | Out-Null      # local, offline, no API key
  } else { graphify update . | Out-Null }
  Ok "knowledge graph ready (graphify-out/)"
  Write-Host "    Register with your assistant once:  graphify vscode install   (VS Code Copilot Chat)"
  Write-Host "                                        graphify install --platform copilot   (Copilot CLI)"
}

Step "Verify"
bash ./tools/doctor.sh
