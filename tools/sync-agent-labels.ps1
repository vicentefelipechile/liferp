# ==========================================================================================================
# LifeRP / tools/sync-agent-labels.ps1
# Create or update the agent-dispatch labels on GitHub (requires `gh` authenticated). Run once per repo:
#   powershell -ExecutionPolicy Bypass -File tools/sync-agent-labels.ps1
# ==========================================================================================================

$ErrorActionPreference = "Stop"

$labels = @(
    @{ Name = "agent:opencode"; Color = "0E8A16"; Description = "Phase 1: OpenCode questions only (implement needs /opencode implementa)" }
    @{ Name = "agent:codex"; Color = "1D76DB"; Description = "Phase 1: Codex questions only via @codex comment" }
    @{ Name = "agent:grok"; Color = "D93F0B"; Description = "Phase 1: Grok questions-only automation" }
    @{ Name = "ai-approved"; Color = "7057FF"; Description = "Explicit approval: agents may implement (Grok phase 2)" }
    @{ Name = "ai-ready"; Color = "FBCA04"; Description = "Scoped and ready for any agent" }
    @{ Name = "ai-in-progress"; Color = "FBCA04"; Description = "An agent is working on this" }
    @{ Name = "ai-done"; Color = "0E8A16"; Description = "PR opened / task completed by an agent" }
)

foreach ($label in $labels) {
    & gh label create $label.Name --color $label.Color --description $label.Description --force
    if ($LASTEXITCODE -ne 0) { throw "Failed to sync label $($label.Name) (exit code $LASTEXITCODE). Is gh installed and authenticated?" }
}
