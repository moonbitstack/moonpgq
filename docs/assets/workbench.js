/* Three-dialect workbench: calls the MoonBit-compiled engine in ../engine/moonpgq.js. */
import { graph as graphJson, scenarios as scenariosJson, run as runEngine } from "../engine/moonpgq.js";

const DIALECTS = ["gremlin", "cypher", "gql"];
const NAMES = { gremlin: "Gremlin", cypher: "openCypher", gql: "ISO GQL" };
const SVG_NS = "http://www.w3.org/2000/svg";

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = String(text);
  return node;
}

function svgEl(tag, attrs) {
  const node = document.createElementNS(SVG_NS, tag);
  if (attrs) {
    Object.keys(attrs).forEach(function (key) { node.setAttribute(key, attrs[key]); });
  }
  return node;
}

function firstProperty(element, key) {
  if (!element || !element.properties) return null;
  const values = element.properties[key];
  if (!Array.isArray(values) || values.length === 0) return null;
  const value = values[0];
  if (value && typeof value === "object") return value.text !== undefined ? value.text : String(value.value);
  return String(value);
}

function elementName(element) {
  return firstProperty(element, "name") || element.label || element.id;
}

function valueText(value) {
  if (!value || typeof value !== "object") return "";
  if (value.type === "null") return "null";
  if (value.type === "text") return String(value.value);
  if (value.type === "int" || value.type === "double" || value.type === "bool") return String(value.text !== undefined ? value.text : value.value);
  if (value.type === "vertex") return elementName(value);
  if (value.type === "edge") return value.label + " " + value.id;
  if (value.type === "path") return (value.objects || []).map(valueText).join(" → ");
  if (value.type === "list") return "[" + (value.items || []).map(valueText).join(", ") + "]";
  if (value.type === "map") return "{" + (value.entries || []).map(function (entry) { return valueText(entry.key) + ": " + valueText(entry.value); }).join(", ") + "}";
  if (value.type === "entry") return valueText(value.key) + ": " + valueText(value.value);
  if (value.type === "property") return value.key + ": " + valueText(value.value);
  return value.text || "";
}

function collectMatches(value, nodes, edges) {
  if (!value || typeof value !== "object") return;
  if (Array.isArray(value)) {
    value.forEach(function (item) { collectMatches(item, nodes, edges); });
    return;
  }
  switch (value.type) {
    case "vertex":
      nodes.add(value.id);
      break;
    case "edge":
      edges.add(value.id);
      if (value.out) nodes.add(value.out);
      if (value.in) nodes.add(value.in);
      break;
    case "path":
      (value.objects || []).forEach(function (item) { collectMatches(item, nodes, edges); });
      break;
    case "list":
      (value.items || []).forEach(function (item) { collectMatches(item, nodes, edges); });
      break;
    case "map":
      (value.entries || []).forEach(function (entry) { collectMatches(entry.value, nodes, edges); });
      break;
    case "entry":
      collectMatches(value.key, nodes, edges);
      collectMatches(value.value, nodes, edges);
      break;
    case "property":
      collectMatches(value.value, nodes, edges);
      break;
    default:
      break;
  }
}

function layoutGraph(graph) {
  const groups = new Map();
  graph.vertices.forEach(function (vertex) {
    if (!groups.has(vertex.label)) groups.set(vertex.label, []);
    groups.get(vertex.label).push(vertex);
  });
  const labels = Array.from(groups.keys());
  const width = 560;
  const height = 360;
  const positions = new Map();
  if (labels.length === 1) {
    groups.get(labels[0]).forEach(function (vertex, index, list) {
      const angle = (-Math.PI / 2) + (index / Math.max(1, list.length)) * Math.PI * 2;
      positions.set(vertex.id, { x: width / 2 + Math.cos(angle) * 150, y: height / 2 + Math.sin(angle) * 120 });
    });
    return { positions, width, height };
  }
  const columnX = labels.length === 2 ? [88, width - 88] : labels.map(function (_, index) {
    return 86 + (index * (width - 172)) / Math.max(1, labels.length - 1);
  });
  labels.forEach(function (label, labelIndex) {
    const list = groups.get(label);
    list.forEach(function (vertex, index) {
      const y = list.length === 1 ? height / 2 : 66 + ((height - 132) * index) / (list.length - 1);
      positions.set(vertex.id, { x: columnX[labelIndex] || width / 2, y });
    });
  });
  return { positions, width, height };
}

