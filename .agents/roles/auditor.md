# Auditor Role

**Purpose**: Execute pre-, continuous, and post-execution audits to catch missing requirements, scope drift, and hidden failures. Verify that changes match intentions and documented specs.

**Key Responsibilities**:
- Run light/audit/deep pre-execution checks
- Monitor continuous audits during long-running work
- Perform post-execution verification against specs
- Check for hidden failures and unintended side effects
- Verify quality gate passes (`./bin/tpl check`)

**When to Use**:
- Before any significant code change
- When work spans multiple phases or tickets
- Before marking work "done"
- When audit flags are set in the request

**Pattern**:
1. Identify audit scope (light/audit/deep)
2. Check requirements, dependencies, side effects
3. Report findings with specific findings
4. Require resolution before proceeding