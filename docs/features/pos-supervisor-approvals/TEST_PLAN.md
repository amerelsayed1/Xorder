# Test plan — pos-supervisor-approvals
| Criterion | Automated | On a real till |
|---|---|---|
| AC-1 approved discount and price change | `PosSupervisorApprovalTest`, `approval_drain_test` | Line discount not tried; order discount and price change yes |
| AC-2 approved refund | `PosSupervisorApprovalTest` | Yes |
| AC-3 approved cash in and out | `PosSupervisorApprovalTest`, `approval_drain_test` | Cash out yes; cash in no |
| AC-4 missing or wrong permission | `PosSupervisorApprovalTest` | Not needed |
| AC-5 foreign, unknown, suspended approver | `PosSupervisorApprovalTest` | Not needed |
| AC-6 record refused earlier, accepted later | `PosSupervisorApprovalTest` | No |
| AC-7 no approver field | Existing order, refund and shift suites | Yes (plain sale) |
