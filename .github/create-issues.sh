#!/bin/bash
# 1000Fans GitHub Issues Creator
# This script creates parent issues for each phase and child issues linked to them
# Run: ./create-issues.sh [--dry-run]

set -e

REPO="aeschylus/1000Fans"
DRY_RUN=false
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISSUES_FILE="$SCRIPT_DIR/ISSUES.json"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Parse arguments
while [[ "$#" -gt 0 ]]; do
    case $1 in
        --dry-run) DRY_RUN=true ;;
        *) echo "Unknown parameter: $1"; exit 1 ;;
    esac
    shift
done

# Check dependencies
if ! command -v gh &> /dev/null; then
    echo -e "${RED}Error: gh CLI is not installed${NC}"
    echo "Install it: https://cli.github.com/"
    exit 1
fi

if ! command -v jq &> /dev/null; then
    echo -e "${RED}Error: jq is not installed${NC}"
    echo "Install it: sudo apt install jq"
    exit 1
fi

# Check auth
if ! gh auth status &> /dev/null; then
    echo -e "${RED}Error: Not authenticated with GitHub${NC}"
    echo "Run: gh auth login"
    exit 1
fi

echo -e "${BLUE}=== 1000Fans Issue Creator ===${NC}"
echo -e "Repository: ${GREEN}$REPO${NC}"
echo -e "Dry run: ${YELLOW}$DRY_RUN${NC}"
echo ""

# Read phases
PHASES=$(jq -c '.phases[]' "$ISSUES_FILE")

# Track created issue numbers
declare -A PARENT_ISSUES

# Create parent issues first
echo -e "${BLUE}Creating parent issues (epics)...${NC}"
echo ""

while IFS= read -r phase; do
    PHASE_NUM=$(echo "$phase" | jq -r '.number')
    TITLE=$(echo "$phase" | jq -r '.title')
    DESC=$(echo "$phase" | jq -r '.description')
    LABELS=$(echo "$phase" | jq -r '.labels | join(",")')

    # Build the parent issue body
    CHILD_COUNT=$(echo "$phase" | jq '.children | length')
    BODY="## Overview
$DESC

## Child Issues
This epic contains $CHILD_COUNT tasks. Child issues will be linked below once created.

## Progress
- [ ] All child issues completed

---
*This is an epic/parent issue for Phase $PHASE_NUM of the 1000Fans buildout.*"

    echo -e "${GREEN}Phase $PHASE_NUM:${NC} $TITLE"

    if [ "$DRY_RUN" = true ]; then
        echo "  [DRY RUN] Would create issue with labels: $LABELS"
        PARENT_ISSUES[$PHASE_NUM]="DRY-$PHASE_NUM"
    else
        ISSUE_URL=$(gh issue create \
            --repo "$REPO" \
            --title "$TITLE" \
            --body "$BODY" \
            --label "$LABELS" 2>&1)

        ISSUE_NUM=$(echo "$ISSUE_URL" | grep -oP 'issues/\K\d+' || echo "")
        PARENT_ISSUES[$PHASE_NUM]=$ISSUE_NUM
        echo -e "  Created: ${BLUE}$ISSUE_URL${NC}"

        # Rate limit protection
        sleep 1
    fi
done <<< "$PHASES"

echo ""
echo -e "${BLUE}Creating child issues...${NC}"
echo ""

# Create child issues
while IFS= read -r phase; do
    PHASE_NUM=$(echo "$phase" | jq -r '.number')
    PHASE_TITLE=$(echo "$phase" | jq -r '.title')
    PARENT_NUM=${PARENT_ISSUES[$PHASE_NUM]}

    echo -e "${YELLOW}$PHASE_TITLE${NC}"

    CHILDREN=$(echo "$phase" | jq -c '.children[]')

    while IFS= read -r child; do
        CHILD_TITLE=$(echo "$child" | jq -r '.title')
        CHILD_BODY=$(echo "$child" | jq -r '.body')
        CHILD_LABELS=$(echo "$child" | jq -r '.labels | join(",")')

        # Add parent reference to body
        if [ "$DRY_RUN" = false ] && [ -n "$PARENT_NUM" ]; then
            CHILD_BODY="$CHILD_BODY

---
**Parent Epic:** #$PARENT_NUM"
        fi

        echo -e "  - $CHILD_TITLE"

        if [ "$DRY_RUN" = true ]; then
            echo "    [DRY RUN] Would create with labels: $CHILD_LABELS"
        else
            CHILD_URL=$(gh issue create \
                --repo "$REPO" \
                --title "$CHILD_TITLE" \
                --body "$CHILD_BODY" \
                --label "$CHILD_LABELS" 2>&1)

            echo -e "    Created: ${BLUE}$CHILD_URL${NC}"

            # Rate limit protection
            sleep 1
        fi
    done <<< "$CHILDREN"

    echo ""
done <<< "$PHASES"

echo -e "${GREEN}=== Done! ===${NC}"

if [ "$DRY_RUN" = true ]; then
    echo -e "${YELLOW}This was a dry run. No issues were created.${NC}"
    echo "Run without --dry-run to create issues."
fi
