import com.destroystokyo.paper.event.player.PlayerPostRespawnEvent;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.NamespacedKey;
import org.bukkit.event.EventHandler;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerRespawnEvent.RespawnReason;
import org.bukkit.persistence.PersistentDataType;

// scroll of vane-trifles, 1 for everyone on first death. who was here before it existed = on next death
public final class DeathScroll implements Listener {
	private static final NamespacedKey RECIPE = new NamespacedKey("vane_trifles", "death_scroll.generic");
	private static final NamespacedKey GOT_IT = new NamespacedKey("server_tweaks", "got_death_scroll");

	@EventHandler
	public void onRespawn(PlayerPostRespawnEvent event) {
		var player = event.getPlayer();
		var data = player.getPersistentDataContainer();
		if (event.getRespawnReason() != RespawnReason.DEATH || data.has(GOT_IT)) return;
		player.give(player.getServer().getRecipe(RECIPE).getResult());
		data.set(GOT_IT, PersistentDataType.BOOLEAN, true);
		player.sendMessage(Component.text("death scroll: hold + right click = back to where you died. "
			+ "only within 20 min, once per death, works 2 times. first one is free, recipe for more is in help menu", NamedTextColor.YELLOW));
	}
}
