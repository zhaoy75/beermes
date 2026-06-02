# Playwright E2E Suite

This suite covers the integration workflows from `todo.txt`:

- normal operation cycle: batch creation, batch actual yield, packing, movement, and tax report generation for `2026-06`, `2026-07`, and `2027-03`
- amended report after missing movement registration
- category/ABV tax correction amendment
- package/quantity movement rollback amendment
- batch add/delete amendment path

## Test Database

Run these tests only against a dedicated Supabase test database restored from the provided dump.

1. Restore the dump into local or staging Supabase.
2. Confirm the restored dump contains:
   - a tenant user that can sign in
   - master data for sites, packages, UOM, alcohol categories, tax rates, and movement rules
   - any confirmed report or movement history required by amendment/error scenarios
3. Copy `.env.example` to `.env`.
4. Fill `E2E_USER_EMAIL`, `E2E_USER_PASSWORD`, `E2E_SUPABASE_URL`, and Supabase key values.
5. Set `E2E_RUN_FULL_OPERATION_CYCLE=1` only when the target database is safe for write tests.

## Commands

```sh
npm run e2e:list
npm run e2e
npm run e2e:ui
```

If browser binaries are missing, install them once:

```sh
npx playwright install chromium
```

## Scenario Overrides

The defaults in `e2e/scenarios/operation-cycle.ts` use broad Japanese/English label patterns. If the dump uses specific master names, create a JSON file and point `E2E_OPERATION_SCENARIO_FILE` to it.

Regex-like strings are supported for labels:

```json
{
  "normalCycles": [
    {
      "batch": {
        "name": "E2E-2026-06-normal",
        "plannedStart": "2026-06-01",
        "plannedEnd": "2026-06-05"
      },
      "actualYield": {
        "actualStart": "2026-06-01",
        "volumeL": "1000",
        "uomLabel": "/L|リットル/i",
        "siteLabel": "/BREWERY_MANUFACTUR|製造/i"
      },
      "packingEvents": [],
      "taxReport": {
        "taxYear": 2026,
        "taxMonth": 6,
        "declarationType": "on_time",
        "approve": true
      }
    }
  ]
}
```

## DB Reset Hook

`E2E_DB_RESET_COMMAND` is opt-in and skipped unless `E2E_RUN_DB_RESET=1`. Use it for a local restore script, for example a wrapper that drops/restores the local Supabase test database from the dump.