function initWorkbench(root) {
  const role = function (name) { return root.querySelector('[data-role="' + name + '"]'); };
  const tabs = role("tabs");
  const scenarioBar = role("scenarios");
  const queryInput = role("query");
  const runButton = role("run");
  const status = role("status");
  const resultHead = role("result-head");
  const tableMount = role("table");
  const planList = role("plan");
  const planCount = role("plan-count");
  const equivChips = role("equiv");
  const equivBadge = role("equiv-badge");
  const equivNote = role("equiv-note");
  const graphMount = role("graph");
  const inspector = role("inspector");
  const question = role("question");

  let graphData;
  let scenarios;
  try {
    graphData = JSON.parse(graphJson());
    scenarios = JSON.parse(scenariosJson());
  } catch (error) {
    tableMount.textContent = "The engine bundle is not built yet. Run the Docs workflow or build src/examples/browser to docs/engine/moonpgq.js.";
    return;
  }
  const layout = layoutGraph(graphData);
  const vertexById = new Map(graphData.vertices.map(function (vertex) { return [vertex.id, vertex]; }));
  const edgeById = new Map(graphData.edges.map(function (edge) { return [edge.id, edge]; }));

  let scenarioIndex = 0;
  let dialect = "gremlin";
  let queries = {};
  let results = {};
  let selected = null;
  let debounceTimer = null;

  function currentScenario() { return scenarios[scenarioIndex]; }

  function fitQuery() {
    queryInput.style.height = "auto";
    const needed = queryInput.scrollHeight;
    queryInput.style.height = Math.min(300, Math.max(96, needed + 2)) + "px";
  }

  function loadScenario(index) {
    scenarioIndex = index;
    const scenario = currentScenario();
    queries = {
      gremlin: scenario.queries.gremlin,
      cypher: scenario.queries.cypher,
      gql: scenario.queries.gql,
    };
    if (question) question.textContent = scenario.question;
    scenarioBar.querySelectorAll("button[data-scenario]").forEach(function (button, buttonIndex) {
      const active = buttonIndex === scenarioIndex;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-selected", active ? "true" : "false");
    });
    queryInput.value = queries[dialect];
    fitQuery();
    selected = null;
    runAll();
  }

  function setDialect(next) {
    if (!DIALECTS.includes(next) || next === dialect) return;
    queries[dialect] = queryInput.value;
    dialect = next;
    queryInput.value = queries[dialect];
    fitQuery();
    tabs.querySelectorAll("button[data-dialect]").forEach(function (button) {
      const active = button.getAttribute("data-dialect") === dialect;
      button.classList.toggle("is-active", active);
      button.setAttribute("aria-selected", active ? "true" : "false");
    });
    runAll();
  }

  function parseResult(dialectName, query) {
    try {
      return JSON.parse(runEngine(dialectName, query));
    } catch (error) {
      return { ok: false, dialect: dialectName, error: String(error && error.message ? error.message : error), columns: [], rows: [], canonical: [], plan: [] };
    }
  }

  function runAll() {
    const started = performance.now();
    const activeQuery = queryInput.value;
    queries[dialect] = activeQuery;
    results = {};
    DIALECTS.forEach(function (name) {
      const query = name === dialect ? activeQuery : queries[name];
      results[name] = parseResult(name, query);
    });
    const elapsed = Math.max(0.1, performance.now() - started);
    renderResult(results[dialect]);
    renderPlan(results[dialect]);
    renderEquivalence();
    renderGraph(results[dialect]);
    if (status) {
      const result = results[dialect];
      const rowCount = result.ok ? result.rows.length : 0;
      status.textContent = (result.ok ? rowCount + (rowCount === 1 ? " row" : " rows") : "refused") + " · 3 queries in " + elapsed.toFixed(1) + " ms";
    }
    root.setAttribute("data-ready", "true");
    root.setAttribute("data-dialect", dialect);
    root.setAttribute("data-scenario", currentScenario().id);
  }

  function cellNode(value) {
    if (value && (value.type === "vertex" || value.type === "edge")) {
      const chip = el("button", "element-chip");
      chip.type = "button";
      chip.setAttribute("data-element-kind", value.type);
      chip.setAttribute("data-element-id", value.id);
      chip.appendChild(el("span", "element-glyph"));
      const text = el("span", "element-text", value.type === "vertex" ? elementName(value) : value.label);
      chip.appendChild(text);
      chip.title = (value.text || valueText(value)) + " · " + value.id;
      chip.addEventListener("click", function () { selectElement(value.type, value.id); });
      return chip;
    }
    const span = el("span", "cell-value");
    if (value && value.type === "null") span.classList.add("is-null");
    span.textContent = valueText(value);
    return span;
  }

  function renderResult(result) {
    tableMount.replaceChildren();
    resultHead.textContent = result.ok ? (result.rows.length + (result.rows.length === 1 ? " row" : " rows") + " · " + result.columns.length + (result.columns.length === 1 ? " column" : " columns")) : "Refused";
    if (!result.ok) {
      const box = el("div", "result-error");
      box.appendChild(el("strong", "result-error-title", "The engine refused this query"));
      box.appendChild(el("p", "result-error-body", result.error || "The query could not be parsed."));
      box.appendChild(el("p", "result-error-hint", "Check the syntax for " + NAMES[dialect] + ", or reset to the scenario preset."));
      tableMount.appendChild(box);
      return;
    }
    if (result.rows.length === 0) {
      tableMount.appendChild(el("p", "empty-result", "The query parsed and ran, and matched no rows."));
      return;
    }
    const wrap = el("div", "result-scroll scroll");
    const table = el("table", "result-table");
    const thead = el("thead");
    const headRow = el("tr");
    result.columns.forEach(function (column) { headRow.appendChild(el("th", null, column)); });
    thead.appendChild(headRow);
    table.appendChild(thead);
    const tbody = el("tbody");
    result.rows.forEach(function (row) {
      const tr = el("tr");
      row.forEach(function (cell) {
        const td = el("td");
        td.appendChild(cellNode(cell));
        tr.appendChild(td);
      });
      tbody.appendChild(tr);
    });
    table.appendChild(tbody);
    wrap.appendChild(table);
    tableMount.appendChild(wrap);
  }

  function renderPlan(result) {
    planList.replaceChildren();
    const steps = result.ok && Array.isArray(result.plan) ? result.plan : [];
    planCount.textContent = steps.length + (steps.length === 1 ? " step" : " steps");
    if (!steps.length) {
      planList.appendChild(el("li", "plan-empty", result.ok ? "No plan steps were recorded." : "The parser stopped before a plan was built."));
      return;
    }
    steps.forEach(function (step, index) {
      const item = el("li", "plan-step");
      item.title = step;
      item.appendChild(el("span", "plan-number", String(index + 1).padStart(2, "0")));
      item.appendChild(el("code", null, step));
      planList.appendChild(item);
    });
  }

  function renderEquivalence() {
    const active = results[dialect];
    const base = active && active.ok ? JSON.stringify(active.canonical) : null;
    equivChips.replaceChildren();
    DIALECTS.forEach(function (name) {
      const result = results[name];
      const same = Boolean(base && result && result.ok && JSON.stringify(result.canonical) === base);
      const chip = el("span", "equiv-chip " + (result && result.ok ? (same ? "is-agree" : "is-diff") : "is-error"));
      chip.setAttribute("data-equiv-dialect", name);
      chip.setAttribute("data-equiv-state", !result || !result.ok ? "error" : same ? "same" : "different");
      chip.appendChild(el("i", "equiv-dot"));
      chip.appendChild(el("span", null, NAMES[name]));
      equivChips.appendChild(chip);
    });
    equivBadge.classList.remove("is-agree", "is-diff", "is-error");
    if (!active || !active.ok) {
      equivBadge.classList.add("is-error");
      equivBadge.textContent = "Query refused";
      equivNote.textContent = "Fix the query above; the other two dialects still show their presets.";
    } else if (DIALECTS.every(function (name) { return results[name] && results[name].ok && JSON.stringify(results[name].canonical) === base; })) {
      equivBadge.classList.add("is-agree");
      equivBadge.textContent = "All three dialects agree";
      equivNote.textContent = "Same rows, compared by element identity and typed scalar value.";
    } else if (DIALECTS.every(function (name) { return results[name] && results[name].ok; })) {
      equivBadge.classList.add("is-diff");
      equivBadge.textContent = "The edited answer differs";
      equivNote.textContent = "The active query returns a different canonical result from at least one preset.";
    } else {
      equivBadge.classList.add("is-error");
      equivBadge.textContent = "A preset needs a refresh";
      equivNote.textContent = "One preset query did not run.";
    }
    root.setAttribute("data-equivalent", equivBadge.classList.contains("is-agree") ? "true" : "false");
  }

  function buildGraphSurface() {
    const svg = svgEl("svg", {
      viewBox: "0 0 " + layout.width + " " + layout.height,
      role: "img",
      "aria-label": "Property graph with highlighted query results",
      class: "graph-svg",
    });
    const defs = svgEl("defs");
    ["base", "live"].forEach(function (name) {
      const marker = svgEl("marker", {
        id: "arrow-" + name,
        viewBox: "0 0 10 10",
        refX: "8.5",
        refY: "5",
        markerWidth: "7",
        markerHeight: "7",
        orient: "auto-start-reverse",
      });
      const path = svgEl("path", { d: "M 0 1 L 9 5 L 0 9 z", class: "arrow-head arrow-" + name });
      marker.appendChild(path);
      defs.appendChild(marker);
    });
    svg.appendChild(defs);
    const edgeLayer = svgEl("g", { class: "graph-edges" });
    const nodeLayer = svgEl("g", { class: "graph-nodes" });

    graphData.edges.forEach(function (edge, index) {
      const a = layout.positions.get(edge.out);
      const b = layout.positions.get(edge.in);
      if (!a || !b) return;
      const dx = b.x - a.x;
      const dy = b.y - a.y;
      const length = Math.hypot(dx, dy) || 1;
      const ux = dx / length;
      const uy = dy / length;
      const start = { x: a.x + ux * 27, y: a.y + uy * 27 };
      const end = { x: b.x - ux * 27, y: b.y - uy * 27 };
      const bend = (index % 2 === 0 ? 1 : -1) * (7 + (index % 4) * 5);
      const cx = (a.x + b.x) / 2 + (-uy) * bend;
      const cy = (a.y + b.y) / 2 + (ux) * bend;
      const group = svgEl("g", {
        class: "gedge" + (edge.label === "reviews" ? " is-review" : ""),
        "data-edge-id": edge.id,
        "data-out": edge.out,
        "data-in": edge.in,
      });
      const path = svgEl("path", {
        class: "gedge-line",
        d: "M " + start.x.toFixed(1) + " " + start.y.toFixed(1) + " Q " + cx.toFixed(1) + " " + cy.toFixed(1) + " " + end.x.toFixed(1) + " " + end.y.toFixed(1),
        "marker-end": "url(#arrow-base)",
      });
      group.appendChild(path);
      group.appendChild(svgEl("path", {
        class: "gedge-hit",
        d: "M " + start.x.toFixed(1) + " " + start.y.toFixed(1) + " Q " + cx.toFixed(1) + " " + cy.toFixed(1) + " " + end.x.toFixed(1) + " " + end.y.toFixed(1),
      }));
      const title = svgEl("title");
      title.textContent = edge.label + " · " + edge.id + " (" + edge.out + " → " + edge.in + ")";
      group.appendChild(title);
      const midX = (a.x + 2 * cx + b.x) / 4;
      const midY = (a.y + 2 * cy + b.y) / 4;
      const label = svgEl("text", { class: "gedge-label", x: midX.toFixed(1), y: (midY - 5).toFixed(1), "text-anchor": "middle" });
      label.textContent = edge.label;
      group.appendChild(label);
      group.addEventListener("click", function () { selectElement("edge", edge.id); });
      edgeLayer.appendChild(group);
    });

    graphData.vertices.forEach(function (vertex) {
      const point = layout.positions.get(vertex.id);
      if (!point) return;
      const isProject = vertex.label === "project";
      const group = svgEl("g", {
        class: "gnode" + (isProject ? " is-project" : " is-person"),
        "data-node-id": vertex.id,
        transform: "translate(" + point.x.toFixed(1) + " " + point.y.toFixed(1) + ")",
        tabindex: "0",
        role: "button",
        "aria-label": vertex.label + " " + elementName(vertex),
      });
      if (isProject) {
        group.appendChild(svgEl("polygon", { class: "gnode-shape", points: "0,-24 22,-11 22,11 0,24 -22,11 -22,-11" }));
      } else {
        group.appendChild(svgEl("circle", { class: "gnode-shape", r: "22" }));
      }
      const initial = svgEl("text", { class: "gnode-initial", "text-anchor": "middle", y: "5" });
      initial.textContent = String(elementName(vertex)).slice(0, 1).toUpperCase();
      group.appendChild(initial);
      const label = svgEl("text", { class: "gnode-label", "text-anchor": "middle", y: isProject ? "40" : "39" });
      label.textContent = elementName(vertex);
      group.appendChild(label);
      const title = svgEl("title");
      title.textContent = vertex.label + " · " + elementName(vertex) + " (" + vertex.id + ")";
      group.appendChild(title);
      group.addEventListener("click", function () { selectElement("vertex", vertex.id); });
      group.addEventListener("keydown", function (event) {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          selectElement("vertex", vertex.id);
        }
      });
      nodeLayer.appendChild(group);
    });

    svg.appendChild(edgeLayer);
    svg.appendChild(nodeLayer);
    graphMount.replaceChildren(svg);
    return svg;
  }

  const svgSurface = buildGraphSurface();

  function renderGraph(result) {
    const matchedNodes = new Set();
    const matchedEdges = new Set();
    if (result && result.ok) {
      result.rows.forEach(function (row) {
        row.forEach(function (cell) { collectMatches(cell, matchedNodes, matchedEdges); });
      });
    }
    graphData.edges.forEach(function (edge) {
      if (matchedNodes.has(edge.out) && matchedNodes.has(edge.in)) matchedEdges.add(edge.id);
    });
    svgSurface.querySelectorAll(".gnode").forEach(function (node) {
      const id = node.getAttribute("data-node-id");
      const on = matchedNodes.has(id);
      node.classList.toggle("is-match", on);
      node.setAttribute("aria-pressed", on ? "true" : "false");
    });
    svgSurface.querySelectorAll(".gedge").forEach(function (edgeNode) {
      const on = matchedEdges.has(edgeNode.getAttribute("data-edge-id"));
      edgeNode.classList.toggle("is-match", on);
      const line = edgeNode.querySelector(".gedge-line");
      if (line) line.setAttribute("marker-end", on ? "url(#arrow-live)" : "url(#arrow-base)");
    });
    const legend = role("graph-legend");
    if (legend) {
      legend.textContent = matchedNodes.size + " of " + graphData.vertices.length + " vertices · " + matchedEdges.size + " of " + graphData.edges.length + " edges highlighted";
    }
    root.setAttribute("data-matched-nodes", String(matchedNodes.size));
    root.setAttribute("data-matched-edges", String(matchedEdges.size));
    renderInspector();
  }

  function selectElement(kind, id) {
    selected = { kind: kind, id: id };
    svgSurface.querySelectorAll(".gnode, .gedge").forEach(function (node) {
      const nodeId = node.getAttribute("data-node-id") || node.getAttribute("data-edge-id");
      const nodeKind = node.hasAttribute("data-node-id") ? "vertex" : "edge";
      node.classList.toggle("is-selected", selected.kind === nodeKind && selected.id === nodeId);
    });
    renderInspector();
  }

  function renderInspector() {
    if (!inspector) return;
    inspector.replaceChildren();
    if (!selected) {
      inspector.appendChild(el("p", "inspector-hint", "Select a highlighted node or edge to inspect its properties."));
      return;
    }
    const element = selected.kind === "vertex" ? vertexById.get(selected.id) : edgeById.get(selected.id);
    if (!element) {
      inspector.appendChild(el("p", "inspector-hint", "That element is no longer in the graph."));
      return;
    }
    const head = el("div", "inspector-head");
    head.appendChild(el("span", "inspector-kind", element.label));
    head.appendChild(el("strong", "inspector-name", selected.kind === "vertex" ? elementName(element) : element.label + " " + element.id));
    inspector.appendChild(head);
    const dl = el("dl", "inspector-props");
    if (selected.kind === "edge") {
      const ends = el("div", "inspector-prop");
      ends.appendChild(el("dt", null, "ends"));
      ends.appendChild(el("dd", null, element.out + " → " + element.in));
      dl.appendChild(ends);
    }
    Object.keys(element.properties || {}).forEach(function (key) {
      const values = element.properties[key].map(valueText).join(", ");
      const row = el("div", "inspector-prop");
      row.appendChild(el("dt", null, key));
      row.appendChild(el("dd", null, values));
      dl.appendChild(row);
    });
    inspector.appendChild(dl);
  }

  // Build the scenario strip and dialect tabs.
  scenarios.forEach(function (scenario, index) {
    const button = el("button", "scenario-button");
    button.type = "button";
    button.setAttribute("data-scenario", scenario.id);
    button.setAttribute("role", "tab");
    button.setAttribute("aria-selected", "false");
    button.appendChild(el("span", "scenario-no", String(index + 1).padStart(2, "0")));
    button.appendChild(el("span", "scenario-title", scenario.title));
    button.addEventListener("click", function () { loadScenario(index); });
    scenarioBar.appendChild(button);
  });
  tabs.querySelectorAll("button[data-dialect]").forEach(function (button) {
    button.addEventListener("click", function () { setDialect(button.getAttribute("data-dialect")); });
  });
  queryInput.addEventListener("input", function () {
    queries[dialect] = queryInput.value;
    fitQuery();
    window.clearTimeout(debounceTimer);
    debounceTimer = window.setTimeout(runAll, 320);
  });
  queryInput.addEventListener("keydown", function (event) {
    if ((event.ctrlKey || event.metaKey) && event.key === "Enter") {
      event.preventDefault();
      window.clearTimeout(debounceTimer);
      runAll();
    }
  });
  runButton.addEventListener("click", function () {
    window.clearTimeout(debounceTimer);
    runButton.classList.add("is-running");
    runAll();
    window.setTimeout(function () { runButton.classList.remove("is-running"); }, 260);
  });

  const resetButton = role("reset");
  if (resetButton) {
    resetButton.addEventListener("click", function () {
      queries[dialect] = currentScenario().queries[dialect];
      queryInput.value = queries[dialect];
      fitQuery();
      runAll();
    });
  }
  window.addEventListener("resize", fitQuery);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitQuery);

  loadScenario(0);
}

const mounts = Array.from(document.querySelectorAll("[data-workbench]"));
mounts.forEach(initWorkbench);
