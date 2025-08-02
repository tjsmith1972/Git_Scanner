# git_scanner_robust.ps1
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [string]$ReposDirectory = ".",
    
    [Parameter(Position=1)]
    [string]$OutputFile = "git_status_report.txt"
)

# Function to safely execute git commands
function Invoke-GitCommand {
    param(
        [string]$Command,
        [string]$WorkingDirectory
    )
    
    try {
        $originalLocation = Get-Location
        Set-Location $WorkingDirectory
        
        $result = Invoke-Expression $Command 2>$null
        $exitCode = $LASTEXITCODE
        
        return @{
            Success = ($exitCode -eq 0)
            Output = $result
            ExitCode = $exitCode
        }
    }
    catch {
        return @{
            Success = $false
            Output = $null
            ExitCode = -1
            Error = $_.Exception.Message
        }
    }
    finally {
        Set-Location $originalLocation
    }
}

# Validate input directory
if (-not (Test-Path $ReposDirectory)) {
    Write-Error "Directory not found: $ReposDirectory"
    exit 1
}

$ReposPath = Resolve-Path $ReposDirectory
$Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

Write-Host "Scanning Git repositories in: $ReposPath" -ForegroundColor Green
Write-Host "Output file: $OutputFile" -ForegroundColor Green

# Initialize counters
$TotalRepos = 0
$ReposWithChanges = 0
$ReposWithUnpushed = 0
$ReportSections = @{
    Summary = @()
    Details = @()
    Actions = @()
}

# Get all directories that contain .git folder
$GitRepos = Get-ChildItem -Path $ReposPath -Directory | Where-Object { 
    Test-Path (Join-Path $_.FullName ".git") 
}

if ($GitRepos.Count -eq 0) {
    Write-Warning "No Git repositories found in $ReposPath"
    exit 0
}

foreach ($Repo in $GitRepos) {
    $RepoPath = $Repo.FullName
    $RepoName = $Repo.Name
    
    Write-Host "Scanning: $RepoName" -ForegroundColor Yellow
    $TotalRepos++
    
    # Get current branch
    $branchResult = Invoke-GitCommand -Command "git branch --show-current" -WorkingDirectory $RepoPath
    $CurrentBranch = if ($branchResult.Success) { $branchResult.Output } else { "Unknown" }
    
    # Get repository status
    $statusResult = Invoke-GitCommand -Command "git status --porcelain" -WorkingDirectory $RepoPath
    $HasChanges = $statusResult.Success -and $statusResult.Output
    
    # Get remote URL
    $remoteResult = Invoke-GitCommand -Command "git remote get-url origin" -WorkingDirectory $RepoPath
    $RemoteUrl = if ($remoteResult.Success) { $remoteResult.Output } else { "None configured" }
    
    # Check for unpushed commits
    $HasUnpushed = $false
    $UnpushedCommits = ""
    
    if ($CurrentBranch -and $CurrentBranch -ne "Unknown") {
        $RemoteBranch = "origin/$CurrentBranch"
        
        # Check if remote branch exists
        $remoteBranchCheck = Invoke-GitCommand -Command "git rev-parse --verify $RemoteBranch" -WorkingDirectory $RepoPath
        
        if ($remoteBranchCheck.Success) {
            # Get unpushed commits
            $unpushedResult = Invoke-GitCommand -Command "git log $RemoteBranch..HEAD --oneline" -WorkingDirectory $RepoPath
            if ($unpushedResult.Success -and $unpushedResult.Output) {
                $HasUnpushed = $true
                $UnpushedCommits = $unpushedResult.Output
            }
        } else {
            # Remote branch doesn't exist, check if we have any commits
            $commitsResult = Invoke-GitCommand -Command "git log --oneline" -WorkingDirectory $RepoPath
            if ($commitsResult.Success -and $commitsResult.Output) {
                $HasUnpushed = $true
                $UnpushedCommits = "All commits (remote branch doesn't exist)"
            }
        }
    }
    
    # Update counters
    if ($HasChanges) { $ReposWithChanges++ }
    if ($HasUnpushed) { $ReposWithUnpushed++ }
    
    # Build summary
    if ($HasChanges -or $HasUnpushed) {
        $StatusItems = @()
        if ($HasChanges) { $StatusItems += "uncommitted changes" }
        if ($HasUnpushed) { $StatusItems += "unpushed commits" }
        $ReportSections.Summary += "  * $RepoName`: $($StatusItems -join ', ')"
    }
    
    # Build detailed section
    $DetailInfo = @"

[REPOSITORY] $RepoName
   Path: $RepoPath
   Branch: $CurrentBranch
   Remote: $RemoteUrl
"@
    
    if ($HasChanges) {
        $DetailInfo += "`n   [UNCOMMITTED CHANGES]:"
        $statusResult.Output -split "`r?`n" | ForEach-Object {
            if ($_.Trim()) { $DetailInfo += "`n     $_" }
        }
    }
    
    if ($HasUnpushed) {
        $DetailInfo += "`n   [UNPUSHED COMMITS]:"
        if ($UnpushedCommits -match "All commits") {
            $DetailInfo += "`n     $UnpushedCommits"
        } else {
            $UnpushedCommits -split "`r?`n" | ForEach-Object {
                if ($_.Trim()) { $DetailInfo += "`n     $_" }
            }
        }
    }
    
    if (-not $HasChanges -and -not $HasUnpushed) {
        $DetailInfo += "`n   [STATUS] Clean and up to date"
    }
    
    $DetailInfo += "`n   " + ("-" * 60)
    $ReportSections.Details += $DetailInfo
    
    # Build actions section
    if ($HasChanges -or $HasUnpushed) {
        $ActionInfo = "`n$RepoName`:"
        $ActionInfo += "`n   cd `"$RepoPath`""
        
        if ($HasChanges) {
            $ActionInfo += "`n   git add -A"
            $ActionInfo += "`n   git commit -m `"Your commit message`""
        }
        
        if ($HasUnpushed) {
            $BranchToPush = if ($CurrentBranch -and $CurrentBranch -ne "Unknown") { $CurrentBranch } else { "main" }
            $ActionInfo += "`n   git push origin $BranchToPush"
        }
        
        $ReportSections.Actions += $ActionInfo
    }
}

