// buttons in settings popup: put class name / no-name on <html> + remember choice. each click = next one
// in <head> ∴ decided before page shows. w/o js: no buttons, colors follow system, rest off
{
	const root = document.documentElement;
	// system = default, own click wins. w/o: only on + off, starts off
	const setting = (name, label, system, on = "on", off = "off") => {
		let choice = null;
		const isOn = () => choice ? choice === "on" : Boolean(system?.matches);
		const show = () => {
			root.classList.toggle(name, isOn());
			root.classList.toggle("no-" + name, !isOn());
			const button = document.querySelector(`[data-setting="${name}"]`);
			if (button) {
				button.hidden = false;
				button.textContent = label + ": " + (system && !choice ? "system" : isOn() ? on : off);
			}
			// graph.js + search.js listen
			dispatchEvent(new Event(name));
		};
		const update = () => {
			// throws when browser blocks storage
			try {
				choice = localStorage.getItem(name);
			} catch {}
			show();
		};

		update();
		system?.addEventListener?.("change", show);
		addEventListener("DOMContentLoaded", () => {
			show();
			document.querySelector(`[data-setting="${name}"]`).addEventListener("click", () => {
				// system > opposite of it > same as it > system ∴ first click always changes smth
				if (system && choice && isOn() === system.matches) choice = null;
				else choice = isOn() ? "off" : "on";
				show();
				if (choice) localStorage.setItem(name, choice);
				else localStorage.removeItem(name);
			});
		});
		// changed in other tab, or on page after this one + back button
		addEventListener("storage", update);
		addEventListener("pageshow", (event) => { if (event.persisted) update(); });
	};

	// browser bar on phones
	addEventListener("dark", () => {
		const color = root.classList.contains("dark") ? "#212121" : "#fff";
		for (const meta of document.querySelectorAll("[name=theme-color]")) meta.content = color;
	});

	setting("motion", "animations", matchMedia("(prefers-reduced-motion: no-preference)"));
	setting("reading", "focus/reading mode");
	setting("dark", "colors", matchMedia("(prefers-color-scheme: dark)"), "dark", "light");
	// browsers barely tell how strong a device is: cores (tor browser always says 4 or 8), only chrome knows about internet
	const internet = navigator.connection;
	// simple = only titles ∴ on when fulltext is off
	setting("fulltext", "simple search", {
		matches: navigator.hardwareConcurrency > 2 && !internet?.saveData && !/[23]g/.test(internet?.effectiveType),
	}, "off", "on");
}
