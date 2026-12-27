import com.destroystokyo.paper.event.player.PlayerPostRespawnEvent;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.NamespacedKey;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.event.player.PlayerRespawnEvent.RespawnReason;
import org.bukkit.persistence.PersistentDataType;

// book of jakes build tools. new players get it on first death, who was here before it existed on next join
public final class OwnersManual implements Listener {
	private static final NamespacedKey RECIPE = new NamespacedKey("jbt.main", "owners_manual");
	// false = waits for first death
	private static final NamespacedKey GOT_IT = new NamespacedKey("server_tweaks", "got_owners_manual");

	// /ownersmanual
	static void give(Player player) {
		var manual = player.getServer().getRecipe(RECIPE).getResult();
		if (player.getInventory().containsAtLeast(manual, 1)) {
			player.sendMessage(Component.text("you already have one", NamedTextColor.YELLOW));
			return;
		}
		player.give(manual);
	}

	@EventHandler
	public void onJoin(PlayerJoinEvent event) {
		var player = event.getPlayer();
		if (player.getPersistentDataContainer().has(GOT_IT)) return;
		if (player.hasPlayedBefore()) giveOnce(player);
		else player.getPersistentDataContainer().set(GOT_IT, PersistentDataType.BOOLEAN, false);
	}

	@EventHandler
	public void onRespawn(PlayerPostRespawnEvent event) {
		var player = event.getPlayer();
		if (event.getRespawnReason() != RespawnReason.DEATH) return;
		if (!player.getPersistentDataContainer().getOrDefault(GOT_IT, PersistentDataType.BOOLEAN, false)) giveOnce(player);
	}

	private static void giveOnce(Player player) {
		give(player);
		player.getPersistentDataContainer().set(GOT_IT, PersistentDataType.BOOLEAN, true);
	}
}
