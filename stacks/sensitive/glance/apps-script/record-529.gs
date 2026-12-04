/**
 * record-529.gs: keeps a year of the 529 portfolio's daily unit value, for
 * the sparkline on Glance's Markets page (pages/markets.yml, the 529 card).
 *
 * The plan's table, as the "529" tab imports it, holds only today. This runs
 * in the same import sheet as that tab, once a day on a trigger,
 * and writes today's date and unit value to the top of a "529 history" tab,
 * newest first as the TSP prices are. A date already at the top is updated,
 * not added again, so weekends and holidays (when the plan's date does not
 * move) add nothing. Rows older than KEEP_DAYS are deleted, so the tab never
 * holds more than a year.
 *
 * publish-prices.gs then copies the history to the sheet Glance reads.
 *
 * It reads the "529" tab the way the Glance card does: the first row whose
 * column C is a dollar figure is the portfolio's, and the first date above it
 * in column C is the date of its unit value.
 *
 * To install, in the import sheet: Extensions › Apps Script, paste this file
 * over the empty Code.gs and save. Run recordUnitValue once from the editor
 * and allow it to edit the spreadsheet; that run creates "529 history" and
 * writes today. Then Triggers (the clock icon) › Add Trigger: recordUnitValue,
 * time-driven, day timer, any evening hour after the plan has published the
 * day's price. Nothing in it reaches outside the spreadsheet.
 */

const SOURCE_TAB = '529';
const HISTORY_TAB = '529 history';
const KEEP_DAYS = 365;

function recordUnitValue() {
  const book = SpreadsheetApp.getActiveSpreadsheet();
  const source = book.getSheetByName(SOURCE_TAB);
  if (!source) throw new Error('No tab named ' + SOURCE_TAB);

  // Display values, the text as the sheet shows it, so a cell that is a
  // number formatted as currency and one that is text read the same way.
  const cells = source.getRange('A1:F20').getDisplayValues();
  let date = null;
  let value = null;
  for (const row of cells) {
    const c = row[2];
    const money = c.match(/\$\s*([0-9][0-9,]*\.?[0-9]*)/);
    if (money) {
      value = parseFloat(money[1].replace(/,/g, ''));
      break;
    }
    const d = c.match(/([0-9]{1,2})\/([0-9]{1,2})\/([0-9]{4})/);
    if (d && !date) date = new Date(Number(d[3]), Number(d[1]) - 1, Number(d[2]));
  }
  if (value === null || isNaN(value)) throw new Error('No unit value in ' + SOURCE_TAB);
  if (!date) throw new Error('No date above the unit value in ' + SOURCE_TAB);

  let history = book.getSheetByName(HISTORY_TAB);
  if (!history) history = book.insertSheet(HISTORY_TAB);

  const top = history.getLastRow() > 0 ? history.getRange('A1').getValue() : null;
  if (top instanceof Date && sameDay(top, date)) {
    history.getRange('B1').setValue(value);
  } else {
    if (history.getLastRow() > 0) history.insertRowBefore(1);
    history.getRange('A1:B1').setValues([[date, value]]);
    history.getRange('A1').setNumberFormat('M/d/yyyy');
    history.getRange('B1').setNumberFormat('0.00');
  }

  // Newest first, so everything older than a year is at the bottom.
  const cutoff = new Date(date.getTime() - KEEP_DAYS * 24 * 60 * 60 * 1000);
  const last = history.getLastRow();
  const dates = history.getRange(1, 1, last, 1).getValues();
  let keep = last;
  while (keep > 1 && dates[keep - 1][0] instanceof Date && dates[keep - 1][0] < cutoff) keep--;
  if (keep < last) history.deleteRows(keep + 1, last - keep);
}

function sameDay(a, b) {
  return a.getFullYear() === b.getFullYear() &&
         a.getMonth() === b.getMonth() &&
         a.getDate() === b.getDate();
}
