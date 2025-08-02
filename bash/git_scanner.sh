#!/bin/bash

# Git Repository Status Scanner (Bash Version)
# Usage: ./git_scanner.sh [directory] [output_file]

REPOS_DIR="${1:-.}"
OUTPUT_FILE="${2:-git_status_report.txt}"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

echo "Scanning Git repositories in: $REPOS_DIR"
echo "Output file: $OUTPUT_FILE"

# Initialize counters
TOTAL_REPOS=0
REPOS_WITH_CHANGES=0
REPOS_WITH_UNPUSHED=0

# Start report
cat > "$OUTPUT_FILE" << EOF
================================================================================
GIT REPOSITORY STATUS REPORT
================================================================================
Generated: $TIMESTAMP
Scanned Directory: $REPOS_DIR

EOF

# Temporary files for collecting data
TEMP_SUMMARY=$(mktemp)
TEMP_DETAILS=$(mktemp)
TEMP_ACTIONS=$(mktemp)

# Scan each directory
for dir in "$REPOS_DIR"/*; do
    if [ -d "$dir" ] && [ -d "$dir/.git" ]; then
        REPO_NAME=$(basename "$dir")
        echo "Scanning: $REPO_NAME"
        
        ((TOTAL_REPOS++))
        
        cd "$dir" || continue
        
        # Get current branch
        CURRENT_BRANCH=$(git branch --show-current 2>/dev/null)
        
        # Check for uncommitted changes
        UNCOMMITTED=$(git status --porcelain 2>/dev/null)
        
        # Check for unpushed commits
        UNPUSHED=""
        if [ -n "$CURRENT_BRANCH" ]; then
            # Try to get unpushed commits
            REMOTE_BRANCH="origin/$CURRENT_BRANCH"
            if git rev-parse --verify "$REMOTE_BRANCH" >/dev/null 2>&1; then
                UNPUSHED=$(git log "$REMOTE_BRANCH..HEAD" --oneline 2>/dev/null)
            else
                # Check if we have any commits at all
                if git log --oneline >/dev/null 2>&1; then
                    UNPUSHED="All commits (remote branch doesn't exist)"
                fi
            fi
        fi
        
        # Update counters
        HAS_CHANGES=false
        HAS_UNPUSHED=false
        
        if [ -n "$UNCOMMITTED" ]; then
            ((REPOS_WITH_CHANGES++))
            HAS_CHANGES=true
        fi
        
        if [ -n "$UNPUSHED" ]; then
            ((REPOS_WITH_UNPUSHED++))
            HAS_UNPUSHED=true
        fi
        
        # Add to summary if needs attention
        if [ "$HAS_CHANGES" = true ] || [ "$HAS_UNPUSHED" = true ]; then
            STATUS_ITEMS=""
            [ "$HAS_CHANGES" = true ] && STATUS_ITEMS="uncommitted changes"
            [ "$HAS_UNPUSHED" = true ] && [ -n "$STATUS_ITEMS" ] && STATUS_ITEMS="$STATUS_ITEMS, "
            [ "$HAS_UNPUSHED" = true ] && STATUS_ITEMS="${STATUS_ITEMS}unpushed commits"
            echo "  • $REPO_NAME: $STATUS_ITEMS" >> "$TEMP_SUMMARY"
        fi
        
        # Add detailed information
        cat >> "$TEMP_DETAILS" << EOF

📁 $REPO_NAME
   Path: $dir
   Branch: ${CURRENT_BRANCH:-Unknown}
   Remote: $(git remote get-url origin 2>/dev/null || echo "None configured")
EOF
        
        if [ -n "$UNCOMMITTED" ]; then
            echo "   📝 Uncommitted Changes:" >> "$TEMP_DETAILS"
            echo "$UNCOMMITTED" | while IFS= read -r line; do
                echo "     $line" >> "$TEMP_DETAILS"
            done
        fi
        
        if [ -n "$UNPUSHED" ]; then
            echo "   ⬆️  Unpushed Commits:" >> "$TEMP_DETAILS"
            echo "$UNPUSHED" | while IFS= read -r line; do
                echo "     $line" >> "$TEMP_DETAILS"
            done
        fi
        
        if [ "$HAS_CHANGES" = false ] && [ "$HAS_UNPUSHED" = false ]; then
            echo "   ✓ Repository is clean and up to date" >> "$TEMP_DETAILS"
        fi
        
        echo "   ------------------------------------------------------------" >> "$TEMP_DETAILS"
        
        # Add action items
        if [ "$HAS_CHANGES" = true ] || [ "$HAS_UNPUSHED" = true ]; then
            cat >> "$TEMP_ACTIONS" << EOF

$REPO_NAME:
   cd "$dir"
EOF
            
            if [ "$HAS_CHANGES" = true ]; then
                cat >> "$TEMP_ACTIONS" << EOF
   git add -A
   git commit -m "Your commit message"
EOF
            fi
            
            if [ "$HAS_UNPUSHED" = true ]; then
                echo "   git push origin ${CURRENT_BRANCH:-main}" >> "$TEMP_ACTIONS"
            fi
        fi
        
        cd - >/dev/null || exit
    fi
done

# Complete the report
cat >> "$OUTPUT_FILE" << EOF
Total Repositories: $TOTAL_REPOS
Repositories with Changes: $REPOS_WITH_CHANGES
Repositories with Unpushed Commits: $REPOS_WITH_UNPUSHED

SUMMARY
----------------------------------------
EOF

if [ -s "$TEMP_SUMMARY" ]; then
    echo "Repositories needing attention:" >> "$OUTPUT_FILE"
    cat "$TEMP_SUMMARY" >> "$OUTPUT_FILE"
else
    echo "✓ All repositories are up to date!" >> "$OUTPUT_FILE"
fi

cat >> "$OUTPUT_FILE" << EOF

DETAILED REPOSITORY STATUS
----------------------------------------
EOF

cat "$TEMP_DETAILS" >> "$OUTPUT_FILE"

cat >> "$OUTPUT_FILE" << EOF

RECOMMENDED ACTIONS
----------------------------------------
EOF

if [ -s "$TEMP_ACTIONS" ]; then
    cat "$TEMP_ACTIONS" >> "$OUTPUT_FILE"
else
    echo "No actions needed - all repositories are up to date!" >> "$OUTPUT_FILE"
fi

# Cleanup
rm -f "$TEMP_SUMMARY" "$TEMP_DETAILS" "$TEMP_ACTIONS"

echo "Report generated: $OUTPUT_FILE"
echo "Repositories scanned: $TOTAL_REPOS"
echo "Repositories with changes: $REPOS_WITH_CHANGES"
echo "Repositories with unpushed commits: $REPOS_WITH_UNPUSHED"
