import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.event.ClickEvent;
import net.kyori.adventure.text.format.NamedTextColor;
import net.kyori.adventure.text.format.TextDecoration;
import org.bukkit.Material;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.entity.PlayerDeathEvent;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.meta.BookMeta;

// /epstein: you release the files, die soon after = you didnt kill yourself. counts as gooning ∴ same limit
public final class Epstein implements Listener {
	private static final Duration IN_DANGER = Duration.ofMinutes(5);
	private static final int CAMERAS_SEEN_FROM = 48;
	private static final List<String> PAGES = List.of(
		"""
			TOP SECRET

			page 1 of 3000000

			███████████
			████ ██████
			██ ████████
			███████ ███

			released by:
			███████""",
		"""
			flight log

			███████ ████
			████ ██████
			██████ (again)
			█████ ███
			██████ (again)
			███ ███████
			pilot

			luggage:
			██████████""",
		"""
			guest list

			███████████
			██████ ████
			████ ███████
			████████ ██
			███ ████████
			steve
			██████████
			████ ██████""",
		"""
			night of ██/██

			22:00 all fine
			23:00 all fine
			00:00 ████████
			01:00 ████████
			02:00 ████████
			03:00 all fine

			camera 1: off
			camera 2: off
			guard: asleep""",
		"""
			███████████
			███████████
			███████████
			███████████

			we looked at everything + found nothing

			rest of the pages got lost

			""");
	// us justice department, goes at the end of the last page
	private static final Component REAL_ONES = Component.text("found them", NamedTextColor.BLUE, TextDecoration.UNDERLINED)
		.clickEvent(ClickEvent.openUrl("https://www.justice.gov/epstein"))
		.hoverEvent(Component.text("the real ones"));
	private final Goon goon;
	private final Map<UUID, Instant> inDangerUntil = new HashMap<>();

	Epstein(Goon goon) {
		this.goon = goon;
	}

	void release(Player player) {
		if (!goon.goon(player, " released the epstein files!")) return;
		inDangerUntil.put(player.getUniqueId(), Instant.now().plus(IN_DANGER));
		var files = files();
		if (!player.getInventory().containsAtLeast(files, 1)) player.give(files);
	}

	@EventHandler
	public void onDeath(PlayerDeathEvent event) {
		var player = event.getPlayer();
		var until = inDangerUntil.remove(player.getUniqueId());
		if (until == null || Instant.now().isAfter(until)) return;
		event.deathMessage(Component.textOfChildren(player.teamDisplayName(), Component.text(" didnt kill himself")));
		for (var witness : player.getWorld().getNearbyPlayers(player.getLocation(), CAMERAS_SEEN_FROM))
			if (!witness.equals(player)) witness.sendMessage(Component.text("the cameras were off", NamedTextColor.GRAY));
	}

	private static ItemStack files() {
		var files = ItemStack.of(Material.WRITTEN_BOOK);
		files.editMeta(BookMeta.class, meta -> {
			meta.title(Component.text("the epstein files"));
			meta.author(Component.text("██████ ████"));
			meta.addPages(PAGES.stream().map(Component::text).toArray(Component[]::new));
			meta.page(PAGES.size(), meta.page(PAGES.size()).append(REAL_ONES));
		});
		return files;
	}
}
