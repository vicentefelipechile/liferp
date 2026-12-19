# ==========================================================================================================
# LifeRP / tools/sync-agent-labels.ps1
# Create or update the agent-dispatch labels on GitHub (requires `gh` authenticated). Run once per repo:
#   powershell -ExecutionPolicy Bypass -File tools/sync-agent-labels.ps1
# ==========================================================================================================

$ErrorActionPreference = "Stop"

$labels = @(
    @{ Name = "agent:opencode"; Color = "0E8A16"; Description = "Dispatch to OpenCode (label or /opencode comment)" }
    @{ Name = "agent:codex"; Color = "1D76DB"; Description = "Dispatch to Codex / ChatGPT" }
    @{ Name = "agent:grok"; Color = "D93F0B"; Description = "Dispatch to Grok Build automation" }
    @{ Name = "ai-ready"; Color = "FBCA04"; Description = "Scoped and ready for any agent" }
    @{ Name = "ai-in-progress"; Color = "FBCA04"; Description = "An agent is working on this" }
    @{ Name = "ai-done"; Color = "0E8A16"; Description = "PR opened / task completed by an agent" }
)

foreach ($label in $labels) {
    & gh label create $label.Name --color $label.Color --description $label.Description --force
    if ($LASTEXITCODE -ne 0) { throw "Failed to sync label $($label.Name) (exit code $LASTEXITCODE). Is gh installed and authenticated?" }
}
