// <div data-graph="page">: notes around it, "" = all
// canvas is not accessible ∴ list next to it is

// contrast >= 3 on light + dark background. notes elsewhere = text color
const folderColors = {
	"00-raw/00_00-archive": "rgb(134 134 134)",
	"00-raw/notes": "rgb(55 120 192)",
	"00-raw/moc": "rgb(201 119 26)",
	"01-garden_of_learning": "rgb(74 150 67)",
	"02-digital_garden": "rgb(226 54 114)",
};
const maxZoom = 8;
const zoomStep = 1.4;
const folderOf = (node) => Object.keys(folderColors).find((folder) => node.id.startsWith(folder + "/"));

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

// settings.js, can change any time
const moves = () => document.documentElement.classList.contains("motion");
const address = (node) => "/" + node.id + ".html";

// current = "": all of them
function notesAround(current, data) {
	const links = data.links.map(([from, to]) => ({ source: data.nodes[from].id, target: data.nodes[to].id }));
	if (!current) return { nodes: data.nodes, links };
	const near = new Set([current]);
	for (const { source, target } of links) {
		if (source === current) near.add(target);
		if (target === current) near.add(source);
	}
	return {
		nodes: data.nodes.filter((node) => near.has(node.id)),
		links: links.filter((link) => near.has(link.source) && near.has(link.target)),
	};
}

function readColors(box) {
	const probe = box.appendChild(document.createElement("span"));
	probe.style.color = "var(--accent)";
	const { color: text, backgroundColor: background } = getComputedStyle(box);
	const found = { text, background, accent: getComputedStyle(probe).color };
	probe.remove();
	return found;
}

// bubbles float a bit. only while drawing ∴ layout, clicks + room for names stay the same
// shift(1 / scale) before a frame, shift(-1 / scale) after. x + y = how far node is off its place
function createFloating(nodes, redraw) {
	for (const node of nodes) node.phase = Math.random() * 2 * Math.PI;
	const floatSize = 2.2;
	const floatSpeed = 1.8;
	let seconds = 0;
	let lastFrame = 0;
	const floatX = (node) => floatSize * (Math.sin(seconds * 0.9 + node.phase) + Math.sin(seconds * 0.53 + node.phase * 3));
	const floatY = (node) => floatSize * (Math.cos(seconds * 0.7 + node.phase * 2) + Math.sin(seconds * 0.41 + node.phase * 5));
	function shift(size) {
		if (size > 0 && floatTimer) {
			const now = performance.now() / 1000;
			// goes on where it stopped ∴ no jump after rest
			seconds += Math.min(now - lastFrame, 0.1) * floatSpeed;
			lastFrame = now;
			checkSpeed(now);
		}
		for (const node of nodes) {
			node.x += floatX(node) * size;
			node.y += floatY(node) * size;
		}
	}

	let floatTimer, inView, resting, slow, restTimer, frames, roundStart, slowRounds;
	function updateFloating() {
		clearInterval(floatTimer);
		floatTimer = undefined;
		if (!moves() || slow || !inView || resting || document.hidden) return;
		frames = slowRounds = 0;
		// slow movement ∴ 24 frames are enough
		floatTimer = setInterval(redraw, 1000 / 24);
	}
	document.addEventListener("visibilitychange", updateFloating);
	addEventListener("motion", updateFloating);

	// 48 frames should take 2s. 2 rounds ∵ page load makes first one slow
	function checkSpeed(now) {
		if (frames++ === 0) roundStart = now;
		if (frames <= 48) return;
		slowRounds = now - roundStart > 3.5 ? slowRounds + 1 : 0;
		frames = 0;
		if (slowRounds < 2) return;
		slow = true;
		updateFloating();
	}

	// rests when nobody touches page for 30s
	function wake() {
		clearTimeout(restTimer);
		restTimer = setTimeout(() => {
			resting = true;
			updateFloating();
		}, 30000);
		if (!resting) return;
		resting = false;
		updateFloating();
	}
	// capture ∵ scrolling in sidebar doesnt bubble
	for (const type of ["scroll", "pointermove", "pointerdown", "keydown"]) addEventListener(type, wake, { capture: true, passive: true });
	wake();

	const setInView = (visible) => {
		inView = visible;
		updateFloating();
	};
	return { x: floatX, y: floatY, shift, setInView };
}