# Generate the report
$ReportContent = @"
================================================================================
GIT REPOSITORY STATUS REPORT
================================================================================
Generated: $Timestamp
Scanned Directory: $ReposPath
Total Repositories: $TotalRepos
Repositories with Changes: $ReposWithChanges
Repositories with Unpushed Commits: $ReposWithUnpushed

SUMMARY
----------------------------------------
"@

if ($ReportSections.Summary.Count -gt 0) {
    $ReportContent += "`nRepositories needing attention:`n"
    $ReportContent += ($ReportSections.Summary -join "`n")
} else {
    $ReportContent += "`n[OK] All repositories are up to date!"
}

$ReportContent += "`n`nDETAILED REPOSITORY STATUS`n"
$ReportContent += ("-" * 40)
$ReportContent += ($ReportSections.Details -join "")

$ReportContent += "`n`nRECOMMENDED ACTIONS`n"
$ReportContent += ("-" * 40)

if ($ReportSections.Actions.Count -gt 0) {
    $ReportContent += ($ReportSections.Actions -join "")
} else {
    $ReportContent += "`nNo actions needed - all repositories are up to date!"
}

# Write the report
try {
    $ReportContent | Out-File -FilePath $OutputFile -Encoding UTF8 -Force
    Write-Host "`nReport generated successfully: $OutputFile" -ForegroundColor Green
}
catch {
    Write-Error "Failed to write report: $($_.Exception.Message)"
    exit 1
}

# Display summary
Write-Host "`nSCAN COMPLETE" -ForegroundColor Green
Write-Host "Repositories scanned: $TotalRepos" -ForegroundColor Cyan
Write-Host "Repositories with changes: $ReposWithChanges" -ForegroundColor $(if ($ReposWithChanges -gt 0) { "Yellow" } else { "Green" })
Write-Host "Repositories with unpushed commits: $ReposWithUnpushed" -ForegroundColor $(if ($ReposWithUnpushed -gt 0) { "Yellow" } else { "Green" })
