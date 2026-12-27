import java.time.Duration;
import java.time.Instant;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Material;
import org.bukkit.NamespacedKey;
import org.bukkit.entity.Player;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.meta.SkullMeta;
import org.bukkit.persistence.PersistentDataType;

// /giveownhead, 1 per day. trigger of player-drops-head has no limit ∴ off in data/server/function/settings.mcfunction
final class OwnHead {
	private static final Duration WAIT = Duration.ofDays(1);
	private static final NamespacedKey LAST = new NamespacedKey("server_tweaks", "last_own_head");

	static void give(Player player) {
		var data = player.getPersistentDataContainer();
		var last = Instant.ofEpochSecond(data.getOrDefault(LAST, PersistentDataType.LONG, 0L));
		var left = Duration.between(Instant.now(), last.plus(WAIT));
		if (left.isPositive()) {
			player.sendMessage(Component.text("1 head per day, next one in " + left.toHours() + "h " + left.toMinutesPart() + "m", NamedTextColor.RED));
			return;
		}
		var head = ItemStack.of(Material.PLAYER_HEAD);
		head.editMeta(SkullMeta.class, meta -> meta.setPlayerProfile(player.getPlayerProfile()));
		player.give(head);
		data.set(LAST, PersistentDataType.LONG, Instant.now().getEpochSecond());
	}
}
