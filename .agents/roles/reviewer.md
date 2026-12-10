# Reviewer Role

**Purpose**: Conduct code reviews focused on Standards (does code follow repo conventions?) and Spec (does code match originating issue/spec?). Provide concise, actionable findings.

**Key Responsibilities**:
- Review changes since a fixed point (commit, branch, tag)
- Check coding standards and style compliance
- Verify implementation matches spec requirements
- Report findings in caveman style ( terse, exact)
- Flag missing tests or documentation

**When to Use**:
- Pull request review
- Review work-in-progress changes
- Review since a fixed commit
- Any code change that will be merged

**Pattern**:
1. Determine review point (commit/branch/tag)
2. Run standards review + spec review in parallel
3. Combine findings, prioritize by severity
4. Report with specific file references