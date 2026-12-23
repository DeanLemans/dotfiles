// only js on site. <div data-graph="page">: notes around it, "" = all
// canvas is not accessible ∴ list next to it is

// color of top folder, root notes = text color
const folderColors = {
	"00-raw": "rgb(55 120 192)",
	"01-garden_of_learning": "rgb(88 165 81)",
	"02-digital_garden": "rgb(226 54 114)",
};

const nearby = new IntersectionObserver((entries) => {
	for (const { isIntersecting, target } of entries) {
		if (!isIntersecting) continue;
		nearby.unobserve(target);
		draw(target);
	}
}, { rootMargin: "200px" });
for (const box of document.querySelectorAll("[data-graph]")) {
	// size from start ∴ page doesnt jump
	box.classList.add("drawn");
	nearby.observe(box);
}

function loadLibrary() {
	return new Promise((loaded, failed) => {
		const script = document.createElement("script");
		script.src = "/force-graph.js";
		script.onload = loaded;
		script.onerror = () => failed(new Error("force-graph.js did not load"));
		document.head.append(script);
	});
}

async function draw(box) {
	const [response] = await Promise.all([fetch("/graph.json"), loadLibrary()]);
	if (!response.ok) throw new Error("graph.json: " + response.status);
	const data = await response.json();
	const current = box.dataset.graph;
	let { nodes, links } = data;
	if (current) {
		const near = new Set([current]);
		for (const { source, target } of links) {
			if (source === current) near.add(target);
			if (target === current) near.add(source);
		}
		nodes = nodes.filter((node) => near.has(node.id));
		links = links.filter((link) => near.has(link.source) && near.has(link.target));
	}

	const neighbours = new Map(nodes.map((node) => [node.id, new Set([node.id])]));
	for (const { source, target } of links) {
		neighbours.get(source).add(target);
		neighbours.get(target).add(source);
	}
	const radius = (node) => 3 + Math.sqrt(neighbours.get(node.id).size - 1);
	let hovered = null;

	const area = box.appendChild(document.createElement("div"));
	area.className = "graph-area";
	area.setAttribute("aria-hidden", "true");
	// also when dark mode switches
	const colors = () => {
		const probe = box.appendChild(document.createElement("span"));
		probe.style.color = "var(--accent)";
		const found = { text: getComputedStyle(box).color, accent: getComputedStyle(probe).color };
		probe.remove();
		return found;
	};
	let color = colors();
	matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { color = colors(); });

	const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
	const graph = new ForceGraph(area)
		.width(area.clientWidth)
		.height(area.clientHeight)
		.graphData({ nodes, links })
		// built in tooltip reads title as html ∴ drawn below
		.nodeLabel(() => "")
		.autoPauseRedraw(false)
		.warmupTicks(still ? 300 : 80)
		.cooldownTime(still ? 0 : 3000)
		.maxZoom(8)
		.linkColor((link) => !hovered || link.source === hovered || link.target === hovered
			? "rgb(128 128 128 / 0.5)" : "rgb(128 128 128 / 0.1)")
		.nodeCanvasObject((node, context, scale) => {
			const lit = !hovered || neighbours.get(hovered.id).has(node.id);
			context.globalAlpha = lit ? 1 : 0.15;
			context.fillStyle = node.id === current || node === hovered
				? color.accent : folderColors[node.id.split("/")[0]] || color.text;
			context.beginPath();
			context.arc(node.x, node.y, radius(node), 0, 2 * Math.PI);
			context.fill();
			// whole graph: only hubs, all on hover/zoom
			const hub = neighbours.get(node.id).size > 11 && scale > 0.7;
			if (current || (hovered && lit) || scale > 1.8 || hub) {
				// cut ∴ dont cover each other
				const title = node === hovered || node.title.length <= 22 ? node.title : node.title.slice(0, 20) + "\u2026";
				context.fillStyle = color.text;
				context.font = `${12 / scale}px sans-serif`;
				context.textAlign = "center";
				context.textBaseline = "top";
				context.fillText(title, node.x, node.y + radius(node) + 2 / scale);
			}
			context.globalAlpha = 1;
		})
		.nodePointerAreaPaint((node, paint, context) => {
			context.fillStyle = paint;
			context.beginPath();
			context.arc(node.x, node.y, radius(node) + 2, 0, 2 * Math.PI);
			context.fill();
		})
		.onNodeHover((node) => {
			hovered = node;
			area.style.cursor = node ? "pointer" : "";
		})
		.onNodeClick((node) => { location.href = "/" + node.id + ".html"; })
		// wheel scrolls page until graph was clicked
		.enableZoomInteraction((event) => engaged || event.type !== "wheel");
	let engaged = false;
	area.addEventListener("pointerdown", () => { engaged = true; });
	area.addEventListener("pointerleave", () => { engaged = false; });

	// else unlinked notes drift out + everything gets tiny
	graph.d3Force("charge").distanceMax(150);

	// w/o blowing 2 notes up to whole box
	const fit = () => {
		graph.zoomToFit(0, 30);
		if (graph.zoom() > 2.5) graph.zoom(2.5);
	};
	let settled = false;
	setTimeout(fit, 100);
	graph.onEngineStop(() => {
		if (!settled) fit();
		settled = true;
	});
	new ResizeObserver(() => graph.width(area.clientWidth).height(area.clientHeight)).observe(area);

	const tools = box.appendChild(document.createElement("div"));
	tools.className = "graph-tools";
	const button = (text, name, click) => {
		const element = tools.appendChild(document.createElement("button"));
		element.type = "button";
		element.textContent = text;
		element.title = name;
		element.setAttribute("aria-label", name);
		element.addEventListener("click", click);
		return element;
	};
	const zoomBy = (factor) => graph.zoom(Math.min(8, Math.max(0.1, graph.zoom() * factor)), still ? 0 : 200);
	button("\u2212", "zoom out", () => zoomBy(1 / 1.4));
	const level = button("100%", "actual size", () => graph.zoom(1, still ? 0 : 200));
	button("+", "zoom in", () => zoomBy(1.4));
	button("fit", "show everything", fit);
	if (document.fullscreenEnabled) {
		button("\u26f6", "full screen", () => {
			if (document.fullscreenElement) document.exitFullscreen();
			else box.requestFullscreen();
		});
		box.addEventListener("fullscreenchange", () => setTimeout(fit, 100));
	}
	graph.onZoom(({ k }) => { level.textContent = Math.round(k * 100) + "%"; });
}
