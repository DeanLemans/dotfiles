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
			for (const button of document.querySelectorAll(`[data-setting="${name}"]`)) {
				button.hidden = false;
				// short ones next to "My notes" + in header keep their text
				if (!("short" in button.dataset)) button.textContent = label + ": " + (system && !choice ? "system" : isOn() ? on : off);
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
			const next = () => {
				// system > opposite of it > same as it > system ∴ first click always changes smth
				if (system && choice && isOn() === system.matches) choice = null;
				else choice = isOn() ? "off" : "on";
				show();
				if (choice) localStorage.setItem(name, choice);
				else localStorage.removeItem(name);
			};
			for (const button of document.querySelectorAll(`[data-setting="${name}"]`)) button.addEventListener("click", next);
		});
		// changed in other tab, or on page after this one + back button
		addEventListener("storage", update);
		addEventListener("pageshow", (event) => { if (event.persisted) update(); });
	};

	// everything is in rem ∴ grows w/ it. in % of font size of browser
	const readSize = () => {
		let size = null;
		try {
			size = localStorage.getItem("size");
		} catch {}
		root.style.setProperty("--size", (size ?? 100) / 100);
		const slider = document.querySelector(".size input");
		if (!slider) return;
		slider.value = size ?? 100;
		slider.previousElementSibling.textContent = slider.value + "%";
	};
	readSize();
	addEventListener("storage", readSize);
	addEventListener("pageshow", readSize);
	addEventListener("DOMContentLoaded", () => {
		readSize();
		const slider = document.querySelector(".size input");
		slider.addEventListener("input", () => { slider.previousElementSibling.textContent = slider.value + "%"; });
		// page only changes when slider is let go ∵ slider grows too, would move away under mouse
		slider.addEventListener("change", () => {
			root.style.setProperty("--size", slider.value / 100);
			localStorage.setItem("size", slider.value);
		});
	});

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
