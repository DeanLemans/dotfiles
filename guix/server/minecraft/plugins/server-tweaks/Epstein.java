import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Stream;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import net.kyori.adventure.text.format.TextDecoration;
import org.bukkit.Material;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.entity.PlayerDeathEvent;
import org.bukkit.inventory.ItemStack;

// /epstein: you release the files, die soon after = you didnt kill yourself. counts as gooning ∴ same limit
public final class Epstein implements Listener {
	private static final Duration IN_DANGER = Duration.ofMinutes(5);
	private static final int CAMERAS_SEEN_FROM = 48;
	private static final ItemStack FILES = files();
	private final Goon goon;
	private final Map<UUID, Instant> inDangerUntil = new HashMap<>();

	Epstein(Goon goon) {
		this.goon = goon;
	}

	void release(Player player) {
		if (!goon.goon(player, " released the epstein files!")) return;
		inDangerUntil.put(player.getUniqueId(), Instant.now().plus(IN_DANGER));
		if (!player.getInventory().containsAtLeast(FILES, 1)) player.give(FILES.clone());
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
		var files = ItemStack.of(Material.PAPER);
		files.editMeta(meta -> {
			meta.itemName(Component.text("the epstein files"));
			meta.lore(Stream.of("██████ ███ ████████", "███ ███████ █████", "█████████ ██ ██████", "████ ██████████ ██")
				.map(line -> Component.text(line, NamedTextColor.DARK_GRAY).decoration(TextDecoration.ITALIC, false)).toList());
		});
		return files;
	}
}
