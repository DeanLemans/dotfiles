// button puts its data-copy on clipboard. /page gets address visitor uses in front ∵ site has many
for (const button of document.querySelectorAll("[data-copy]")) {
	const name = button.textContent;
	const text = button.dataset.copy.replace(/^\//, location.origin + "/");
	button.hidden = false;
	button.addEventListener("click", () => {
		// old way ∵ navigator.clipboard only exists on https, site is http
		addEventListener("copy", (event) => {
			event.clipboardData.setData("text/plain", text);
			event.preventDefault();
		}, { once: true });
		button.textContent = document.execCommand("copy") ? "copied" : "copy is fucked";
		setTimeout(() => { button.textContent = name; }, 2000);
	});
}
