- **The TSP and 529 cards get a values-only sheet to read.** `glance-render`
  kept failing on both cards because the Sheets API took over Glance's 5
  seconds. Opened in a browser on 2026-12-04, every tab loaded quickly, and
  the operator found the only formula in A1. The likeliest cause, unproven,
  is that Google computes the import when the API reads a sheet nobody has
  open. `glance/apps-script/publish-prices.gs` copies the three tabs as plain
  values to a separate published sheet, and refuses to overwrite a tab from an
  import that is loading, in error or empty. The tabs and ranges are the same,
  so the cards do not change. When this was written the published sheet did
  not exist and `GLANCE_TSP_SHEET_ID` still named the import sheet; the steps
  are in `secrets/sensitive.example.yaml`.
