// zoom + pan for canvases: drag empty part, ctrl + wheel, 2 fingers, + - 0 keys, buttons. w/o js: box w/ scrollbars
for (const canvas of document.querySelectorAll(".canvas:not(.canvas-box *)")) {
	const board = canvas.firstElementChild;
	const width = parseFloat(board.style.width);
	const height = parseFloat(board.style.height);
	const first = parseFloat(board.style.zoom);
	let zoom = first;

	// x, y = point of box that stays where it is
	const setZoom = (wanted, x = canvas.clientWidth / 2, y = canvas.clientHeight / 2) => {
		const next = Math.min(3, Math.max(0.1, wanted));
		const left = (canvas.scrollLeft + x) * next / zoom - x;
		const top = (canvas.scrollTop + y) * next / zoom - y;
		zoom = next;
		board.style.zoom = zoom;
		canvas.scrollTo(left, top);
	};
	const zoomAt = (wanted, clientX, clientY) => {
		const box = canvas.getBoundingClientRect();
		setZoom(wanted, clientX - box.left, clientY - box.top);
	};
	const showAll = () => setZoom(Math.min(canvas.clientWidth / width, canvas.clientHeight / height));

	const box = document.createElement("div");
	box.className = "canvas-box";
	canvas.replaceWith(box);
	const tools = document.createElement("div");
	tools.className = "graph-tools";
	box.append(canvas, tools);
	const addButton = (text, name, click) => {
		const button = tools.appendChild(document.createElement("button"));
		button.type = "button";
		button.textContent = text;
		button.title = name;
		button.setAttribute("aria-label", name);
		button.addEventListener("click", click);
	};
	addButton("−", "zoom out", () => setZoom(zoom / 1.3));
	addButton("+", "zoom in", () => setZoom(zoom * 1.3));
	addButton("fit", "show whole canvas", showAll);
	// iphones cant
	if (box.requestFullscreen) addButton("full screen", "full screen", () => {
		if (document.fullscreenElement) document.exitFullscreen();
		else box.requestFullscreen();
	});

	canvas.addEventListener("keydown", (event) => {
		if (event.target !== canvas || event.ctrlKey || event.metaKey || event.altKey) return;
		if (event.key === "+" || event.key === "=") setZoom(zoom * 1.3);
		else if (event.key === "-") setZoom(zoom / 1.3);
		else if (event.key === "0") setZoom(first);
	});
	// ctrl: normal wheel keeps scrolling page. trackpad pinch = ctrl + wheel too
	canvas.addEventListener("wheel", (event) => {
		if (!event.ctrlKey) return;
		event.preventDefault();
		zoomAt(zoom * Math.exp(-Math.max(-50, Math.min(50, event.deltaY)) * 0.005), event.clientX, event.clientY);
	}, { passive: false });

	// mouse only, fingers scroll by themselves. not on cards ∴ their text can be copied
	let last = null;
	canvas.addEventListener("pointerdown", (event) => {
		if (event.pointerType !== "mouse" || event.button !== 0 || event.target.closest(".card") || event.target === canvas) return;
		last = event;
		canvas.setPointerCapture(event.pointerId);
		canvas.classList.add("dragged");
	});
	canvas.addEventListener("pointermove", (event) => {
		if (!last) return;
		canvas.scrollBy(last.clientX - event.clientX, last.clientY - event.clientY);
		last = event;
	});
	canvas.addEventListener("lostpointercapture", () => {
		last = null;
		canvas.classList.remove("dragged");
	});

	let distance = 0;
	canvas.addEventListener("touchmove", (event) => {
		if (event.touches.length !== 2) return;
		event.preventDefault();
		const [a, b] = event.touches;
		const now = Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY);
		if (distance) zoomAt(zoom * now / distance, (a.clientX + b.clientX) / 2, (a.clientY + b.clientY) / 2);
		distance = now;
	}, { passive: false });
	for (const type of ["touchend", "touchcancel"]) canvas.addEventListener(type, () => { distance = 0; });
}
