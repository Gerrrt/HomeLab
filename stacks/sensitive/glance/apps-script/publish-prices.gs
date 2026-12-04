/**
 * publish-prices.gs: copies the price tabs, as plain values, from the import
 * sheet into the published sheet that Glance reads.
 *
 * The import sheet is formulas: an IMPORTRANGE on the first tab and the
 * plan's table on "529". Google computes those when the sheet is read and
 * nobody has it open, and Glance gives a fetch 5 seconds. So Glance reads a
 * separate spreadsheet that holds no formula at all. A copy on another tab
 * of the import sheet would not do: opening that file can still compute the
 * imports.
 *
 * Every tab is checked before it is written. An import still loading, in
 * error or empty throws, and that tab's last good copy stays as it was. The
 * other tabs are still copied. A throw is a failed execution, which Apps
 * Script mails to the sheet's owner.
 *
 * If the trigger stops, Glance keeps showing the last copy without an error:
 * the dates on the cards are what say so.
 *
 * To install: secrets/sensitive.example.yaml, at GLANCE_TSP_SHEET_ID. The
 * published sheet's id is a script property, PUBLISHED_SHEET_ID, so it is not
 * in this file. In the import sheet's Apps Script project, add this as a file
 * beside record-529.gs (names here do not clash with that file's), and give
 * publishPrices a time-driven trigger: hour timer, every 4 hours.
 */

const LOADING_TRIES = 6;
const LOADING_WAIT_MS = 10000;

function publishPrices() {
  const id = PropertiesService.getScriptProperties().getProperty('PUBLISHED_SHEET_ID');
  if (!id) throw new Error('Script property PUBLISHED_SHEET_ID is not set');
  const book = SpreadsheetApp.getActiveSpreadsheet();
  if (id === book.getId()) throw new Error('PUBLISHED_SHEET_ID is the import sheet itself');
  const out = SpreadsheetApp.openById(id);

  // A date is an instant in the script and a wall-clock day in a sheet. Two
  // sheets in different zones would show different days.
  out.setSpreadsheetTimeZone(book.getSpreadsheetTimeZone());
  out.setSpreadsheetLocale(book.getSpreadsheetLocale());

  const jobs = [
    // The card reads this one with no tab name, which means the first tab.
    { from: book.getSheets()[0], to: () => out.getSheets()[0], rows: 400, cols: 2, text: false, ok: pricesOk },
    // Glance reads this tab as the sheet displays it, so it is copied as text.
    { from: book.getSheetByName('529'), to: () => tabNamed(out, '529'), rows: 20, cols: 6, text: true, ok: unitOk },
    { from: book.getSheetByName('529 history'), to: () => tabNamed(out, '529 history'), rows: 400, cols: 2, text: false, ok: historyOk },
  ];

  const problems = [];
  for (const [n, job] of jobs.entries()) {
    const name = ['first tab', '529', '529 history'][n];
    try {
      if (!job.from) throw new Error('no such tab in the import sheet');
      publishTab(job);
    } catch (e) {
      problems.push(name + ': ' + e.message);
    }
  }
  if (problems.length) throw new Error(problems.join('; '));
}

function publishTab(job) {
  const read = readSettled(job);
  const to = job.to();
  const range = to.getRange(1, 1, job.rows, job.cols);
  range.setNumberFormats(read.formats);
  range.setValues(read.values);
}

// Reads the tab until no cell is loading or in error, then checks it.
function readSettled(job) {
  const rows = Math.min(job.rows, job.from.getMaxRows());
  const cols = Math.min(job.cols, job.from.getMaxColumns());
  const range = job.from.getRange(1, 1, rows, cols);
  for (let attempt = 1; ; attempt++) {
    const shown = range.getDisplayValues();
    const bad = shown.flat().find((v) => /^(Loading|#(N\/A|REF!|ERROR!|VALUE!|NAME\?|NUM!|DIV\/0!))/i.test(v));
    if (!bad) {
      const values = (job.text ? shown : range.getValues()).map((r) => r.map(asData));
      if (!job.ok(shown, values)) throw new Error('no usable prices, so nothing was written');
      const formats = job.text ? shown.map((r) => r.map(() => '@')) : range.getNumberFormats();
      return { values: padded(values, job, ''), formats: padded(formats, job, job.text ? '@' : 'General') };
    }
    if (attempt === LOADING_TRIES) throw new Error('a cell reads ' + bad + ', so nothing was written');
    Utilities.sleep(LOADING_WAIT_MS);
  }
}

// The whole published range is written, blanks included, so a shorter import
// leaves no old rows below it.
function padded(grid, job, fill) {
  const out = [];
  for (let r = 0; r < job.rows; r++) {
    const row = [];
    for (let c = 0; c < job.cols; c++) row.push(grid[r] !== undefined && grid[r][c] !== undefined ? grid[r][c] : fill);
    out.push(row);
  }
  return out;
}

// An imported string that starts with = would be written as a formula, even
// in a cell formatted as text. A leading apostrophe makes it text. Both read
// paths go through it.
function asData(v) {
  return typeof v === 'string' && v.startsWith('=') ? "'" + v : v;
}

function dated(values) {
  return values.filter((r) => r[0] !== '' && typeof r[1] === 'number' && r[1] > 0).length;
}

// The TSP card needs two prices for its change and its line.
function pricesOk(shown, values) {
  return dated(values) >= 2;
}

// The 529 card needs a row whose column C is a dollar figure.
function unitOk(shown) {
  return shown.some((r) => /\$\s*[0-9]/.test(r[2]));
}

function historyOk(shown, values) {
  return dated(values) >= 1;
}

function tabNamed(out, name) {
  return out.getSheetByName(name) || out.insertSheet(name, out.getSheets().length);
}
