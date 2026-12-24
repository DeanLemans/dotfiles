// search box above list of notes: hides notes w/o all typed words. folder name counts for its notes too
// also looks inside my notes when settings.js puts .fulltext on <html>. search.json only loads once someone uses the box
{
	const list = document.getElementById("all-notes");
	const input = list.querySelector("input");
	const found = list.querySelector("output");
	const folders = [...list.querySelectorAll("details")];
	// before search opened all
	let wasOpen = null;
	const notes = [...list.querySelectorAll("li:not(:has(details))")].map((item) => {
		let title = item.textContent;
		for (let folder = item.closest("details"); folder; folder = folder.parentElement.closest("details"))
			title += " " + folder.firstElementChild.textContent;
		return { item, link: item.querySelector("a"), title: title.toLowerCase(), inside: "", snippet: null };
	});
	const isFulltext = () => document.documentElement.classList.contains("fulltext");
	let loading = null;
	let status = "";

	const load = () => {
		if (!isFulltext() || loading) return;
		status = ", loading text of notes";
		loading = fetch("/search.json", { cache: "no-cache" }).then((answer) => {
			if (!answer.ok) throw new Error("search.json: " + answer.status);
			return answer.json();
		}).then((texts) => {
			for (const note of notes) {
				note.text = texts[note.link.pathname] ?? "";
				note.inside = note.text.toLowerCase();
			}
			status = "";
		}).catch((error) => {
			console.error(error);
			status = ", only in titles: text of notes didnt load";
		}).then(search);
	};

	// piece of text around word
	const showSnippet = (note, word) => {
		const at = note.inside.indexOf(word);
		const end = at + word.length;
		const mark = document.createElement("mark");
		mark.textContent = note.text.slice(at, end);
		note.snippet = document.createElement("small");
		note.snippet.append("…" + note.text.slice(Math.max(0, at - 30), at), mark, note.text.slice(end, end + 50) + "…");
		note.link.append(note.snippet);
	};

	const search = () => {
		const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
		if (words.length) {
			load();
			wasOpen ??= folders.map((folder) => folder.open);
		}
		const fulltext = isFulltext();
		let count = 0;
		for (const note of notes) {
			note.snippet?.remove();
			note.snippet = null;
			const notInTitle = words.filter((word) => !note.title.includes(word));
			note.item.hidden = !notInTitle.every((word) => fulltext && note.inside.includes(word));
			if (note.item.hidden) continue;
			count++;
			if (notInTitle.length) showSnippet(note, notInTitle[0]);
		}
		folders.forEach((folder, i) => {
			// li around folder, saved notes have none
			(folder.closest("li") ?? folder).hidden = !folder.querySelector("li:not([hidden]) > a");
			if (wasOpen) folder.open = words.length > 0 || wasOpen[i];
		});
		if (!words.length) wasOpen = null;
		found.textContent = words.length ? count + " found" + (fulltext ? status : "") : "";
	};

	input.addEventListener("focus", load);
	input.addEventListener("input", () => {
		search();
		list.scrollTop = 0;
	});
	addEventListener("fulltext", () => { if (input.value) search(); });
	input.addEventListener("keydown", (event) => {
		if (event.key !== "Enter" || !input.value.trim()) return;
		const shown = notes.filter((note) => !note.item.hidden);
		// title first
		(shown.find((note) => !note.snippet) ?? shown[0])?.link.click();
	});
}
