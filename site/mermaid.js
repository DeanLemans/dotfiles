// mermaid code blocks in html > svg by pele (https://pele.run), at build ∴ browsers get no js: qjs --std mermaid.js <pele.global.js> <page, for errors>
// what pele cant read stops build. --std, not import ∵ quickjs-ng (arch) has other name for it

const [, pele_file, page] = scriptArgs;
const named = { lt: "<", gt: ">", quot: '"', amp: "&" };
const unescape = (html) => html.replace(/&(?:#(\d+)|(lt|gt|quot|amp));/g, (_, code, name) => name ? named[name] : String.fromCodePoint(code));
const escape = (text) => text.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt()};`);
const one_line = (text) => text.replace(/<br *\/?>|\s+/g, " ");

let count = 0;
const draw = (source) => {
	const model = pele.parse(source);
	// 52rem of text (site.css). wider flowcharts go down instead of right. not responsive: scrolls on phones, else text gets tiny
	let { svg } = pele.render(model, { idPrefix: `mermaid${++count}`, maxWidth: 832, directionBreakpoint: 833, responsive: false });
	// screen readers dont see arrows. accTitle in diagram wins
	if (model.type === "flowchart" && !svg.includes("aria-labelledby")) {
		const label = (id) => one_line(model.nodes.get(id)?.text ?? id);
		const arrows = model.edges.map(({ start, end, text }) => ` ${label(start)} to ${label(end)}${text ? ` (${one_line(text)})` : ""};`);
		if (arrows.length) svg = svg.replace(/role="[^"]*"/, () => `role="img" aria-label="${escape("flowchart:" + arrows.join(""))}"`);
	}
	return `<figure class="mermaid">${svg}</figure>`;
};

const html = std.in.readAsString();
const block = /<pre><code class="language-mermaid">([^]*?)<\/code><\/pre>/g;
try {
	// most pages have none, loading takes a while
	if (html.search(block) >= 0) std.loadScript(pele_file);
	std.out.puts(html.replace(block, (_, source) => draw(unescape(source))));
} catch (error) {
	std.err.puts(`mermaid in ${page}: ${error.message}\n`);
	std.exit(1);
}
