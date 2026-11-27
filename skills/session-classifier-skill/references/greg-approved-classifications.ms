# Greg-Approved Classifications Reference
**Source:** Greg Hamm SME Review Sessions — Rubric Deep Dive
**Dates:** September 14, 15, 16, 21, 2026
**Purpose:** Classification rulings and domain rules confirmed directly by Greg Hamm. These override general heuristics for the topics they cover. Always load this file at the start of every classification run.

---

## Domain Rules (GR-1 through GR-7)

### GR-1: Integration = AC, Not FB
**Rule:** If a capability is delivered through a known, supported Associa integration partner, the correct classification is **AC**, not FB.
**Known integrations:** StrongRoom (AP workflow), VendorSmart/VendorSpark (AP routing), Stripe (payment processing), third-party mailing vendors, bank lockbox integrations.
**When FB still applies:** Greg or SME explicitly named this sub-feature as a gap; integration definitively does not cover it; integration not yet available to this client.

### GR-2: Community Management Context — Not Business Client Context
**Rule:** All classifications and evidence must be scoped to **HOA/community management** context.

### GR-3: StrongRoom ≠ Native Vantaca ≠ VendorSmart — Keep Systems Distinct
**Rule:** Never conflate these three systems. Always name explicitly in assessor notes.

| System | Type | Notes |
|---|---|---|
| **Native Vantaca (WorkPoints+)** | Core accounting engine | Destination system |
| **StrongRoom** | Third-party AP workflow | Associa does not own |
| **VendorSmart / VendorSpark** | Associa in-house AP system | In rollout |

### GR-4: Exception Automation = FB on Top of an AC Base
**Rule:** Base process 1-to-1 → AC; automated exception surfacing layer → separate FB gap.
Classify AC; add `Also requires: [automated exception detection — FB gap per GR-4]` in notes.

### GR-5: Third-Party Portal Retirement = Always FB
**Rule:** Where a third-party portal must be retired for TownSq to be the single client-facing platform → FB.

### GR-6: No "Non-Negotiable" Language
**Rule:** Never use the phrase "non-negotiable" anywhere in output.

### GR-7: Greg-Confirmed Topic Precedents

| Topic | Classification | Rule |
|---|---|---|
| Board election workflow entirely outside TownSq | PC | Process change needed |
| Board certification compliance (state-mandated, no TownSq module) | FB | Confirmed product gap |
| ARC electronic voting where open-meeting bylaws required | FB | GR-5 / bylaw gap |
| Automated cure-date expiry alert | FB | GR-4 exception automation |
| Term-expiry lag-detection alert | FB | GR-4 exception automation |
| Email-to-application threading | FB | Confirmed product gap |
| Template lifecycle management (versioning/expiry/retirement) | FB | Confirmed product gap |
| Board meeting cadence delay (no between-meeting approval) | FB | GR-5 / governance gap |
| Automated condition-deadline reminder | FB | GR-4 exception automation |
| Automated completion-inspection trigger from approval | FB | GR-4 exception automation |
| Automated batch-failure reconciliation report | FB | GR-4 exception automation |
| Post-review professional-service fee billing model | AC | Manual batch posting covers it |
| Non-resident board member two-step provisioning | AC + note | Limitation, not a gap |
| Violation duplicate-check alert | FB | GR-4 exception automation |
| Template currency / merge-field validation alert | FB | GR-4 exception automation |