// returns function that empties search box
function addSearchAndLegend(box, nodes, { show, showAll, openPicked }) {
	const search = box.appendChild(document.createElement("input"));
	search.type = "search";
	search.className = "graph-search";
	search.placeholder = "find note";
	search.setAttribute("aria-label", "find note in graph");
	const clear = () => { search.value = ""; };
	search.addEventListener("input", () => {
		const words = search.value.trim().toLowerCase();
		if (words) show((node) => node.title.toLowerCase().includes(words));
		else showAll();
	});
	search.addEventListener("keydown", (event) => { if (event.key === "Enter") openPicked(); });

	const legend = box.appendChild(document.createElement("ul"));
	legend.className = "graph-legend";
	for (const [folder, dot] of Object.entries(folderColors)) {
		const index = nodes.find((node) => node.id === folder + "/index");
		if (!index) continue;
		const item = legend.appendChild(document.createElement("li")).appendChild(document.createElement("button"));
		item.type = "button";
		item.textContent = index.title;
		item.style.setProperty("--dot", dot);
		item.addEventListener("click", () => {
			clear();
			show((node) => folderOf(node) === folder);
		});
	}
	return clear;
}

function addButton(parent, text, name, click) {
	const button = parent.appendChild(document.createElement("button"));
	button.type = "button";
	button.textContent = text;
	button.title = name;
	button.setAttribute("aria-label", name);
	button.addEventListener("click", click);
}

