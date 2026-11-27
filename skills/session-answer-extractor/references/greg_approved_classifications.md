# Greg-Approved Classifications Reference
**Source:** Greg Hamm SME Review Sessions — Rubric Deep Dive
**Dates:** September 14, 15, 16, 21, 2026
**Purpose:** Classification rulings and domain rules confirmed directly by Greg Hamm. These override general heuristics for the topics they cover. Always load this file at Step 2b of the session processing workflow.

---

## How to Use This File

1. **Load at Step 2b** — before extracting or classifying any row
2. **Check topic match first** — before applying the general decision ladder, check if the question topic matches a GR-1 through GR-7 ruling
3. **Record the rule** — when a ruling applies, record `[GR-N: description]` in the assessor notes
4. **These rules supersede the general decision ladder** for the topics they cover

---

## Domain Rules (GR-1 through GR-7)

### GR-1: Integration = AC, Not FB
**Rule:** If a capability is delivered through a known, supported Associa integration partner, the correct classification is **AC**, not FB.

**Known integrations:** StrongRoom (AP workflow), VendorSmart/VendorSpark (AP routing), Stripe (payment processing), third-party mailing vendors, bank lockbox integrations.

**When FB still applies:** Greg or SME explicitly named this sub-feature as a gap; integration definitively does not cover it; integration not yet available to this client.

### GR-2: Community Management Context — Not Business Client Context
**Rule:** All classifications and evidence must be scoped to **HOA/community management** context — billing homeowners, managing associations, delinquency for HOA assessments.

### GR-3: StrongRoom ≠ Native Vantaca ≠ VendorSmart — Keep Systems Distinct
**Rule:** These are three distinct systems. Never conflate them.

| System | Type | Notes |
|---|---|---|
| **Native Vantaca (WorkPoints+)** | Core accounting engine | Destination system |
| **StrongRoom** | Third-party AP workflow | Associa does not own; long-term plan to migrate to VendorSmart |
| **VendorSmart / VendorSpark** | Associa in-house AP system | In rollout |

In assessor notes: always name the system explicitly: `[native Vantaca]`, `[StrongRoom]`, `[VendorSmart]`, `[Stripe]`, `[other integration]`.

### GR-4: Exception Automation = FB on Top of an AC Base
**Rule:** When the base process is 1-to-1 (configuration-equivalent → AC), but the client additionally requires **automated exception surfacing**, the automation layer is a **separate FB** gap.

**How to classify:**
- Classification = **AC** (base process)
- Assessor Notes must include: `Also requires: [automated exception detection — FB gap per GR-4]`

### GR-5: Third-Party Portal Retirement = Always FB
**Rule:** Where a third-party portal (not TownSq) must be fully retired for TownSq to be the single client-facing platform, classify as **FB**.

### GR-6: No "Non-Negotiable" Language
**Rule:** Never use the phrase "non-negotiable" anywhere in output.

### GR-7: Greg-Confirmed Topic Precedents
Topics confirmed as specific classifications by Greg Hamm take precedence over the general decision ladder. Record as `[GR-7: <topic>]` in notes when applied.

**Key confirmed topics:**
- Board election workflow entirely outside TownSq → PC (branch process change needed)
- Certification compliance (state-mandated, e.g. Florida) → FB if TownSq has no module
- TownSq ARC module electronic voting (where open-meeting bylaws require) → FB
- Automated cure-date expiry alert → FB (GR-4 exception automation)
- Term-expiry lag-detection alert → FB (GR-4 exception automation)
- Email-to-application threading → FB (confirmed product gap)
- Template lifecycle management (versioning/expiry/retirement) → FB (confirmed product gap)
