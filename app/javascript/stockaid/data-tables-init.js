import { Tooltip } from "bootstrap"

/*
 * decaffeinate suggestions:
 * DS102: Remove unnecessary code created because of implicit returns
 * Full docs: https://github.com/decaffeinate/decaffeinate/blob/main/docs/suggestions.md
 */
const DEFAULT_LENGTH_COOKIE = "datatable-default-length";
const SERVER_SIDE_SEARCH_DELAY = 400;

// Server-side tables name their own page length cookie (data-page-length-cookie),
// because they have no "All" option.
$(document).on("length.dt", (e, settings, length) => {
  const cookie = $(settings.nTable).data("page-length-cookie") || DEFAULT_LENGTH_COOKIE;
  $.cookies.create(cookie, length);
});

// DataTables throttles server-side searches: it sends one as soon as typing
// starts and then about every 400ms while typing continues. Instead, search
// once typing pauses (or right away on Enter), so a typed word is one request.
const searchWhenTypingPauses = function(api) {
  const input = $(api.table().container()).find(".dataTables_filter input");
  let timer = null;

  const search = () => {
    clearTimeout(timer);
    if (api.search() !== input.val()) {
      api.search(input.val()).draw();
    }
  };

  input.off("keyup.DT search.DT input.DT paste.DT cut.DT mouseup.DT")
    .on("input.server-side", () => {
      clearTimeout(timer);
      timer = setTimeout(search, SERVER_SIDE_SEARCH_DELAY);
    })
    .on("keydown.server-side", (e) => {
      if (e.key === "Enter") { search(); }
    });
};

// Utility function to convert string dollar amount to a number
const intVal = function(i) {
  if (typeof i === "string") {
    return i.replace(/[\$,]/g, "") * 1;
  } else if (typeof i === "number") {
    return i;
  } else {
    return 0;
  }
};

// Utility function to convert "1234567.00" to "1,234,567.00"
const numberWithCommas = x => x.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");

const summarizeNumValue = function(api, index) {
  const total = api.column(index, {page: "current"}).data().reduce(((a, b) => intVal(a) + intVal(b)), 0);

  return $(api.column(index).footer()).html(`${total}`);
};

const summarizeMonetaryValue = function(api, index) {
  const total = api.column(index, {page: "current"}).data().reduce(((a, b) => intVal(a) + intVal(b)), 0).toFixed(2);

  return $(api.column(index).footer()).html(`$${numberWithCommas(total)}`);
};

$.fn.setupDataTable = function() {
  $(this).each(function() {
    const table = $(this);

    if ($.fn.dataTable.isDataTable(table)) { return; }

    const fnFooterCallback = function(row, data, start, end, display) {
      const api = this.api();

      table.find("th.num-value").each(function() {
        const header = $(this);
        if (header.is(".no-total")) { return; }
        return summarizeNumValue(api, header.index());
      });

      return table.find("th.monetary-value").each(function() {
        const header = $(this);
        if (header.is(".no-total")) { return; }
        return summarizeMonetaryValue(api, header.index());
      });
    };

    const fnRowCallback = function(row, data, index) {
      const $row = $(row);

      if ($row.is("[data-bs-toggle='tooltip']")) {
        Tooltip.getOrCreateInstance(row);
      }

      // Rows from a server-side table's JSON are added after the page loads.
      $row.find("[data-bs-toggle='tooltip']").each((i, element) => Tooltip.getOrCreateInstance(element));
    };

    const options = {
      responsive: true,
      order: [[0, "desc"]],
      lengthMenu: [[10, 25, 50, 100, -1], [10, 25, 50, 100, "All"]],
      pageLength: $.cookies.readInt(DEFAULT_LENGTH_COOKIE, -1),
      fnFooterCallback,
      fnRowCallback
    };

    const ascColumn = table.find("th.sort-asc").index();
    const descColumn = table.find("th.sort-desc").index();

    if (ascColumn >= 0) {
      options["order"] = [[ ascColumn, "asc" ]];
    }

    if (descColumn >= 0) {
      options["order"] = [[ descColumn, "desc" ]];
    }

    // The server sorts, searches and pages; each change fetches one page of rows.
    // The first page is already in the HTML, so DataTables doesn't request it
    // (deferLoading gives the filtered and total counts for the info and paging).
    const serverSideUrl = table.data("server-side-url");

    if (serverSideUrl) {
      options["serverSide"] = true;
      options["processing"] = true;
      options["ajax"] = serverSideUrl;
      options["deferLoading"] = table.data("deferred-counts");
      options["columns"] = table.find("thead th").toArray().map((th, index) => ({ data: index }));
      options["lengthMenu"] = table.data("page-lengths");
      options["pageLength"] = table.data("page-length");
    }

    if (table.hasClass("no-paging")) {
      options["paging"] = false;
    }

    if (table.hasClass("preserve-default-order")) {
      options["order"] = [];
    }

    table.dataTable(options);

    if (serverSideUrl) {
      searchWhenTypingPauses(table.DataTable());
    }

    if (table.hasClass("autofocus-search")) {
      return $("div.dataTables_filter input").focus();
    }
  });

  if ($("#data-table-page").length > 0) {
    var api = new $.fn.dataTable.Api("table");
    api.page(embedded.tablePage()).draw(false);
  }
};

$(document).on("turbolinks:load", () => {
  $(".data-table").setupDataTable();
});
