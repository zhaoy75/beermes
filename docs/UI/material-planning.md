# Material Planning

Route: `/material-planning`

The page separates **real inventory** from **estimated inventory**. It shows current on-hand, committed batch demand, optional planned-batch demand, confirmed incoming, the minimum dated projected balance, first shortage date, and suggested order quantity for each material/site/base-UOM row.

## Interaction Policy

- The as-of date is read-only and fixed to today's JST business date.
- The user can change horizon, site, planned-batch inclusion, and shortage-only filters.
- Results use server-side pages of 50 rows with previous/next navigation and an authoritative total.
- Summary cards show shortages, below-safety rows, suggestions, and data issues.
- If projection completeness is false, a blocking banner explains the unresolved count. Rows remain visible for repair, but order creation is disabled.
- Severity always includes text; color is supplemental.
- Desktop uses a comparison table. Mobile uses cards with the four most important quantities and the same actions.
- Timeline opens a dated event list with signed delta and running quantity. Demand is ordered before incoming on the same day.
- Policy opens a focused editor for safety/target/reorder stock, lead time, minimum/multiple, supplier, purchase conversion, and price/currency. The conversion factor is derived from the UOM master. Editing a tenant-wide fallback keeps tenant-wide scope rather than creating a site override.
- Only active inventory-counting sites are offered for demand/policy selection.
- `Create draft order` is available for every positive safe suggestion; incomplete optional replenishment-policy defaults do not disable it. When purchase UOM/conversion defaults are complete, the server-provided purchase-UOM quantity is used. Otherwise the draft is prefilled in the material base UOM with factor `1`. A missing supplier remains blank, a missing currency defaults to `JPY`, and the purchase-order editor warns the user to review the fallback values before saving. Delivery is scheduled before first shortage; an impossible order-by date is passed as an expedite warning. Draft creation never saves or submits an order automatically.

Authoritative totals are refetched after a command. The page does not optimistically change inventory quantities.
