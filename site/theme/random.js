// dice + link to random note in menu, new one on every page. from list of my notes ∴ no saved ones. w/o js: menu.html as it is
{
	const menu = document.querySelector("header nav ul");
	const known = [location.pathname, ...[...menu.querySelectorAll("a")].map((link) => link.pathname)];
	const links = [...document.querySelectorAll("#all-notes a:not(.saved a, [href$='/index.html'])")].filter((link) => !known.includes(link.pathname));
	const pick = () => links[Math.floor(Math.random() * links.length)];
	if (links.length) {
		const dice = menu.querySelector(".dice");
		dice.hidden = false;
		dice.addEventListener("click", () => { location.href = pick().href; });
		const link = pick().cloneNode(true);
		link.title = "random note: " + link.textContent;
		link.prepend("random: ");
		const item = menu.appendChild(document.createElement("li"));
		item.className = "random";
		item.append(link);
	}
}