async function draw(box) {
	const [response] = await Promise.all([fetch("/graph.json", { cache: "no-cache" }), loadLibrary()]);
	if (!response.ok) throw new Error("graph.json: " + response.status);
	const current = box.dataset.graph;
	const { nodes, links } = notesAround(current, await response.json());
	const neighbours = new Map(nodes.map((node) => [node.id, new Set([node.id])]));
	for (const { source, target } of links) {
		neighbours.get(source).add(target);
		neighbours.get(target).add(source);
	}
	const radius = (node) => 2.8 + 1.05 * Math.sqrt(neighbours.get(node.id).size - 1) + (node.id === current ? 2 : 0);
	// names of these go first when there is no room for all
	const biggestFirst = [...nodes].sort((a, b) => radius(b) - radius(a));
	const biggest = new Set(biggestFirst.slice(0, 10));
	let hovered = null;
	// ids from search / legend / link in address, null = all
	let picked = null;
	const lit = (node) => hovered ? neighbours.get(hovered.id).has(node.id) : !picked || picked.has(node.id);
	const touches = (link) => link.source === hovered || link.target === hovered;

	const area = box.appendChild(document.createElement("div"));
	area.className = "graph-area";
	area.setAttribute("aria-hidden", "true");
	let color = readColors(box);
	addEventListener("dark", () => {
		color = readColors(box);
		redraw();
	});

	const graph = new ForceGraph(area)
		.width(area.clientWidth)
		.height(area.clientHeight)
		.graphData({ nodes, links })
		// built in tooltip reads title as html ∴ names are drawn below
		.nodeLabel(() => "")
		// settled before first frame ∴ nothing jumps
		.warmupTicks(300)
		.cooldownTime(3000)
		.maxZoom(maxZoom)
		.linkColor((link) => touches(link) ? color.accent : !hovered && lit(link.source) && lit(link.target) ? "rgb(128 128 128 / 0.4)" : "rgb(128 128 128 / 0.1)")
		.linkWidth((link) => touches(link) ? 2 : 1)
		.nodeCanvasObject((node, context) => {
			const goal = lit(node) ? 1 : 0.15;
			node.shown = !moves() ? goal : (node.shown ?? 1) + (goal - (node.shown ?? 1)) * 0.2;
			if (Math.abs(goal - node.shown) > 0.01) redraw();
			context.globalAlpha = node.shown;
			context.fillStyle = node.id === current || node === hovered ? color.accent : folderColors[folderOf(node)] || color.text;
			context.beginPath();
			context.arc(node.x, node.y, radius(node), 0, 2 * Math.PI);
			context.fill();
			context.globalAlpha = 1;
		})
		.onRenderFramePre((context, scale) => floating.shift(1 / scale))
		.onRenderFramePost((context, scale) => {
			floating.shift(-1 / scale);
			drawNames(context, scale);
		})
		.nodePointerAreaPaint((node, paint, context, scale) => {
			context.fillStyle = paint;
			context.beginPath();
			context.arc(node.x, node.y, radius(node) + 5 / scale, 0, 2 * Math.PI);
			context.fill();
		})
		.onNodeHover((node) => {
			hovered = node;
			redraw();
		})
		.onNodeClick((node, event) => {
			if (event.ctrlKey || event.metaKey) open(address(node));
			else location.href = address(node);
		})
		.onBackgroundClick(() => { if (picked) showAll(); })
		.showPointerCursor((node) => Boolean(node))
		// wheel scrolls page until graph was clicked. touchpad pinch = small wheel steps w/ ctrl
		.enableZoomInteraction((event) => engaged || fullScreen() || (event.ctrlKey && Math.abs(event.deltaY) < 50))
		// 1 finger scrolls page, 2 move graph
		.enablePanInteraction((event) => !event.touches || event.touches.length > 1 || fullScreen());
	// library blocks all touch scrolling
	area.querySelector("canvas").style.touchAction = "pan-y";

	function fullScreen() { return document.fullscreenElement === box; }

	function pick(ids) {
		picked = ids;
		redraw();
	}

	// library only draws when smth changed. setting an option counts as change
	function redraw() { graph.linkWidth(graph.linkWidth()); }
	const floating = createFloating(nodes, redraw);

	// name is skipped when it would cover another. zoom in = more room = more names
	function drawNames(context, scale) {
		const taken = [];
		context.save();
		// screen pixels ∴ text has same size at every zoom
		context.setTransform(devicePixelRatio, 0, 0, devicePixelRatio, 0, 0);
		context.font = "12px sans-serif";
		context.textAlign = "center";
		context.textBaseline = "top";
		context.lineJoin = "round";
		context.lineWidth = 4;
		context.strokeStyle = color.background;
		context.fillStyle = color.text;
		for (const node of hovered ? [hovered, ...biggestFirst] : biggestFirst) {
			if (!lit(node)) continue;
			// whole graph: no names on tiny bubbles
			if (!current && !hovered && !picked && !biggest.has(node) && radius(node) * scale < 4.2) continue;
			const title = node === hovered || node.title.length <= 26 ? node.title : node.title.slice(0, 24) + "\u2026";
			const half = context.measureText(title).width / 2 + 4;
			const at = graph.graph2ScreenCoords(node.x, node.y);
			if (at.x < 0 || at.x > area.clientWidth || at.y < 0 || at.y > area.clientHeight) continue;
			// stays inside box
			const x = Math.max(half, Math.min(area.clientWidth - half, at.x));
			const y = Math.min(area.clientHeight - 16, at.y + radius(node) * scale + 3);
			if (taken.some((other) => Math.abs(other.x - x) < other.half + half && Math.abs(other.y - y) < 22)) continue;
			taken.push({ x, y, half });
			context.strokeText(title, x + floating.x(node), y + floating.y(node));
			context.fillText(title, x + floating.x(node), y + floating.y(node));
		}
		context.restore();
	}

	let engaged = false;
	box.addEventListener("pointerdown", () => { engaged = true; });
	box.addEventListener("pointerleave", () => { engaged = false; });

	// big bubbles push harder, all get pulled to middle ∴ unlinked notes dont drift out
	graph.d3Force("charge").strength((node) => -20 * radius(node)).distanceMax(250);
	graph.d3Force("gravity", (alpha) => {
		for (const node of nodes) {
			node.vx -= node.x * 0.08 * alpha;
			node.vy -= node.y * 0.08 * alpha;
		}
	});

	// picked notes, or all. w/o blowing 2 notes up to whole box
	const fit = (time = 0) => {
		const around = graph.getGraphBbox((node) => !picked || picked.has(node.id));
		if (!around) return;
		const { x: [left, right], y: [top, bottom] } = around;
		graph.centerAt((left + right) / 2, (top + bottom) / 2, time);
		graph.zoom(Math.min(2, (area.clientWidth - 60) / (right - left), (area.clientHeight - 60) / (bottom - top)), time);
	};
	const motion = () => moves() ? 300 : 0;
	// timeout ∵ library lays out 1ms after its size changed. also runs at start + full screen
	new ResizeObserver(() => {
		// hidden by reading mode
		if (!area.clientWidth) return;
		graph.width(area.clientWidth).height(area.clientHeight);
		setTimeout(fit, 50);
	}).observe(area);
	// no drawing while out of view
	new IntersectionObserver(([{ isIntersecting }]) => {
		floating.setInView(isIntersecting);
		if (isIntersecting) graph.resumeAnimation();
		else graph.pauseAnimation();
	}).observe(area);

	let clearSearch = () => {};
	const show = (test) => {
		pick(new Set(nodes.filter(test).map((node) => node.id)));
		fit(motion());
	};
	const showAll = () => {
		clearSearch();
		pick(null);
		fit(motion());
	};
	if (!current) {
		const openPicked = () => { if (picked?.size === 1) location.href = address({ id: [...picked][0] }); };
		clearSearch = addSearchAndLegend(box, nodes, { show, showAll, openPicked });
		// from "all" button of a note
		const from = neighbours.get(decodeURIComponent(location.hash.slice(1)));
		if (from) pick(from);
	}

	const tools = box.appendChild(document.createElement("div"));
	tools.className = "graph-tools";
	const zoomBy = (factor) => graph.zoom(Math.min(maxZoom, Math.max(0.1, graph.zoom() * factor)), motion());
	addButton(tools, "\u2212", "zoom out", () => zoomBy(1 / zoomStep));
	addButton(tools, "+", "zoom in", () => zoomBy(zoomStep));
	addButton(tools, "fit", "show everything", () => showAll());
	const corner = box.appendChild(document.createElement("div"));
	corner.className = "graph-tools corner";
	if (current) addButton(corner, "all", "show in graph of all notes", () => { location.href = "/graph.html#" + encodeURIComponent(current); });
	if (document.fullscreenEnabled) {
		addButton(corner, "\u26f6", "full screen", () => {
			if (fullScreen()) document.exitFullscreen();
			else box.requestFullscreen();
		});
	}

	const move = (x, y) => {
		const middle = graph.centerAt();
		graph.centerAt(middle.x + x / graph.zoom(), middle.y + y / graph.zoom());
	};
	const keys = {
		"+": () => zoomBy(zoomStep),
		"=": () => zoomBy(zoomStep),
		"-": () => zoomBy(1 / zoomStep),
		0: () => showAll(),
		ArrowLeft: () => move(-40, 0),
		ArrowRight: () => move(40, 0),
		ArrowUp: () => move(0, -40),
		ArrowDown: () => move(0, 40),
	};
	// click on graph gives it focus ∴ keys work
	area.tabIndex = -1;
	box.addEventListener("keydown", (event) => {
		if (event.target.matches("input") || event.ctrlKey || event.metaKey || event.altKey || !keys[event.key]) return;
		event.preventDefault();
		keys[event.key]();
	});
}
